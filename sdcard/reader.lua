-- reader.lua : touch-first book reader for SolarOS (Sticky). Portrait and landscape.
-- Books come from prep_books.py (folder /books on the SD card). Run:  lua /reader.lua
-- Touch: tap right 2/3 = next page, left 1/3 = back, tap the bottom bar = menu.
-- Keyboard (BLE): arrows/PgUp/PgDn/space/enter turn pages, M menu, Q quit, + / - font size.
-- Key names are UNVERIFIED on the device. The menu shows the last key name it saw.
-- v3 (2 Dec): swipe in from the left edge to quit (position is saved), and the page is re-wrapped and
-- redrawn when the screen rotates, keeping your place. Touches that start in the left edge band are
-- ignored so the start of a quit swipe cannot turn a page. UNTESTED on the device.
local solaros = require("solaros")
local gfx, input, storage = solaros.gfx, solaros.input, solaros.storage

local BOOKS = "/books"
local DATA = "/reader"
local CFG_FILE = DATA .. "/cfg.txt"
local FACES = {
  { id = "mono", name = "MONO", sizes = { 12, 14, 16, 18, 20 }, dw = function(sz) return sz * 5 end,
    get = function(sz) return gfx["FONT_MONO_" .. sz] or gfx.FONT_MONO end },
  { id = "small", name = "SMALL", sizes = { 10 }, dw = function(sz) return 60 end,
    get = function() return gfx.FONT_SMALL end },
}
local MARGINS = { 4, 8, 14, 20 }
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }

local W, H = 400, 240
local TS = 1                       -- touch scale, becomes 2 if raw touch coords exceed the canvas
local FOOT_H, TOP = 18, 4
local CW, LH, ASC, COLS, ROWS = 7, 16, 11, 40, 10

local cfg = { face = "mono", size = 14, margin = 8, lead = 4, last = "" }
local cw10 = {}                    -- "face:size" -> char width in tenths of a unit (calibration)

local function face()
  for _, f in ipairs(FACES) do if f.id == cfg.face then return f end end
  return FACES[1]
end
local function ckey() return cfg.face .. ":" .. cfg.size end
local function nearest_size(f, sz)
  local best = f.sizes[1]
  for _, v in ipairs(f.sizes) do
    if math.abs(v - sz) < math.abs(best - sz) then best = v end
  end
  return best
end
local function step_size(dir)
  local f = face()
  local k = 1
  for i, v in ipairs(f.sizes) do if v == cfg.size then k = i end end
  k = math.max(1, math.min(#f.sizes, k + dir))
  local changed = f.sizes[k] ~= cfg.size
  cfg.size = f.sizes[k]
  return changed
end
local function next_face()
  local k = 1
  for i, f in ipairs(FACES) do if f.id == cfg.face then k = i end end
  local nf = FACES[k % #FACES + 1]
  cfg.face = nf.id
  cfg.size = nearest_size(nf, cfg.size)
end

------------------------------------------------------------------ storage helpers
local function safe_read(path)
  local ok, data = pcall(storage.read_file, path, 65536)
  if ok and type(data) == "string" and #data > 0 then return data end
  return nil
end

local function safe_write(path, data)
  pcall(storage.makedirs, DATA)
  pcall(storage.write_file, path, data)
end

local function save_cfg()
  local t = { "face=" .. cfg.face, "size=" .. cfg.size, "margin=" .. cfg.margin, "lead=" .. cfg.lead, "last=" .. cfg.last }
  for _, f in ipairs(FACES) do
    for _, s in ipairs(f.sizes) do
      local v = cw10[f.id .. ":" .. s]
      if v then t[#t + 1] = "cw_" .. f.id .. "_" .. s .. "=" .. v end
    end
  end
  safe_write(CFG_FILE, table.concat(t, "\n") .. "\n")
end

local function load_cfg()
  local d = safe_read(CFG_FILE)
  if not d then return end
  for k, v in d:gmatch("([%w_]+)=([^\n]*)") do
    if k == "size" or k == "margin" or k == "lead" then
      local n = tonumber(v)
      if n then cfg[k] = n end
    elseif k == "last" then
      cfg.last = v
    elseif k == "face" then
      for _, f in ipairs(FACES) do if f.id == v then cfg.face = v end end
    else
      local fid, s = k:match("^cw_(%a+)_(%d+)$")
      if fid and tonumber(v) then cw10[fid .. ":" .. s] = tonumber(v)
      else
        local old = k:match("^cw(%d+)$")          -- v1 config: mono only
        if old and tonumber(v) then cw10["mono:" .. old] = tonumber(v) end
      end
    end
  end
  cfg.size = nearest_size(face(), cfg.size)
end

------------------------------------------------------------------ font + layout
local function set_font(size)
  gfx.font(face().get(size))
end

local function layout()
  W, H = gfx.size()
  local s = cfg.size
  CW = (cw10[ckey()] or face().dw(s)) / 10
  LH = s + cfg.lead
  ASC = math.floor(s * 0.8)
  COLS = math.max(10, math.floor((W - 2 * cfg.margin) / CW))
  ROWS = math.max(3, math.floor((H - FOOT_H - TOP) / LH))
end

------------------------------------------------------------------ text wrapping
-- Returns parallel arrays: lines, offsets (byte offset of line start in text), kinds.
-- kinds: "i" first line of paragraph (indented), "p" continuation, "h" heading (centred), "b" blank
local function wrap_chunk(text, cols)
  local L, O, K, n = {}, {}, {}, 0
  local pos, len = 1, #text
  while pos <= len do
    local e = text:find("\n", pos, true) or (len + 1)
    local para = text:sub(pos, e - 1)
    local kind = "p"
    local base = pos
    if para:sub(1, 2) == "# " then
      kind = "h"
      para = para:sub(3):upper()
      base = pos + 2
    end
    if para:find("%S") then
      if kind == "h" and n > 0 and K[n] ~= "b" then
        n = n + 1; L[n] = ""; O[n] = pos; K[n] = "b"
      end
      local i, pl, first = 1, #para, true
      while i <= pl do
        local s = para:find("%S", i)
        if not s then break end
        local width = cols - ((first and kind == "p") and 2 or 0)
        if kind == "h" then width = cols end
        local j = s + width - 1
        local last
        if j >= pl then
          last = pl
        elseif para:sub(j + 1, j + 1) == " " then
          last = j
        else
          local k = j
          while k > s and para:sub(k, k) ~= " " do k = k - 1 end
          if k > s then last = k - 1 else last = j end
        end
        local piece = (para:sub(s, last):gsub("%s+$", ""))
        n = n + 1
        L[n] = piece
        O[n] = (first and kind ~= "h") and pos or (base + s - 1)
        K[n] = (first and kind == "p") and "i" or kind
        first = false
        i = last + 1
      end
      if kind == "h" then
        n = n + 1; L[n] = ""; O[n] = e; K[n] = "b"
      end
    end
    pos = e + 1
  end
  if n == 0 then n = 1; L[1] = ""; O[1] = 1; K[1] = "b" end
  return L, O, K
end

------------------------------------------------------------------ book state
local index = {}                   -- list of {slug,title,author}
local book                         -- loaded book
local cur = { chunk = 0 }          -- wrapped current chunk
local pos = { chunk = 1, page = 0 }

local function load_index()
  index = {}
  local d = safe_read(BOOKS .. "/index.txt")
  if not d then return end
  for line in d:gmatch("[^\n]+") do
    local slug, title, author = line:match("^([^\t]*)\t([^\t]*)\t?(.*)$")
    if slug and slug ~= "" then index[#index + 1] = { slug = slug, title = title, author = author } end
  end
end

local function load_book(slug)
  local meta = safe_read(BOOKS .. "/" .. slug .. "/meta.txt")
  if not meta then return nil end
  local b = {
    slug = slug,
    title = meta:match("title=([^\n]*)") or slug,
    author = meta:match("author=([^\n]*)") or "",
    n = tonumber(meta:match("chunks=(%d+)")) or 0,
    sizes = {}, cum = {}, toc = {},
  }
  local total = 0
  for s in (meta:match("sizes=([%d,]*)") or ""):gmatch("%d+") do
    local v = tonumber(s)
    b.sizes[#b.sizes + 1] = v
    b.cum[#b.sizes] = total
    total = total + v
  end
  if b.n == 0 then b.n = #b.sizes end
  b.total = math.max(total, 1)
  local toc = safe_read(BOOKS .. "/" .. slug .. "/toc.txt") or ""
  for idx, title in toc:gmatch("(%d+)\t([^\n]*)") do
    b.toc[#b.toc + 1] = { chunk = tonumber(idx), title = title }
  end
  return b
end

local function chunk_path(i) return string.format("%s/%s/c%04d.txt", BOOKS, book.slug, i) end

local function load_chunk(i)
  local text = safe_read(chunk_path(i)) or "# MISSING CHUNK\nCould not read this part of the book.\n"
  cur.chunk = i
  cur.L, cur.O, cur.K = wrap_chunk(text, COLS)
end

local function npages() return math.max(1, math.ceil(#cur.L / ROWS)) end

-- page (0 based) containing the line whose offset is the last one <= off
local function page_of_offset(off)
  local O = cur.O
  local lo, hi, ans = 1, #O, 1
  while lo <= hi do
    local mid = (lo + hi) // 2
    if O[mid] <= off then ans = mid; lo = mid + 1 else hi = mid - 1 end
  end
  return (ans - 1) // ROWS
end

local function cur_offset()
  return cur.O[pos.page * ROWS + 1] or 1
end

local function save_pos()
  if book and cur.L then
    safe_write(DATA .. "/" .. book.slug .. ".pos", pos.chunk .. " " .. cur_offset() .. "\n")
  end
end

local function goto_chunk(i, off)
  pos.chunk = i
  load_chunk(i)
  pos.page = off and page_of_offset(off) or 0
end

local function open_book(slug)
  local b = load_book(slug)
  if not b or b.n < 1 then return false end
  book = b
  cfg.last = slug
  save_cfg()
  local d = safe_read(DATA .. "/" .. slug .. ".pos")
  local c, o = 1, 1
  if d then
    c, o = d:match("^(%d+) (%d+)")
    c, o = tonumber(c) or 1, tonumber(o) or 1
    if c < 1 or c > b.n then c, o = 1, 1 end
  end
  goto_chunk(c, o)
  return true
end

-- re-wrap after a font / margin change, keeping the reading position
local function reflow()
  local off = cur_offset()
  layout()
  goto_chunk(pos.chunk, off)
end

local function turn(dir)
  local np = pos.page + dir
  if np >= npages() then
    if pos.chunk >= book.n then return false end
    goto_chunk(pos.chunk + 1)
  elseif np < 0 then
    if pos.chunk <= 1 then return false end
    goto_chunk(pos.chunk - 1)
    pos.page = npages() - 1
  else
    pos.page = np
  end
  return true
end

local function percent()
  local off = cur_offset()
  local base = book.cum[pos.chunk] or 0
  return math.min(100, math.floor((base + off) * 100 / book.total))
end

------------------------------------------------------------------ input
local read_key = input.read_key or solaros.read_key
local capture = input.capture_keyboard or solaros.capture_keyboard
local last_key = "-"

local KEYMAP = {}
local function map(action, list) for _, k in ipairs(list) do KEYMAP[k] = action end end
map("next", { "right", "arrowright", "pagedown", "page_down", "pgdn", "next", "space", " ", "enter", "return", "n", "j", "down", "arrowdown" })
map("prev", { "left", "arrowleft", "pageup", "page_up", "pgup", "prior", "backspace", "p", "k", "b", "up", "arrowup" })
map("menu", { "m", "escape", "esc", "tab" })
map("quit", { "q" })
map("fplus", { "+", "=", "plus", "equal", "]" })
map("fminus", { "-", "minus", "[" })

local function is_press(ev)
  local a = ev.action
  if a == nil then return true end
  if input.KEY_RELEASE ~= nil and a == input.KEY_RELEASE then return false end
  if type(a) == "string" and a:lower():find("release") then return false end
  return true
end

-- Quit swipe: in from the left edge. Gesture field names confirmed on the device (weather.lua v3).
local want_quit = false
local function is_quit(ev)
  if not ev or ev.type ~= "gesture" then return false end
  local gname = string.lower(tostring(ev.gesture_name or ev.name or ""))
  local dir = string.lower(tostring(ev.direction_name or ev.direction or ""))
  return gname:find("edge", 1, true) ~= nil and dir == "east"
end
-- Touches starting inside this band (canvas px) are the first touch of an edge swipe: ignore them as taps,
-- otherwise the swipe would also turn a page back before it quits.
local EDGE = 12

-- The screen can rotate while the app is open: re-measure, re-wrap (keeping the reading position)
local function relayout_all()
  if book and cur.L and cur.L[1] then reflow() else layout() end
end

-- returns "tap",x,y  or  "key",action,rawname  or nil when the app should exit.
-- If the canvas size changed (screen rotated) it re-wraps, calls on_draw (if given) to repaint the current
-- screen, and returns the pseudo key "noop" so every caller just loops and redraws.
local function wait_event(on_draw)
  while not solaros.should_exit() and not want_quit do
    local ev = input.read(200)
    local cw, ch = gfx.size()
    if cw ~= W or ch ~= H then
      TS = 1
      relayout_all()
      if on_draw then on_draw() end
      return "key", "noop", "noop"
    end
    if is_quit(ev) then want_quit = true; return nil end
    if ev and ev.type == "pointer" and ev.mode == input.MODE_ABSOLUTE then
      if ev.x > W or ev.y > H then TS = 2 end
      if PRESS[string.lower(tostring(ev.action_name or ""))] and ev.x / TS >= EDGE then
        return "tap", ev.x / TS, ev.y / TS
      end
    end
    if read_key then
      local ok, k = pcall(read_key)
      while ok and k do
        if k.type == "key" and is_press(k) then
          local name = tostring(k.key or k.physical_key or ""):lower():gsub("^key_", "")
          last_key = name
          local act = KEYMAP[name]
          if act then return "key", act, name end
        end
        ok, k = pcall(read_key)
      end
    end
  end
  return nil
end

local function hit(b, x, y) return b and x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h end
local function btn(x, y, w, h, id, label) return { x = x, y = y, w = w, h = h, id = id, label = label } end

local function draw_button(b, label, dim)
  gfx.color(gfx.WHITE)
  gfx.fill_rect(b.x, b.y, b.w, b.h)
  gfx.color(dim and gfx.DARK or gfx.BLACK)
  gfx.rect(b.x, b.y, b.w, b.h)
  gfx.font(gfx.FONT_BOLD)
  gfx.text(b.x + 6, b.y + b.h // 2 + 4, label or b.label or "")
  gfx.color(gfx.BLACK)
end

local function trunc(s, n)
  if #s <= n then return s end
  return s:sub(1, math.max(1, n - 2)) .. ".."
end

local function small_cols(margin) return math.max(10, (W - 2 * (margin or 12)) // 6) end

------------------------------------------------------------------ reading screen
local function draw_page()
  gfx.clear(gfx.WHITE)
  gfx.color(gfx.BLACK)
  set_font(cfg.size)
  local first = pos.page * ROWS
  for r = 1, ROWS do
    local t = cur.L[first + r]
    if not t then break end
    if t ~= "" then
      local k = cur.K[first + r]
      local x = cfg.margin
      if k == "i" then x = x + 2 * CW
      elseif k == "h" then x = x + math.max(0, (COLS - #t) // 2) * CW end
      gfx.text(math.floor(x), TOP + (r - 1) * LH + ASC, t)
    end
  end
  gfx.line(0, H - FOOT_H, W, H - FOOT_H)
  gfx.font(gfx.FONT_SMALL)
  gfx.text(cfg.margin, H - 5, string.format("%d%% ch%d/%d p%d/%d", percent(), pos.chunk, book.n, pos.page + 1, npages()))
  gfx.text(W - cfg.margin - 28, H - 5, "MENU")
  gfx.present()
end

local function run_reader()
  draw_page()
  input.clear()
  while true do
    local kind, a, b = wait_event(draw_page)
    if not kind then return "quit" end
    local act
    if kind == "tap" then
      if b >= H - FOOT_H then act = "menu"
      elseif a < W / 3 then act = "prev"
      else act = "next" end
    else
      act = a
    end
    if act == "menu" then save_pos(); return "menu"
    elseif act == "quit" then save_pos(); return "quit"
    elseif act == "next" or act == "prev" then
      if turn(act == "next" and 1 or -1) then save_pos(); draw_page() end
    elseif act == "fplus" or act == "fminus" then
      if step_size(act == "fplus" and 1 or -1) then
        save_cfg(); reflow(); save_pos(); draw_page()
      end
    end
  end
end

------------------------------------------------------------------ menu
local function run_menu()
  while true do
    gfx.clear(gfx.WHITE)
    gfx.color(gfx.BLACK)
    gfx.font(gfx.FONT_BOLD)
    gfx.text(12, 18, trunc(book.title, small_cols() - 2))
    gfx.font(gfx.FONT_SMALL)
    gfx.text(12, 34, trunc(book.author, small_cols()))
    local btns = {}
    local labels = {
      { "resume", "RESUME" }, { "toc", "CONTENTS" },
      { "lib", "LIBRARY" }, { "cal", "CALIBRATE" },
      { "fminus", "FONT -" }, { "fplus", "FONT +" },
      { "face", "FACE " .. face().name }, { "margin", "MARGIN " .. cfg.margin },
      { "quit", "QUIT" },
    }
    local bw, bh, gap = (W - 36) // 2, 28, 6
    local bar_y = H - 44
    local avail = bar_y - 46 - 14
    bh = math.min(30, math.max(18, (avail - 4 * gap) // 5))
    for k, it in ipairs(labels) do
      local c, r = (k - 1) % 2, (k - 1) // 2
      local b = btn(12 + c * (bw + 12), 46 + r * (bh + gap), bw, bh, it[1], it[2])
      btns[k] = b
      draw_button(b)
    end
    -- progress bar (tap to jump)
    local bx, bw2, by, bh2 = 12, W - 24, bar_y + 6, 14
    gfx.color(gfx.BLACK)
    gfx.rect(bx, by, bw2, bh2)
    gfx.fill_rect(bx, by, math.max(1, bw2 * percent() // 100), bh2)
    gfx.font(gfx.FONT_SMALL)
    gfx.text(bx, bar_y + 2, string.format("%d%% tap bar to jump  %s %d  %d cols", percent(), face().name, cfg.size, COLS))
    gfx.text(bx, H - 4, "last key: " .. last_key)
    gfx.present()
    input.clear()

    local kind, a, b = wait_event()
    if not kind then return "quit" end
    local act
    if kind == "key" then
      act = (a == "menu") and "resume" or a
      if act == "next" or act == "prev" then act = "resume" end
    else
      for _, bt in ipairs(btns) do if hit(bt, a, b) then act = bt.id end end
      if not act and b >= by - 10 and b <= by + bh2 + 10 and a >= bx and a <= bx + bw2 then
        local frac = math.max(0, math.min(1, (a - bx) / bw2))
        local abs = frac * book.total
        local ci = 1
        for i = 1, book.n do if (book.cum[i] or 0) <= abs then ci = i end end
        goto_chunk(ci, math.floor(abs - (book.cum[ci] or 0)) + 1)
        save_pos()
        return "read"
      end
    end
    if act == "resume" then return "read"
    elseif act == "toc" then return "toc"
    elseif act == "lib" then return "library"
    elseif act == "cal" then return "calibrate"
    elseif act == "quit" then return "quit"
    elseif act == "fplus" or act == "fminus" then
      if step_size(act == "fplus" and 1 or -1) then save_cfg(); reflow(); save_pos() end
    elseif act == "face" then
      next_face(); save_cfg(); reflow(); save_pos()
    elseif act == "margin" then
      local k = 1
      for i, m in ipairs(MARGINS) do if m == cfg.margin then k = i end end
      cfg.margin = MARGINS[k % #MARGINS + 1]; save_cfg(); reflow(); save_pos()
    end
  end
end

------------------------------------------------------------------ generic paged list (contents, library)
-- items: array of {text=, sub=, mark=}.  Returns chosen index, or nil for back, or false for quit.
local function pick_list(title, items, start_index, back_label)
  local row_h = 30
  local page = math.max(0, ((start_index or 1) - 1) // math.max(2, (H - 40 - 34) // row_h))
  while true do
    local per = math.max(2, (H - 40 - 34) // row_h)       -- recomputed each pass: the screen can rotate
    page = math.min(page, math.max(0, (#items - 1) // per))
    gfx.clear(gfx.WHITE)
    gfx.color(gfx.BLACK)
    gfx.font(gfx.FONT_BOLD)
    gfx.text(12, 18, title)
    local rows = {}
    for r = 1, per do
      local i = page * per + r
      local it = items[i]
      if not it then break end
      local y = 28 + (r - 1) * row_h
      rows[r] = { i = i, y = y }
      gfx.color(gfx.BLACK)
      gfx.line(8, y + row_h - 2, W - 8, y + row_h - 2)
      gfx.font(it.mark and gfx.FONT_BOLD or gfx.FONT_SMALL)
      gfx.text(14, y + (it.sub and 12 or 19), (it.mark and "> " or "") .. trunc(it.text, small_cols(14) - 2))
      if it.sub then
        gfx.font(gfx.FONT_SMALL)
        gfx.text(14, y + 25, trunc(it.sub, small_cols(14)))
      end
    end
    local by = H - 32
    local bw = (W - 24 - 12) // 3
    local bprev = btn(12, by, bw, 26, "prev", "PREV")
    local bnext = btn(12 + bw + 6, by, bw, 26, "next", "NEXT")
    local bback = btn(12 + 2 * (bw + 6), by, bw, 26, "back", back_label or "BACK")
    draw_button(bprev, nil, page == 0)
    draw_button(bnext, nil, (page + 1) * per >= #items)
    draw_button(bback)
    gfx.present()
    input.clear()
    local kind, a, b = wait_event()
    if not kind then return false end
    if kind == "key" then
      if a == "next" then if (page + 1) * per < #items then page = page + 1 end
      elseif a == "prev" then if page > 0 then page = page - 1 end
      elseif a == "menu" then return nil
      elseif a == "quit" then return false end
    else
      if hit(bprev, a, b) then if page > 0 then page = page - 1 end
      elseif hit(bnext, a, b) then if (page + 1) * per < #items then page = page + 1 end
      elseif hit(bback, a, b) then return nil
      else
        for _, r in ipairs(rows) do
          if b >= r.y and b < r.y + row_h then return r.i end
        end
      end
    end
  end
end

local function run_toc()
  if #book.toc == 0 then
    -- no chapter list: offer parts instead
    local items = {}
    for i = 1, book.n do items[i] = { text = "Part " .. i, mark = (i == pos.chunk) } end
    local c = pick_list("CONTENTS", items, pos.chunk)
    if c == false then return "quit" end
    if c then goto_chunk(c); save_pos(); return "read" end
    return "menu"
  end
  local items, here = {}, 1
  for i, t in ipairs(book.toc) do
    if t.chunk <= pos.chunk then here = i end
  end
  for i, t in ipairs(book.toc) do items[i] = { text = t.title, mark = (i == here) } end
  local c = pick_list("CONTENTS", items, here)
  if c == false then return "quit" end
  if c then goto_chunk(book.toc[c].chunk); save_pos(); return "read" end
  return "menu"
end

local function draw_no_books()
  gfx.clear(gfx.WHITE)
  gfx.color(gfx.BLACK)
  gfx.font(gfx.FONT_BOLD)
  gfx.text(12, 24, "NO BOOKS FOUND")
  gfx.font(gfx.FONT_SMALL)
  gfx.text(12, 46, "Run prep_books.py on a PC,")
  gfx.text(12, 60, "copy the books folder to the")
  gfx.text(12, 74, "SD card root (/books/index.txt)")
  gfx.text(12, 100, "Tap to quit")
  gfx.present()
end

local function run_library()
  load_index()
  if #index == 0 then
    draw_no_books()
    while true do
      local kind, a = wait_event(draw_no_books)
      if not kind then break end
      if not (kind == "key" and a == "noop") then break end   -- a rotation only repaints
    end
    return "quit"
  end
  local items = {}
  for i, b in ipairs(index) do
    local started = safe_read(DATA .. "/" .. b.slug .. ".pos") ~= nil
    items[i] = { text = b.title, sub = b.author .. (started and "  (reading)" or ""), mark = (book and b.slug == book.slug) }
  end
  local c = pick_list("LIBRARY", items, 1, book and "BACK" or "QUIT")
  if c == false then return "quit" end
  if c then
    if open_book(index[c].slug) then return "read" end
    return "library"
  end
  return book and "menu" or "quit"
end

------------------------------------------------------------------ calibration
-- The doc has no text-measure call, so line up the ticks with the digit groups by eye.
local function run_calibrate()
  while true do
    gfx.clear(gfx.WHITE)
    gfx.color(gfx.BLACK)
    set_font(cfg.size)
    local n = math.floor((W - 2 * cfg.margin) / CW)
    local line = ("0123456789"):rep(math.ceil(n / 10)):sub(1, n)
    for r = 1, 3 do gfx.text(cfg.margin, TOP + (r - 1) * LH + ASC, line) end
    local ty = TOP + 3 * LH + 2
    for k = 0, n // 10 do
      local x = math.floor(cfg.margin + k * 10 * CW)
      gfx.line(x, ty, x, ty + 8)
    end
    gfx.font(gfx.FONT_SMALL)
    gfx.text(cfg.margin, ty + 22, "Ticks should sit under each '0'.")
    gfx.text(cfg.margin, ty + 36, "Ticks drift right of the 0s: W -")
    gfx.text(cfg.margin, ty + 50, "Ticks drift left of the 0s:  W +")
    gfx.text(cfg.margin, ty + 64, string.format("%s %d  W %.1f  lead %d  cols %d  rows %d", face().name, cfg.size, CW, cfg.lead, COLS, ROWS))
    local y = H - 66
    local bw = (W - 24 - 18) // 4
    local bs = {
      btn(12, y, bw, 26, "wm", "W -"), btn(12 + (bw + 6), y, bw, 26, "wp", "W +"),
      btn(12 + 2 * (bw + 6), y, bw, 26, "lm", "LEAD-"), btn(12 + 3 * (bw + 6), y, bw, 26, "lp", "LEAD+"),
    }
    local done = btn(12, H - 32, W - 24, 26, "done", "DONE")
    for _, b in ipairs(bs) do draw_button(b) end
    draw_button(done)
    gfx.present()
    input.clear()
    local kind, a, b = wait_event()
    if not kind then return "quit" end
    local id
    if kind == "key" then
      if a == "menu" then id = "done" end
    else
      for _, bt in ipairs(bs) do if hit(bt, a, b) then id = bt.id end end
      if hit(done, a, b) then id = "done" end
    end
    local k, d = ckey(), face().dw(cfg.size)
    if id == "wm" then cw10[k] = math.max(20, (cw10[k] or d) - 1); layout()
    elseif id == "wp" then cw10[k] = (cw10[k] or d) + 1; layout()
    elseif id == "lm" then cfg.lead = math.max(-2, cfg.lead - 1); layout()
    elseif id == "lp" then cfg.lead = math.min(12, cfg.lead + 1); layout()
    elseif id == "done" then
      save_cfg()
      reflow()
      save_pos()
      return "menu"
    end
  end
end

------------------------------------------------------------------ main
local function main()
  load_cfg()
  layout()
  load_index()
  if capture then pcall(capture, "reader") end
  local state = "library"
  if cfg.last ~= "" and open_book(cfg.last) then state = "read" end
  while not solaros.should_exit() and not want_quit and state ~= "quit" do
    if state == "read" then state = run_reader()
    elseif state == "menu" then state = run_menu()
    elseif state == "toc" then state = run_toc()
    elseif state == "library" then state = run_library()
    elseif state == "calibrate" then state = run_calibrate()
    else state = "quit" end
  end
  if book and cur.L then save_pos() end
end

gfx.begin()
local ok, err = pcall(main)
gfx["end"]()
if not ok then error(err) end
