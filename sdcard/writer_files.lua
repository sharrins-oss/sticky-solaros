-- writer_files.lua : touch file browser for Writer (portrait or landscape).
-- Browse folders, tap a .md / .txt file to open it in Writer. NEW makes a numbered .md in the
-- folder you are looking at and opens it. OPEN button flips between Writer and Reader.
-- Run:  lua /writer_files.lua
-- Settings live in /writer_files.cfg (home=/some/folder is yours to edit; the rest is remembered).
-- Note: opening a file hands off to Writer, so closing Writer goes back to the launcher.
local solaros = require("solaros")
local rawgfx, input, storage = solaros.gfx, solaros.input, solaros.storage

------------------------------------------------------------------ settings
local CFG_FILE = "/writer_files.cfg"
local EXTS = { md = true, txt = true, markdown = true }
local IDLE_S = 300              -- quit after this long without a tap (battery)
local ROW_H = 24                -- logical pixels per list row
local BTN_H, GAP = 30, 4
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }
local cfg = { home = "/", dir = "/", sort = "name", app = "writer" }

------------------------------------------------------------------ scaling (same scheme as rss/weather)
local K, P, W, H, TS = 1, false, 400, 240, 1
local LW, LH = 400, 240
local gfx = setmetatable({
  fill_rect = function(x, y, w, h) rawgfx.fill_rect(x * K // 1, y * K // 1, math.max(1, w * K // 1), math.max(1, h * K // 1)) end,
  rect = function(x, y, w, h) rawgfx.rect(x * K // 1, y * K // 1, math.max(1, w * K // 1), math.max(1, h * K // 1)) end,
  text = function(x, y, t) rawgfx.text(x * K // 1, y * K // 1, t) end,
}, { __index = rawgfx })

------------------------------------------------------------------ helpers
-- [quit/rotate patch] swipe in from the left edge quits; the screen redraws when the device rotates
local want_quit = false
local EDGE = 12
local function setup_canvas()
  setup_canvas()
end
-- [relaunch patch] on rotation, restart this app so it gets a clean heap and the new layout
local cur_url
local function relaunch_self()
  local apps = solaros.apps
  if apps and apps.launch then pcall(apps.launch, "lua", { "/writer_files.lua" }) end
end
local function size_changed()
  local cw, ch = rawgfx.size()
  if cw ~= W or ch ~= H then relaunch_self(); TS = 1; setup_canvas(); return true end
  return false
end
local function is_quit(ev)
  if not ev or ev.type ~= "gesture" then return false end
  local gname = string.lower(tostring(ev.gesture_name or ev.name or ""))
  local dir = string.lower(tostring(ev.direction_name or ev.direction or ""))
  if gname:find("edge", 1, true) and dir == "east" then want_quit = true; return true end
  return false
end

local function short(s, n)
  s = tostring(s or "")
  if #s <= n then return s end
  return s:sub(1, math.max(1, n - 2)) .. ".."
end

local function tidy(e)
  e = tostring(e):gsub("^.-:%d+:%s*", "")
  return e
end

local function safe_read(path, max)
  local ok, data = pcall(storage.read_file, path, max or 4096)
  if ok and type(data) == "string" and #data > 0 then return data end
end

local function join(dir, name)
  if dir == "/" then return "/" .. name end
  return dir .. "/" .. name
end

local function parent(dir)
  local p = dir:match("^(.*)/[^/]+$")
  if not p or p == "" then return "/" end
  return p
end

local function ext_of(name)
  return (name:match("%.([%w]+)$") or ""):lower()
end

local function fmt_size(n)
  n = tonumber(n)
  if not n then return "" end
  if n < 1024 then return n .. "B" end
  if n < 1024 * 1024 then return (n + 512) // 1024 .. "K" end
  return string.format("%.1fM", n / (1024 * 1024))
end

local function cpl() return math.max(12, (LW - 20) // 8) end

------------------------------------------------------------------ settings file
local function save_cfg()
  pcall(storage.write_file, CFG_FILE,
    string.format("home=%s\ndir=%s\nsort=%s\napp=%s\n", cfg.home, cfg.dir, cfg.sort, cfg.app))
end

local function dir_exists(d)
  if d == "/" then return true end
  local ok, st = pcall(storage.stat, d)
  if ok and type(st) == "table" then
    return st.is_dir == true or st.type == "directory" or st.type == "dir"
  end
  local ok2, ex = pcall(storage.exists, d)
  return ok2 and ex == true
end

local function load_cfg()
  local raw = safe_read(CFG_FILE, 1024)
  if raw then
    local kv = {}
    for k, v in raw:gmatch("([%w_]+)=([^\r\n]*)") do kv[k] = v end
    if kv.home and kv.home:sub(1, 1) == "/" then cfg.home = kv.home end
    if kv.dir and kv.dir:sub(1, 1) == "/" then cfg.dir = kv.dir end
    if kv.sort == "name" or kv.sort == "date" then cfg.sort = kv.sort end
    if kv.app == "writer" or kv.app == "reader" then cfg.app = kv.app end
  end
  if cfg.home ~= "/" then cfg.home = cfg.home:gsub("/+$", "") end
  if cfg.dir ~= "/" then cfg.dir = cfg.dir:gsub("/+$", "") end
  if not dir_exists(cfg.home) then cfg.home = "/" end
  if not dir_exists(cfg.dir) then cfg.dir = cfg.home end
end

------------------------------------------------------------------ directory listing
-- storage.scandir hands back NESTED tables (not plain names), so walk the structure and
-- pick out every table that has a string `name`.
local function collect(t, out, depth)
  if type(t) ~= "table" or depth > 4 then return end
  if type(t.name) == "string" then out[#out + 1] = t; return end
  for k, v in pairs(t) do
    if type(v) == "table" then collect(v, out, depth + 1)
    elseif type(v) == "string" and math.type(k) == "integer" then out[#out + 1] = { name = v } end
  end
end

local function is_dir_entry(e, path)
  if e.is_dir == true then return true end
  if e.is_dir == false then return false end
  local t = tostring(e.type or "")
  if t == "directory" or t == "dir" then return true end
  if t == "file" then return false end
  local ok, st = pcall(storage.stat, path)               -- no type info in the entry: ask
  if ok and type(st) == "table" then
    return st.is_dir == true or st.type == "directory" or st.type == "dir"
  end
  return false
end

local names = {}          -- lowercase names in the current folder (for NEW)
local view = {}           -- rows on screen: { name, dir, size, mtime }

local function scan(dir)
  names = {}
  local raw, cursor, pages = {}, nil, 0
  while pages < 12 do
    pages = pages + 1
    local ok, res
    if cursor == nil then ok, res = pcall(storage.scandir, dir)
    else ok, res = pcall(storage.scandir, dir, cursor, 128) end
    if not ok then
      if #raw == 0 then return nil, tidy(res) end
      break
    end
    local before = #raw
    collect(res, raw, 0)
    cursor = type(res) == "table" and res.next_cursor or nil
    if cursor == nil or cursor == false or #raw == before then break end
  end
  local rows, seen = {}, {}
  for _, e in ipairs(raw) do
    local nm = e.name
    if nm ~= "." and nm ~= ".." and not seen[nm] then
      seen[nm] = true
      names[nm:lower()] = true
      if nm:sub(1, 1) ~= "." then
        local path = join(dir, nm)
        local d = is_dir_entry(e, path)
        if d or EXTS[ext_of(nm)] then
          rows[#rows + 1] = { name = nm, dir = d, size = e.size, mtime = tonumber(e.mtime) or 0 }
        end
      end
    end
  end
  table.sort(rows, function(a, b)
    if a.dir ~= b.dir then return a.dir end
    if not a.dir and cfg.sort == "date" and a.mtime ~= b.mtime then return a.mtime > b.mtime end
    local la, lb = a.name:lower(), b.name:lower()
    if la ~= lb then return la < lb end
    return a.name < b.name
  end)
  return rows
end

------------------------------------------------------------------ screen
local hits = {}
local function add_hit(x, y, w, h, id, arg) hits[#hits + 1] = { x = x, y = y, w = w, h = h, id = id, arg = arg } end
local function hit_at(x, y)
  for _, b in ipairs(hits) do
    if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then return b end
  end
end

local function draw_button(x, y, w, h, label)
  gfx.color(gfx.WHITE); gfx.fill_rect(x, y, w, h)
  gfx.color(gfx.BLACK); gfx.rect(x, y, w, h)
  gfx.font(gfx.FONT_BOLD)
  gfx.text(x + math.max(2, (w - #label * 8) // 2), y + h // 2 + 4, label)
end

local function geometry()
  local rows = P and 2 or 1
  local foot_top = LH - GAP - rows * BTN_H - (rows - 1) * GAP
  local list_top, list_bottom = 34, foot_top - 20
  local per = math.max(1, (list_bottom - list_top) // ROW_H)
  return foot_top, list_top, per
end

local status = ""

local function draw(page)
  hits = {}
  gfx.clear(gfx.WHITE)
  gfx.color(gfx.BLACK)
  gfx.font(gfx.FONT_BOLD)
  local foot_top, list_top, per = geometry()
  local pages = math.max(1, (#view + per - 1) // per)
  if page > pages then page = pages end

  local pg = page .. "/" .. pages
  local path = cfg.dir
  local maxc = cpl() - #pg - 1
  if #path > maxc then path = ".." .. path:sub(-(maxc - 2)) end
  gfx.text(10, 20, path)
  gfx.text(LW - 10 - #pg * 8, 20, pg)
  gfx.fill_rect(10, 28, LW - 20, 1)

  if #view == 0 then
    gfx.text(10, list_top + 20, "Nothing here.")
    gfx.text(10, list_top + 38, "Only .md and .txt show.")
  end
  local namew = cpl() - 2 - 6
  for k = 1, per do
    local i = (page - 1) * per + k
    local e = view[i]
    if not e then break end
    local y = list_top + (k - 1) * ROW_H
    if e.dir then
      gfx.text(10, y + 16, "> " .. short(e.name, namew + 6) .. "/")
    else
      local nm = e.name
      if #nm > namew then                       -- cut the middle, keep the extension visible
        local ext = nm:match("(%.[%w]+)$") or ""
        nm = nm:sub(1, math.max(1, namew - 2 - #ext)) .. ".." .. ext
      end
      gfx.text(10, y + 16, "  " .. nm)
      local sz = fmt_size(e.size)
      gfx.text(LW - 10 - #sz * 8, y + 16, sz)
    end
    gfx.fill_rect(10, y + ROW_H - 1, LW - 20, 1)
    add_hit(0, y, LW, ROW_H, "row", i)
  end

  gfx.text(10, foot_top - 6, short(status ~= "" and status or (#view .. " shown"), cpl()))

  local defs = {
    { "up", "UP" }, { "prev", "PREV" }, { "next", "NEXT" }, { "home", "HOME" },
    { "new", "NEW" }, { "sort", cfg.sort == "name" and "A-Z" or "DATE" },
    { "app", cfg.app == "writer" and "WRITE" or "READ" }, { "quit", "QUIT" },
  }
  local per_row = P and 4 or 8
  local bw = (LW - 20 - GAP * (per_row - 1)) // per_row
  for i, d in ipairs(defs) do
    local r, c = (i - 1) // per_row, (i - 1) % per_row
    local x = 10 + (bw + GAP) * c
    local y = foot_top + r * (BTN_H + GAP)
    draw_button(x, y, bw, BTN_H, d[2])
    add_hit(x, y, bw, BTN_H, d[1])
  end
  gfx.present()
  return page, pages, per
end

------------------------------------------------------------------ input
local function clock_ms()
  local f = solaros.time and solaros.time.uptime_ms
  if type(f) == "function" then
    local ok, v = pcall(f)
    if ok and type(v) == "number" then return v end
  end
end

local has_getch = type(rawgfx.getch) == "function"

-- returns "tap",x,y  or  "key",code  or nil after idle timeout / exit
local function wait_input()
  local t0, ticks = clock_ms(), 0
  while not solaros.should_exit() and not want_quit do
    local code
    if has_getch then
      local ok, v = pcall(rawgfx.getch, 250)
      if ok and type(v) == "number" and v > 0 then code = v end
      if not ok then has_getch = false end
    end
    if code then return "key", code end
    local ev = input.read(has_getch and 0 or 200)
    if size_changed() then return "redraw" end
    if is_quit(ev) then return nil end
    if ev then t0, ticks = clock_ms(), 0 else ticks = ticks + 1 end
    local t1 = clock_ms()
    if (t0 and t1 and t1 - t0 > IDLE_S * 1000) or (not t1 and ticks > IDLE_S * 4) then return nil end
    if ev and ev.type == "pointer" and ev.mode == input.MODE_ABSOLUTE then
      if ev.x > W or ev.y > H then TS = 2 end
      if PRESS[string.lower(tostring(ev.action_name or ""))] and ev.x / TS >= EDGE then
        return "tap", ev.x / (K * TS), ev.y / (K * TS)
      end
    end
  end
end

-- keys: n/space next, p prev, Backspace or b up a folder, h home, c create, s sort, m app, q quit,
-- 1-9 open that row on the page
local function key_action(c, page, per)
  if c >= 49 and c <= 57 then
    local i = (page - 1) * per + (c - 48)
    return view[i] and { id = "row", arg = i } or nil
  end
  if c == 110 or c == 78 or c == 32 or c == 131 or c == 129 then return { id = "next" } end
  if c == 112 or c == 80 or c == 130 or c == 128 then return { id = "prev" } end
  if c == 8 or c == 127 or c == 98 or c == 66 then return { id = "up" } end
  if c == 104 or c == 72 then return { id = "home" } end
  if c == 99 or c == 67 then return { id = "new" } end
  if c == 115 or c == 83 then return { id = "sort" } end
  if c == 109 or c == 77 then return { id = "app" } end
  if c == 113 or c == 81 then return { id = "quit" } end
end

------------------------------------------------------------------ opening files
local gfx_open = false
local launched = false

local function open_file(path)
  cfg.last = path
  save_cfg()
  if gfx_open then rawgfx["end"](); gfx_open = false end
  local ok, err = pcall(solaros.apps.launch, cfg.app, { path })
  if ok then launched = true; return true end
  rawgfx.begin(); gfx_open = true
  status = "launch failed: " .. tidy(err)
  return false
end

local function new_file()
  local path
  for n = 1, 999 do
    local nm = string.format("note-%03d.md", n)
    local okx, ex = pcall(storage.exists, join(cfg.dir, nm))
    if not names[nm:lower()] and not (okx and ex) then
      path = join(cfg.dir, nm)
      break
    end
  end
  if not path then status = "no free note-NNN.md name"; return false end
  local ok, err = pcall(storage.write_file, path, "")
  if not ok then ok, err = pcall(storage.write_file, path, "\n") end
  if not ok then status = "create failed: " .. tidy(err); return false end
  return open_file(path)
end

------------------------------------------------------------------ main
local function refresh()
  local rows, err = scan(cfg.dir)
  if not rows then
    view = {}
    status = "cannot read: " .. tostring(err)
  else
    view = rows
  end
end

local function main()
  W, H = rawgfx.size()
  P = H > W
  K = math.min(W, H) / 240
  LW, LH = math.floor(W / K), math.floor(H / K)
  load_cfg()
  refresh()
  local page = 1
  input.clear()
  while not solaros.should_exit() and not launched and not want_quit do
    local pages, per
    page, pages, per = draw(page)
    status = ""
    local b
    while not b do
      local kind, x, y = wait_input()
      if not kind then return end
      if kind == "redraw" then b = { id = "redraw" }
      elseif kind == "tap" then b = hit_at(x, y) else b = key_action(x, page, per) end
    end
    if b.id == "quit" then return
    elseif b.id == "next" then if page < pages then page = page + 1 end
    elseif b.id == "prev" then if page > 1 then page = page - 1 end
    elseif b.id == "up" then
      if cfg.dir ~= "/" then cfg.dir = parent(cfg.dir); page = 1; save_cfg(); refresh() end
    elseif b.id == "home" then
      cfg.dir = cfg.home; page = 1; save_cfg(); refresh()
    elseif b.id == "sort" then
      cfg.sort = (cfg.sort == "name") and "date" or "name"; page = 1; save_cfg(); refresh()
    elseif b.id == "app" then
      cfg.app = (cfg.app == "writer") and "reader" or "writer"; save_cfg()
    elseif b.id == "new" then
      new_file()
      if not launched then refresh() end
    elseif b.id == "row" then
      local e = view[b.arg]
      if e then
        if e.dir then
          cfg.dir = join(cfg.dir, e.name); page = 1; save_cfg(); refresh()
        else
          open_file(join(cfg.dir, e.name))
        end
      end
    end
  end
end

rawgfx.begin(); gfx_open = true
local okm, err = pcall(main)
if gfx_open then rawgfx["end"]() end
if not okm then error(err) end
