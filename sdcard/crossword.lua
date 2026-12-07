-- Guardian crosswords for SolarOS (touch, portrait or landscape).
-- SYNC lists recent puzzles from the Guardian crossword feed. Tap one to download it (Wi-Fi on
-- only for the download), then solve offline with the on-screen keyboard. Progress autosaves.
-- Run:  lua /crossword.lua
-- v2 (2 Dec): swipe in from the left edge to quit (progress is saved), and the screen redraws when
-- the device rotates. UNTESTED on the device. Fixed: pressing a key on the puzzle list crashed.
-- v2.1 (3 Dec): HIDE button / "/" key hides the on-screen keyboard and zooms the grid (scrolls with the word).
local solaros = require("solaros")
local rawgfx, input, storage = solaros.gfx, solaros.input, solaros.storage

------------------------------------------------------------------ settings
local DIR = "/crossword"
local INDEX = DIR .. "/index.txt"
local PREFS = DIR .. "/prefs.txt"      -- hide=1 when the on-screen keyboard is hidden
local FEED = "https://www.theguardian.com/crosswords/rss"
local MAX_INDEX = 60
local MAX_PAYLOAD = 90000   -- bytes of puzzle JSON we are willing to collect
local IDLE_S = 600
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }

------------------------------------------------------------------ scaling (same scheme as weather/rss)
local K, P, W, H, TS = 1, false, 400, 240, 1
local LW, LH = 400, 240
local gfx = setmetatable({
  fill_rect = function(x, y, w, h) rawgfx.fill_rect(x * K // 1, y * K // 1, math.max(1, w * K // 1), math.max(1, h * K // 1)) end,
  rect = function(x, y, w, h) rawgfx.rect(x * K // 1, y * K // 1, math.max(1, w * K // 1), math.max(1, h * K // 1)) end,
  text = function(x, y, t) rawgfx.text(x * K // 1, y * K // 1, t) end,
  line = function(a, b, c, d) rawgfx.line(a * K // 1, b * K // 1, c * K // 1, d * K // 1) end,
}, { __index = rawgfx })

-- the canvas can change size mid-app (tilt rotation): re-measure, every screen redraws from scratch
local function setup_canvas()
  W, H = rawgfx.size()
  P = H > W
  K = math.min(W, H) / 240
  LW, LH = math.floor(W / K), math.floor(H / K)
end

local function size_changed()
  local cw, ch = rawgfx.size()
  if cw ~= W or ch ~= H then
    TS = 1
    setup_canvas()
    return true
  end
  return false
end

-- Quit swipe: in from the left edge (field names verified on the device in weather.lua)
local want_quit = false
local function is_quit(ev)
  if not ev or ev.type ~= "gesture" then return false end
  local gname = string.lower(tostring(ev.gesture_name or ev.name or ""))
  local dir = string.lower(tostring(ev.direction_name or ev.direction or ""))
  if gname:find("edge", 1, true) and dir == "east" then
    want_quit = true
    return true
  end
  return false
end

------------------------------------------------------------------ helpers
local function short(s, n)
  s = tostring(s or ""):gsub("%s+", " ")
  return #s > n and s:sub(1, n) or s
end

local function safe_read(path, max)
  local ok, data = pcall(storage.read_file, path, max or 65536)
  if ok and type(data) == "string" and #data > 0 then return data end
end

local function sleep(ms)
  local f = solaros.time and solaros.time.sleep_ms
  if type(f) == "function" and pcall(f, ms) then return end
  pcall(input.read, ms)
end

local function tidy(e)
  e = tostring(e):gsub("^.-:%d+:%s*", "")
  e = e:gsub("bad argument #(%d+) to '[^']*' %(([^)]*)%)", "arg%1 %2")
  return e
end

local HAS_UTF8 = type(utf8) == "table"
local NAMED = {
  amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ", ndash = "-", mdash = "-",
  lsquo = "'", rsquo = "'", ldquo = '"', rdquo = '"', hellip = "...", pound = "GBP ", euro = "EUR ",
}
local CP = {
  [0x2018] = "'", [0x2019] = "'", [0x201C] = '"', [0x201D] = '"', [0x2013] = "-", [0x2014] = "-",
  [0x2026] = "...", [0xA0] = " ", [0xA3] = "GBP ", [0x20AC] = "EUR ", [0x200B] = "", [0xFEFF] = "",
}
local LATIN1 = "AAAAAAACEEEEIIII" .. "DNOOOOOxOUUUUYTs" .. "aaaaaaaceeeeiiii" .. "dnooooo/ouuuuyty"

local function cpchar(n)
  if not n or n <= 0 or n >= 0x110000 then return "" end
  if HAS_UTF8 then return utf8.char(n) end
  return n < 128 and string.char(n) or ""
end

local function decode(s)
  if not s:find("&", 1, true) then return s end
  s = s:gsub("&#[xX](%x+);", function(h) return cpchar(tonumber(h, 16)) end)
  s = s:gsub("&#(%d+);", function(d) return cpchar(tonumber(d)) end)
  s = s:gsub("&(%a+);", function(n) return NAMED[n] end)
  return s
end

local function ascii(s)
  if not s:find("[\128-\255]") then return s end
  if HAS_UTF8 then
    local ok, out = pcall(function()
      local t = {}
      for _, cp in utf8.codes(s, true) do
        if cp < 128 then t[#t + 1] = string.char(cp)
        elseif CP[cp] then t[#t + 1] = CP[cp]
        elseif cp >= 0xC0 and cp <= 0xFF then t[#t + 1] = LATIN1:sub(cp - 0xBF, cp - 0xBF) end
      end
      return table.concat(t)
    end)
    if ok then return out end
  end
  return (s:gsub("[\128-\255]", ""))
end

local function clean(s)
  if not s or s == "" then return "" end
  s = s:gsub("<!%[CDATA%[(.-)%]%]>", "%1")
  s = decode(s)
  s = s:gsub("<%s*/?%s*(%a[%w]*)[^>]*>", " ")
  s = decode(s)
  s = ascii(s)
  s = s:gsub("%c", " "):gsub("%s+", " ")
  return (s:match("^%s*(.-)%s*$"))
end

local function wrap(text, n, maxlines)
  local lines, cur = {}, ""
  for w in text:gmatch("%S+") do
    local word = w
    while #word > n do
      if cur ~= "" then lines[#lines + 1] = cur; cur = "" end
      lines[#lines + 1] = word:sub(1, n)
      word = word:sub(n + 1)
    end
    if cur == "" then cur = word
    elseif #cur + 1 + #word <= n then cur = cur .. " " .. word
    else lines[#lines + 1] = cur; cur = word end
  end
  if cur ~= "" then lines[#lines + 1] = cur end
  if maxlines and #lines > maxlines then
    local cut = {}
    for i = 1, maxlines do cut[i] = lines[i] end
    local l = cut[maxlines]
    if #l > n - 2 then l = l:sub(1, n - 2) end
    cut[maxlines] = l .. ".."
    lines = cut
  end
  return lines
end

------------------------------------------------------------------ tiny JSON decoder
local ESC = { n = "\n", t = "\t", r = "\r", b = "\b", f = "\f", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }

local function json_decode(s)
  local pos = 1
  local val
  local function ws() pos = s:find("[^ \t\r\n]", pos) or (#s + 1) end
  local function str()
    local out, i = {}, pos + 1
    while true do
      local j = s:find('["\\]', i)
      if not j then error("unterminated string") end
      out[#out + 1] = s:sub(i, j - 1)
      if s:sub(j, j) == '"' then pos = j + 1; break end
      local c = s:sub(j + 1, j + 1)
      if c == "u" then
        local cp = tonumber(s:sub(j + 2, j + 5), 16) or 63
        i = j + 6
        if cp >= 0xD800 and cp < 0xDC00 and s:sub(j + 6, j + 7) == "\\u" then
          local lo = tonumber(s:sub(j + 8, j + 11), 16) or 0xDC00
          cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00)
          i = j + 12
        end
        out[#out + 1] = cpchar(cp)
      else
        out[#out + 1] = ESC[c] or c
        i = j + 2
      end
    end
    return table.concat(out)
  end
  function val()
    ws()
    local c = s:sub(pos, pos)
    if c == "{" then
      local t = {}
      pos = pos + 1; ws()
      if s:sub(pos, pos) == "}" then pos = pos + 1; return t end
      while true do
        ws()
        if s:sub(pos, pos) ~= '"' then error("bad object key at " .. pos) end
        local k = str()
        ws()
        if s:sub(pos, pos) ~= ":" then error("expected : at " .. pos) end
        pos = pos + 1
        t[k] = val()
        ws()
        local d = s:sub(pos, pos); pos = pos + 1
        if d == "}" then return t elseif d ~= "," then error("bad object at " .. pos) end
      end
    elseif c == "[" then
      local t = {}
      pos = pos + 1; ws()
      if s:sub(pos, pos) == "]" then pos = pos + 1; return t end
      while true do
        t[#t + 1] = val()
        ws()
        local d = s:sub(pos, pos); pos = pos + 1
        if d == "]" then return t elseif d ~= "," then error("bad array at " .. pos) end
      end
    elseif c == '"' then return str()
    elseif s:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
    elseif s:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
    elseif s:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
    else
      local num = s:match("^-?%d+%.?%d*[eE]?[+-]?%d*", pos)
      if not num or num == "" then error("unexpected '" .. c .. "' at " .. pos) end
      pos = pos + #num
      return tonumber(num)
    end
  end
  return val()
end

------------------------------------------------------------------ index of known puzzles
local index = {}          -- { link, kind, num, title, done }
local status_line = ""

local function key_of(e) return e.kind .. "-" .. e.num end
local function puz_path(e) return DIR .. "/" .. key_of(e) .. ".txt" end
local function sav_path(e) return DIR .. "/" .. key_of(e) .. ".sav" end

local function load_index()
  index = {}
  local raw = safe_read(INDEX, 65536)
  if not raw then return end
  for line in raw:gmatch("(.-)\n") do
    local link, kind, num, title, done = line:match("^([^\t]*)\t([^\t]*)\t(%d+)\t([^\t]*)\t(%d)$")
    if link then index[#index + 1] = { link = link, kind = kind, num = num, title = title, done = done == "1" } end
  end
end

local function save_index()
  local out = {}
  for _, e in ipairs(index) do
    out[#out + 1] = table.concat({ e.link, e.kind, e.num, e.title, e.done and "1" or "0" }, "\t")
  end
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, INDEX, table.concat(out, "\n") .. "\n")
end

local function merge_feed(items)
  local old = {}
  for _, e in ipairs(index) do old[key_of(e)] = e end
  local out = {}
  for _, it in ipairs(items) do
    local k = it.kind .. "-" .. it.num
    local o = old[k]
    it.done = o and o.done or false
    old[k] = nil
    out[#out + 1] = it
  end
  for _, e in ipairs(index) do          -- keep downloaded puzzles that dropped off the feed
    if old[key_of(e)] and e.done then out[#out + 1] = e end
  end
  while #out > MAX_INDEX do out[#out] = nil end
  index = out
  save_index()
end

------------------------------------------------------------------ network
local we_started = false
local function wifi_text()
  local ok, t = pcall(solaros.wifi.status_text)
  return ok and tostring(t) or "?"
end
local function wifi_up() return wifi_text():sub(1, 2) == "up" end
local function wait_up(ms)
  local waited = 0
  while waited < ms and not solaros.should_exit() do
    if wifi_up() then return true end
    sleep(500); waited = waited + 500
  end
  return wifi_up()
end
local function wifi_connect(say)
  if wifi_up() then return true end
  local t = wifi_text()
  we_started = true
  if t == "off" then
    pcall(solaros.wifi.start); sleep(800)
    pcall(solaros.wifi.connect_saved)
  elseif t:sub(1, 10) ~= "connecting" then
    pcall(solaros.wifi.connect_saved)
  end
  if wait_up(30000) then return true end
  say("kicking wifi...")
  pcall(solaros.wifi.stop); sleep(1500)
  pcall(solaros.wifi.start); sleep(1000)
  pcall(solaros.wifi.connect_saved)
  return wait_up(20000)
end
local function wifi_off()
  if we_started then
    pcall(solaros.wifi.disconnect)
    pcall(solaros.wifi.stop)
    we_started = false
  end
end

local function tagraw(s, name)
  local init, nl = 1, #name
  while true do
    local i = s:find("<" .. name, init, true)
    if not i then return nil end
    local c = s:sub(i + nl + 1, i + nl + 1)
    if c == ">" or c == " " or c == "/" or c == "\n" or c == "\t" or c == "\r" then
      local j = s:find(">", i, true)
      if not j or s:sub(j - 1, j - 1) == "/" then return nil end
      local k = s:find("</" .. name .. ">", j + 1, true)
      if not k then return nil end
      local inner = s:sub(j + 1, k - 1)
      inner = inner:gsub("^%s*<!%[CDATA%[(.*)%]%]>%s*$", "%1")
      return inner
    end
    init = i + 1
  end
end

local function parse_list(body)
  local items, pos = {}, 1
  while #items < MAX_INDEX do
    local s = body:find("<item[%s>]", pos)
    if not s then break end
    local _, e2 = body:find("</item>", s, true)
    if not e2 then break end
    local chunk = body:sub(s, e2)
    pos = e2 + 1
    local link = (tagraw(chunk, "link") or ""):match("^%s*(.-)%s*$")
    local kind, num = link:match("/crosswords/([%a%-]+)/(%d+)")
    local title = clean(tagraw(chunk, "title") or "")
    if kind and num then
      items[#items + 1] = { link = link, kind = kind, num = num, title = title ~= "" and title or (kind .. " " .. num) }
    end
  end
  return items
end

-- Streams the puzzle page and keeps only the puzzle JSON (it sits ~300KB into a ~450KB page,
-- past the 256KB http.get cap). Returns the still-escaped attribute text, or nil + error.
local function kv(ev)
  local out = {}
  for k, v in pairs(ev) do
    if k ~= "data" then out[#out + 1] = tostring(k) .. "=" .. tostring(v) end
  end
  table.sort(out)
  return short(table.concat(out, " "), 90)
end

local function scan_stream(h)
  local buf, payload, state, seen, idle, diag = "", {}, 0, 0, 0, nil
  local plen = 0
  while not solaros.should_exit() and not want_quit do
    local ok, ev = pcall(solaros.http.stream_read, h, 2000)
    if not ok then return nil, "read: " .. tidy(ev) end
    if ev == nil then
      idle = idle + 1
      if idle > 20 then return nil, "stalled after " .. seen .. " bytes" end
      is_quit(input.read(0))          -- a quit swipe during the download cancels it
    else
      idle = 0
      local kind = ev.type or ev.event or ev.kind or (type(ev.data) == "string" and "data") or "?"
      if kind == "response" then
        if ev.status_code and ev.status_code ~= 200 then return nil, "HTTP " .. tostring(ev.status_code) end
      elseif kind == "data" then
        local c = ev.data
        if type(c) == "string" then
          seen = seen + #c
          buf = buf .. c
          if state == 0 then
            local _, j = buf:find('name="CrosswordComponent"', 1, true)
            if j then buf = buf:sub(j + 1); state = 1 else buf = buf:sub(-26) end
          end
          if state == 1 then
            local _, j = buf:find('props="', 1, true)
            if j then buf = buf:sub(j + 1); state = 2 else buf = buf:sub(-8) end
          end
          if state == 2 then
            local q = buf:find('"', 1, true)
            if q then
              payload[#payload + 1] = buf:sub(1, q - 1)
              return table.concat(payload)
            end
            payload[#payload + 1] = buf
            plen = plen + #buf
            buf = ""
            if plen > MAX_PAYLOAD then return nil, "puzzle data too big" end
          end
        end
      elseif kind == "complete" then
        return nil, "no puzzle data in " .. seen .. " bytes" .. (diag and (" " .. diag) or "")
      elseif kind == "error" then
        return nil, "stream error " .. kv(ev)
      elseif kind ~= "header" then
        diag = diag or ("ev:" .. kv(ev))
      end
    end
  end
  return nil, "cancelled"
end

-- turns the puzzle JSON into a compact line file; returns true or nil + error
local function build_puzzle(entry, text)
  local ok, root = pcall(json_decode, decode(text))
  if not ok then return nil, "json: " .. tidy(root) end
  local c = type(root) == "table" and (root.data or root) or nil
  if type(c) ~= "table" or type(c.entries) ~= "table" or type(c.dimensions) ~= "table" then
    return nil, "unexpected puzzle format"
  end
  local cols, rows = tonumber(c.dimensions.cols), tonumber(c.dimensions.rows)
  if not cols or not rows or cols < 1 or rows < 1 or cols > 25 or rows > 25 then return nil, "bad grid size" end
  local out = { string.format("#\t%s\t%s\t%d\t%d", entry.kind, entry.num, cols, rows) .. "\t" ..
    (clean(tostring(c.name or entry.title))) }
  local n = 0
  for _, e in ipairs(c.entries) do
    local pos = e.position or {}
    local dir = (e.direction == "down") and "D" or "A"
    local len = tonumber(e.length)
    local x, y = tonumber(pos.x), tonumber(pos.y)
    if len and x and y then
      local sol = tostring(e.solution or ""):upper():gsub("[^A-Z]", "")
      if #sol ~= len then sol = "" end
      out[#out + 1] = table.concat({ "E", tostring(e.humanNumber or e.number or "?"), dir, x, y, len, sol,
        clean(tostring(e.clue or "")) }, "\t")
      n = n + 1
    end
  end
  if n == 0 then return nil, "no clues found" end
  pcall(storage.makedirs, DIR)
  local wok, werr = pcall(storage.write_file, puz_path(entry), table.concat(out, "\n") .. "\n")
  if not wok then return nil, "save: " .. tostring(werr) end
  return true
end

local function download(entry)
  local ok, h = pcall(solaros.http.stream_open, "GET", entry.link, nil, nil, 15000)
  if not ok then return nil, "open: " .. tidy(h) end
  local text, err = scan_stream(h)
  pcall(solaros.http.stream_close, h)
  if not text then return nil, err end
  return build_puzzle(entry, text)
end

local function fetch_list()
  local ok, r = pcall(solaros.http.request, "GET", FEED, nil, nil, 15000)
  if not ok then return nil, "get: " .. tidy(r) end
  if type(r) ~= "table" or r.status_code ~= 200 or not r.body then
    return nil, "HTTP " .. tostring(type(r) == "table" and r.status_code or r)
  end
  local items = parse_list(r.body)
  if #items == 0 then return nil, "no puzzles in feed" end
  return items
end

------------------------------------------------------------------ drawing basics
local hits = {}
local function add_hit(x, y, w, h, id, arg) hits[#hits + 1] = { x = x, y = y, w = w, h = h, id = id, arg = arg } end
local function hit_at(x, y)
  for _, b in ipairs(hits) do
    if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then return b end
  end
end
local function cpl() return math.max(12, (LW - 20) // 8) end

local function draw_button(x, y, w, h, label, inverted)
  gfx.color(inverted and gfx.BLACK or gfx.WHITE); gfx.fill_rect(x, y, w, h)
  gfx.color(inverted and gfx.WHITE or gfx.BLACK); gfx.rect(x, y, w, h)
  if inverted then gfx.color(gfx.WHITE) else gfx.color(gfx.BLACK) end
  gfx.font(gfx.FONT_BOLD)
  gfx.text(x + math.max(2, (w - #label * 8) // 2), y + h // 2 + 4, label)
  gfx.color(gfx.BLACK)
end

local function begin_screen()
  hits = {}
  gfx.clear(gfx.WHITE)
  gfx.color(gfx.BLACK)
  gfx.font(gfx.FONT_BOLD)
end

local function button_row(defs, y, h)
  local n = #defs
  local bw = (LW - 20 - 6 * (n - 1)) // n
  for i, d in ipairs(defs) do
    local x = 10 + (bw + 6) * (i - 1)
    draw_button(x, y, bw, h or 32, d[2])
    add_hit(x, y, bw, h or 32, d[1])
  end
end

local wait_tap

local function message_screen(title, lines)
  begin_screen()
  gfx.text(10, 20, title)
  gfx.fill_rect(10, 28, LW - 20, 1)
  local y = 50
  for _, l in ipairs(lines) do
    for _, w in ipairs(wrap(l, cpl())) do
      if y < LH - 20 then gfx.text(10, y, w) end
      y = y + 16
    end
    y = y + 6
  end
  gfx.present()
end

------------------------------------------------------------------ puzzle model + state
local G = nil   -- current game

local function load_game(entry)
  local raw = safe_read(puz_path(entry), 65536)
  if not raw then return nil end
  local lines = {}
  for l in raw:gmatch("(.-)\n") do lines[#lines + 1] = l end
  local kind, num, cols, rows, name = (lines[1] or ""):match("^#\t([^\t]*)\t(%d+)\t(%d+)\t(%d+)\t(.*)$")
  -- the match above returns kind, num, cols, rows, name in that order
  if not kind then return nil end
  local g = { entry = entry, kind = kind, cols = tonumber(cols), rows = tonumber(rows), name = name,
    ents = {}, cell = {}, num = {}, fill = {}, wrong = {}, hassol = true }
  for i = 2, #lines do
    local hn, dir, x, y, len, sol, clue = lines[i]:match("^E\t([^\t]*)\t([AD])\t(%d+)\t(%d+)\t(%d+)\t([^\t]*)\t(.*)$")
    if hn then
      local e = { hn = hn, dir = dir, x = tonumber(x), y = tonumber(y), len = tonumber(len), sol = sol, clue = clue }
      g.ents[#g.ents + 1] = e
      if sol == "" then g.hassol = false end
    end
  end
  for idx, e in ipairs(g.ents) do
    for k = 0, e.len - 1 do
      local x = e.x + (e.dir == "A" and k or 0)
      local y = e.y + (e.dir == "D" and k or 0)
      if x < g.cols and y < g.rows then
        local key = y * g.cols + x + 1
        g.cell[key] = g.cell[key] or {}
        g.cell[key][e.dir] = { ent = idx, k = k }
        if k == 0 and not g.num[key] then g.num[key] = e.hn end
      end
    end
  end
  for key = 1, g.cols * g.rows do g.fill[key] = "." end
  local sav = safe_read(sav_path(entry), 4096)
  if sav then
    local s = sav:match("\n([^\n]*)")
    if s and #s == g.cols * g.rows then
      for key = 1, #s do g.fill[key] = s:sub(key, key) end
    end
  end
  local first = g.ents[1]
  g.cx, g.cy, g.dir = first.x, first.y, first.dir
  local pr = safe_read(PREFS, 32)
  g.hide = pr ~= nil and pr:find("hide=1", 1, true) ~= nil
  return g
end

local function gkey(g, x, y) return y * g.cols + x + 1 end

local function counts(g)
  local filled, total = 0, 0
  for key = 1, g.cols * g.rows do
    if g.cell[key] then
      total = total + 1
      if g.fill[key] ~= "." then filled = filled + 1 end
    end
  end
  return filled, total
end

local function is_solved(g)
  if not g.hassol then return false end
  for _, e in ipairs(g.ents) do
    for k = 0, e.len - 1 do
      local x = e.x + (e.dir == "A" and k or 0)
      local y = e.y + (e.dir == "D" and k or 0)
      if g.fill[gkey(g, x, y)] ~= e.sol:sub(k + 1, k + 1) then return false end
    end
  end
  return true
end

local function save_game(g)
  local filled, total = counts(g)
  local solved = is_solved(g)
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, sav_path(g.entry),
    string.format("%d %d %d\n%s\n", filled, total, solved and 1 or 0, table.concat(g.fill)))
end

-- the entry the cursor is in (switches direction if the cell only has the other one)
local function cur_entry(g)
  local c = g.cell[gkey(g, g.cx, g.cy)]
  if not c then return nil end
  local r = c[g.dir]
  if not r then
    g.dir = (g.dir == "A") and "D" or "A"
    r = c[g.dir]
  end
  return g.ents[r.ent], r.k, r.ent
end

local function entry_cell(e, k)
  return e.x + (e.dir == "A" and k or 0), e.y + (e.dir == "D" and k or 0)
end

------------------------------------------------------------------ game drawing
-- smallest shift of window start `o` (v cells wide, n total) that shows cells lo..hi.
-- A word longer than the window just keeps the cursor `c` in view.
local function fit_axis(o, v, n, lo, hi, c)
  if v >= n then return 0 end
  if hi - lo + 1 > v then lo, hi = c, c end
  if lo < o then o = lo elseif hi > o + v - 1 then o = hi - v + 1 end
  return math.max(0, math.min(n - v, o))
end

-- With the keyboard hidden (g.hide) the grid is drawn bigger as a window (vc x vr cells, starting
-- at column ox / row oy) that follows the current word, and the freed space goes to the clues.
local function layout(g)
  local L = {}
  local hide = g.hide and true or false
  L.hide = hide
  if P then
    L.gy = 22
    L.by, L.bh = LH - 30, 26
    if hide then
      L.cs = 24
      L.vc = math.min(g.cols, (LW - 4) // L.cs)
      L.vr = math.max(1, math.min(g.rows, (L.by - 4 - L.gy - 76) // L.cs))
    else
      L.cs = math.min((LW - 6) // g.cols, 18)
      L.vc, L.vr = g.cols, g.rows
    end
    L.gx = (LW - L.cs * L.vc) // 2
    L.kw, L.kh = LW // 10, 24
    L.kx = (LW - L.kw * 10) // 2
    L.ky = L.by - 2 - 3 * L.kh
    L.px, L.pw = 10, LW - 20
    L.py = L.gy + L.cs * L.vr + 4
    if hide then L.lines = math.max(1, (L.by - 6 - (L.py + 12)) // 16 + 1)
    else L.lines = math.max(1, math.min(3, (L.ky - L.py + 2) // 16)) end
    L.chit = hide and (L.by - 2 - L.py) or (L.ky - L.py)
    L.labels = { "PREV", "NEXT", "CHK", hide and "KEYS" or "HIDE", "MENU" }
  else
    L.gx, L.gy = 4, 3
    L.by, L.bh = LH - 30, 26
    if hide then
      L.cs = 22
      L.vr = math.min(g.rows, (LH - 6) // L.cs)
      L.vc = math.min(g.cols, (LW - 160) // L.cs)
      L.lines = math.max(1, (L.by - 28 - 14) // 16 + 1)
    else
      L.cs = math.min((LH - 6) // g.rows, 18)
      L.vc, L.vr = g.cols, g.rows
      L.lines = 4
    end
    L.px = L.gx + L.cs * L.vc + 6
    L.pw = LW - L.px - 4
    L.kw, L.kh = L.pw // 10, 24
    L.kx = L.px
    L.ky = 18 + 16 * L.lines + 4
    L.py = 0
    L.chit = hide and (L.by - 24) or L.ky
    L.labels = { "PREV", "NEXT", "CHK", "MENU" }
    L.tx, L.ty, L.tw, L.th = L.px + L.pw - 40, L.by - 22, 40, 18      -- small HIDE / KEYS button
  end
  L.gw, L.gh = L.cs * L.vc, L.cs * L.vr
  local e = cur_entry(g)
  local xlo, xhi, ylo, yhi = g.cx, g.cx, g.cy, g.cy
  if e then
    if e.dir == "A" then xlo, xhi = e.x, e.x + e.len - 1 else ylo, yhi = e.y, e.y + e.len - 1 end
  end
  g.ox = fit_axis(g.ox or 0, L.vc, g.cols, xlo, xhi, g.cx)
  g.oy = fit_axis(g.oy or 0, L.vr, g.rows, ylo, yhi, g.cy)
  L.ox, L.oy = g.ox, g.oy
  return L
end

local GLYPH = {
  A = "01110 10001 10001 11111 10001 10001 10001",
  B = "11110 10001 10001 11110 10001 10001 11110",
  C = "01110 10001 10000 10000 10000 10001 01110",
  D = "11110 10001 10001 10001 10001 10001 11110",
  E = "11111 10000 10000 11110 10000 10000 11111",
  F = "11111 10000 10000 11110 10000 10000 10000",
  G = "01110 10001 10000 10111 10001 10001 01111",
  H = "10001 10001 10001 11111 10001 10001 10001",
  I = "01110 00100 00100 00100 00100 00100 01110",
  J = "00111 00010 00010 00010 00010 10010 01100",
  K = "10001 10010 10100 11000 10100 10010 10001",
  L = "10000 10000 10000 10000 10000 10000 11111",
  M = "10001 11011 10101 10101 10001 10001 10001",
  N = "10001 11001 10101 10011 10001 10001 10001",
  O = "01110 10001 10001 10001 10001 10001 01110",
  P = "11110 10001 10001 11110 10000 10000 10000",
  Q = "01110 10001 10001 10001 10101 10010 01101",
  R = "11110 10001 10001 11110 10100 10010 10001",
  S = "01111 10000 10000 01110 00001 00001 11110",
  T = "11111 00100 00100 00100 00100 00100 00100",
  U = "10001 10001 10001 10001 10001 10001 01110",
  V = "10001 10001 10001 10001 10001 01010 00100",
  W = "10001 10001 10001 10101 10101 11011 10001",
  X = "10001 10001 01010 00100 01010 10001 10001",
  Y = "10001 10001 01010 00100 00100 00100 00100",
  Z = "11111 00001 00010 00100 01000 10000 11111",
}

-- grid letters are drawn from 5x7 pixel shapes (2px strokes when the cell is big enough), because
-- the built-in 8px font made M and H look alike at this size
local GCACHE = {}
local USE_BITMAP = type(rawgfx.bitmap) == "function"
local function glyph_data(ch, sc)       -- packed 1-bit rows (LSB first) for gfx.bitmap
  local key = ch .. sc
  local d = GCACHE[key]
  if d then return d end
  local rows, w = {}, 5 * sc
  local bpr = (w + 7) // 8
  for row in GLYPH[ch]:gmatch("%d+") do
    local bytes = {}
    for b = 1, bpr do bytes[b] = 0 end
    for c = 1, 5 do
      if row:sub(c, c) == "1" then
        for k = 0, sc - 1 do
          local px = (c - 1) * sc + k
          bytes[px // 8 + 1] = bytes[px // 8 + 1] | (1 << (px % 8))
        end
      end
    end
    local str = string.char(table.unpack(bytes))
    for _ = 1, sc do rows[#rows + 1] = str end
  end
  d = table.concat(rows)
  GCACHE[key] = d
  return d
end

local function draw_letter(cx, cy, cs, ch)
  local g = GLYPH[ch]
  if not g then gfx.text(cx + (cs - 8) // 2 + 2, cy + cs - 3, ch); return end
  local sc = cs >= 15 and 2 or 1
  local gx = cx + cs - 5 * sc - 2
  local gy = cy + cs - 7 * sc - 1
  if USE_BITMAP then          -- one native call per letter instead of a dozen rectangles
    local ok = pcall(rawgfx.bitmap, math.floor(gx * K), math.floor(gy * K), 5 * sc, 7 * sc, glyph_data(ch, sc))
    if ok then return end
    USE_BITMAP = false
  end
  local r = 0
  for row in g:gmatch("%d+") do
    local c = 1
    while c <= 5 do
      if row:sub(c, c) == "1" then
        local e = c
        while e < 5 and row:sub(e + 1, e + 1) == "1" do e = e + 1 end
        gfx.fill_rect(gx + (c - 1) * sc, gy + r * sc, (e - c + 1) * sc, sc)
        c = e + 1
      else c = c + 1 end
    end
    r = r + 1
  end
end

local KEYROWS = { "QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM" }

local function draw_game(g)
  local L = layout(g)
  begin_screen()
  local e, k = cur_entry(g)
  local ox, oy, cs = L.ox, L.oy, L.cs
  local x1, y1 = ox + L.vc - 1, oy + L.vr - 1          -- last visible column / row
  local function sx(x) return L.gx + (x - ox) * cs end
  local function sy(y) return L.gy + (y - oy) * cs end
  local curkey = gkey(g, g.cx, g.cy)

  -- title
  local filled, total = counts(g)
  local solved = is_solved(g)
  local right = solved and "SOLVED" or string.format("%d%%", total > 0 and (filled * 100 // total) or 0)
  if P then
    gfx.text(10, 16, short(g.name, cpl() - #right - 1))
    gfx.text(LW - 10 - #right * 8, 16, right)
  end

  -- grid: few big operations instead of per-cell ones (hundreds of tiny draws made it laggy)
  for y = oy, y1 do                              -- black blocks, merged along each row
    local x = ox
    while x <= x1 do
      if not g.cell[gkey(g, x, y)] then
        local run = 1
        while x + run <= x1 and not g.cell[gkey(g, x + run, y)] do run = run + 1 end
        gfx.color(gfx.BLACK); gfx.fill_rect(sx(x), sy(y), run * cs, cs)
        x = x + run
      else x = x + 1 end
    end
  end
  if e then                                      -- current word: one light grey bar (clipped to the window)
    local a0, b0, a1, b1 = e.x, e.y, e.x, e.y
    if e.dir == "A" then a1 = e.x + e.len - 1 else b1 = e.y + e.len - 1 end
    a0, a1, b0, b1 = math.max(a0, ox), math.min(a1, x1), math.max(b0, oy), math.min(b1, y1)
    if a1 >= a0 and b1 >= b0 then
      gfx.color(gfx.LIGHT)
      gfx.fill_rect(sx(a0), sy(b0), (a1 - a0 + 1) * cs, (b1 - b0 + 1) * cs)
    end
  end
  gfx.color(gfx.BLACK)
  for i = 0, L.vc do gfx.line(L.gx + i * cs, L.gy, L.gx + i * cs, L.gy + L.gh) end
  for i = 0, L.vr do gfx.line(L.gx, L.gy + i * cs, L.gx + L.gw, L.gy + i * cs) end
  do                                             -- cursor: white cell in a heavy frame
    local cx, cy = sx(g.cx), sy(g.cy)
    gfx.color(gfx.WHITE); gfx.fill_rect(cx + 1, cy + 1, cs - 1, cs - 1)
    gfx.color(gfx.BLACK)
    gfx.rect(cx, cy, cs + 1, cs + 1)
    gfx.rect(cx + 1, cy + 1, cs - 1, cs - 1)
    gfx.rect(cx + 2, cy + 2, cs - 3, cs - 3)
  end
  gfx.font(gfx.FONT_SMALL)                       -- clue numbers (font set once)
  for key, num in pairs(g.num) do
    local x, y = (key - 1) % g.cols, (key - 1) // g.cols
    if x >= ox and x <= x1 and y >= oy and y <= y1 then
      gfx.text(sx(x) + 3, sy(y) + 10, num)
    end
  end
  gfx.font(gfx.FONT_BOLD)
  for y = oy, y1 do
    for x = ox, x1 do
      local key = gkey(g, x, y)
      local ch = g.fill[key]
      if g.cell[key] and ch ~= "." then draw_letter(sx(x), sy(y), cs, ch) end
      if g.wrong[key] then
        local cx, cy = sx(x), sy(y)
        gfx.line(cx + 1, cy + 1, cx + cs - 1, cy + cs - 1)
        gfx.line(cx + cs - 1, cy + 1, cx + 1, cy + cs - 1)
      end
    end
  end
  add_hit(L.gx, L.gy, L.gw, L.gh, "grid")

  -- clue (hidden keyboard: current clue plus the crossing one)
  gfx.font(gfx.FONT_BOLD)
  if e then
    local label = e.hn .. (e.dir == "A" and "a" or "d") .. ": " .. e.clue
    local cn = P and cpl() or (L.pw // 8)
    local top = P and (L.py + 12) or 14
    local other
    if L.hide then
      local c = g.cell[curkey]
      local r = c and c[(g.dir == "A") and "D" or "A"]
      if r then other = g.ents[r.ent] end
    end
    local cl = wrap(label, cn, other and math.max(1, (L.lines + 1) // 2) or L.lines)
    for i, line in ipairs(cl) do gfx.text(L.px, top + (i - 1) * 16, line) end
    if other then
      local base = top + #cl * 16
      local room = (L.by - (P and 6 or 28) - (base + 6)) // 16 + 1
      if room >= 1 then
        gfx.fill_rect(L.px, base - 5, L.pw, 1)
        local ol = wrap(other.hn .. (other.dir == "A" and "a" or "d") .. ": " .. other.clue, cn, room)
        for i, line in ipairs(ol) do gfx.text(L.px, base + 6 + (i - 1) * 16, line) end
      end
    end
    add_hit(L.px, P and L.py or 0, L.pw, P and L.chit or L.chit, "clue")
  end
  if not P then
    gfx.text(L.px, L.by - 8, right)
    draw_button(L.tx, L.ty, L.tw, L.th, L.hide and "KEYS" or "HIDE")
    add_hit(L.tx, L.ty, L.tw, L.th, "keys")
  end

  -- keyboard
  if not L.hide then
    for r, row in ipairs(KEYROWS) do
      local off = (r == 1) and 0 or (L.kw // 2)
      for i = 1, #row do
        local x = L.kx + off + (i - 1) * L.kw
        local y = L.ky + (r - 1) * L.kh
        local ch = row:sub(i, i)
        gfx.color(gfx.BLACK); gfx.rect(x, y, L.kw, L.kh)
        gfx.text(x + (L.kw - 8) // 2, y + L.kh // 2 + 4, ch)
        add_hit(x, y, L.kw, L.kh, "key", ch)
      end
    end
    do
      local x = L.kx + (L.kw // 2) + 7 * L.kw
      local y = L.ky + 2 * L.kh
      gfx.color(gfx.BLACK); gfx.rect(x, y, L.kw * 2, L.kh)
      gfx.text(x + (L.kw * 2 - 24) // 2, y + L.kh // 2 + 4, "DEL")
      add_hit(x, y, L.kw * 2, L.kh, "del")
    end
  end

  -- buttons
  local ids = P and { "prev", "next", "check", "keys", "menu" } or { "prev", "next", "check", "menu" }
  local nb = #ids
  local bx0 = P and 10 or L.px
  local bwid = P and (LW - 20) or L.pw
  local bw = (bwid - 6 * (nb - 1)) // nb
  for i = 1, nb do
    local x = bx0 + (bw + 6) * (i - 1)
    draw_button(x, L.by, bw, L.bh, L.labels[i])
    add_hit(x, L.by, bw, L.bh, ids[i])
  end
  gfx.present()
end

------------------------------------------------------------------ game logic
local function flip_dir(g)
  local c = g.cell[gkey(g, g.cx, g.cy)]
  local other = (g.dir == "A") and "D" or "A"
  if c and c[other] then g.dir = other end
end

-- arrow keys: moves to the next open cell in that direction
local function move_cursor(g, dx, dy)
  local x, y = g.cx, g.cy
  for _ = 1, math.max(g.cols, g.rows) do
    x, y = x + dx, y + dy
    if x < 0 or y < 0 or x >= g.cols or y >= g.rows then return end
    local c = g.cell[gkey(g, x, y)]
    if c then
      g.cx, g.cy = x, y
      local want = (dx ~= 0) and "A" or "D"
      if c[want] then g.dir = want
      elseif not c[g.dir] then g.dir = (g.dir == "A") and "D" or "A" end
      return
    end
  end
end

local function set_cursor(g, x, y) g.cx, g.cy = x, y end

local function advance(g)
  local e, k = cur_entry(g)
  if e and k + 1 < e.len then
    g.cx, g.cy = entry_cell(e, k + 1)
  end
end

local function put_letter(g, ch)
  local key = gkey(g, g.cx, g.cy)
  if not g.cell[key] then return end
  g.fill[key] = ch
  g.wrong = {}
  advance(g)
  g.dirty = true
end

local function delete_letter(g)
  g.wrong = {}
  local key = gkey(g, g.cx, g.cy)
  if g.fill[key] ~= "." then
    g.fill[key] = "."
  else
    local e, k = cur_entry(g)
    if e and k > 0 then
      g.cx, g.cy = entry_cell(e, k - 1)
      g.fill[gkey(g, g.cx, g.cy)] = "."
    end
  end
  g.dirty = true
end

local function goto_clue(g, step)
  local _, _, idx = cur_entry(g)
  idx = ((idx or 1) - 1 + step) % #g.ents + 1
  local e = g.ents[idx]
  g.cx, g.cy, g.dir = e.x, e.y, e.dir
end

-- keyboard codes. Letters, Backspace(8), Enter(10) verified; Tab(9), Space and arrows are
-- best guesses and ignored if they do not match.
local function toggle_keys(g)
  g.hide = not g.hide
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, PREFS, "hide=" .. (g.hide and "1" or "0") .. "\n")
end

local ARROWS = { [128] = {0, -1}, [129] = {0, 1}, [130] = {-1, 0}, [131] = {1, 0} }
local function handle_key(g, code)
  if (code >= 97 and code <= 122) or (code >= 65 and code <= 90) then
    local key = gkey(g, g.cx, g.cy)
    if g.cell[key] then
      g.fill[key] = string.char(code):upper(); g.wrong = {}
      local e, k = cur_entry(g)
      if e and k + 1 < e.len then g.cx, g.cy = entry_cell(e, k + 1) end
      g.dirty = true
    end
  elseif code == 8 or code == 127 then delete_letter(g)
  elseif code == 10 or code == 13 or code == 32 then flip_dir(g)
  elseif code == 9 then goto_clue(g, 1)
  elseif code == 47 or code == 63 or code == 27 then toggle_keys(g)       -- / ? Esc: hide or show the keyboard
  elseif ARROWS[code] then move_cursor(g, ARROWS[code][1], ARROWS[code][2])
  end
end

local function tap_grid(g, x, y)
  local L = layout(g)
  local rx = math.floor((x - L.gx) / L.cs)
  local ry = math.floor((y - L.gy) / L.cs)
  if rx < 0 or ry < 0 or rx >= L.vc or ry >= L.vr then return end
  local cx, cy = rx + L.ox, ry + L.oy
  if cx >= g.cols or cy >= g.rows then return end
  local key = gkey(g, cx, cy)
  local c = g.cell[key]
  if not c then return end
  if cx == g.cx and cy == g.cy then
    local other = (g.dir == "A") and "D" or "A"
    if c[other] then g.dir = other end
  else
    g.cx, g.cy = cx, cy
    if not c[g.dir] then g.dir = (g.dir == "A") and "D" or "A" end
  end
end

local function check_all(g)
  g.wrong = {}
  if not g.hassol then return 0 end
  local n = 0
  for _, e in ipairs(g.ents) do
    for k = 0, e.len - 1 do
      local x, y = entry_cell(e, k)
      local key = gkey(g, x, y)
      local ch = g.fill[key]
      if ch ~= "." and ch ~= e.sol:sub(k + 1, k + 1) and not g.wrong[key] then
        g.wrong[key] = true; n = n + 1
      end
    end
  end
  return n
end

local function reveal_word(g)
  local e = cur_entry(g)
  if not e or e.sol == "" then return end
  for k = 0, e.len - 1 do
    local x, y = entry_cell(e, k)
    g.fill[gkey(g, x, y)] = e.sol:sub(k + 1, k + 1)
  end
  g.wrong = {}
  save_game(g)
end

local function reveal_all(g)
  for _, e in ipairs(g.ents) do
    if e.sol ~= "" then
      for k = 0, e.len - 1 do
        local x, y = entry_cell(e, k)
        g.fill[gkey(g, x, y)] = e.sol:sub(k + 1, k + 1)
      end
    end
  end
  g.wrong = {}
  save_game(g)
end

local function clear_all(g)
  for key = 1, g.cols * g.rows do g.fill[key] = "." end
  g.wrong = {}
  save_game(g)
end

local function full_clue_screen(g)
  local e = cur_entry(g)
  if not e then return end
  begin_screen()
  gfx.text(10, 20, e.hn .. (e.dir == "A" and " across" or " down"))
  gfx.fill_rect(10, 28, LW - 20, 1)
  local y = 50
  for _, l in ipairs(wrap(e.clue, cpl(), 12)) do
    gfx.text(10, y, l); y = y + 16
  end
  gfx.text(10, LH - 12, "tap to go back")
  gfx.present()
  wait_tap()
end

local function menu_screen(g)
  local armed
  while true do
    begin_screen()
    gfx.text(10, 20, short(g.name, cpl()))
    gfx.fill_rect(10, 28, LW - 20, 1)
    local defs = {
      { "revword", "REVEAL WORD" }, { "revall", "REVEAL ALL" }, { "clear", "CLEAR ALL" },
      { "list", "BACK TO LIST" }, { "resume", "RESUME" },
    }
    local y = 36
    for _, d in ipairs(defs) do
      local label = d[2]
      if armed == d[1] then label = "TAP AGAIN: SURE?" end
      draw_button(10, y, LW - 20, 32, label, armed == d[1])
      add_hit(10, y, LW - 20, 32, d[1])
      y = y + 40
    end
    gfx.present()
    local x, yy = wait_tap()
    if not x then return "quit" end
    local b = hit_at(x, yy)
    if b then
      if b.id == "resume" then return "resume"
      elseif b.id == "list" then return "list"
      elseif b.id == "revword" then reveal_word(g); return "resume"
      elseif b.id == "revall" or b.id == "clear" then
        if armed == b.id then
          if b.id == "revall" then reveal_all(g) else clear_all(g) end
          return "resume"
        end
        armed = b.id
      end
    else
      armed = nil
    end
  end
end

local function play(entry)
  local g = load_game(entry)
  if not g then
    message_screen("Puzzle", { "Could not read the saved puzzle file. Go back and tap it again to re-download." })
    wait_tap()
    entry.done = false
    save_index()
    return "list"
  end
  G = g
  local note = nil
  while true do
    draw_game(g)
    if g.dirty then g.dirty = false; save_game(g) end      -- save after the screen is up, not before
    local kind, x, y = wait_input()
    if not kind then save_game(g); return "quit" end
    if kind == "redraw" then
      -- the screen rotated: loop round and draw_game() with the new layout
    else
      local b
      if kind == "key" then handle_key(g, x) else b = hit_at(x, y) end
      if b then
        if b.id == "key" then put_letter(g, b.arg)
        elseif b.id == "del" then delete_letter(g)
        elseif b.id == "grid" then tap_grid(g, x, y)
        elseif b.id == "prev" then goto_clue(g, -1)
        elseif b.id == "next" then goto_clue(g, 1)
        elseif b.id == "keys" then toggle_keys(g)
        elseif b.id == "clue" then full_clue_screen(g)
        elseif b.id == "check" then
          local n = check_all(g)
          if not g.hassol then
            message_screen("Check", { "This puzzle has no solution data, so it cannot be checked." }); wait_tap()
          elseif n == 0 then
            local filled, total = counts(g)
            if filled == total and is_solved(g) then note = "solved" end
          end
        elseif b.id == "menu" then
          local r = menu_screen(g)
          if r == "list" or r == "quit" then save_game(g); return r end
        end
      end
    end
  end
end

------------------------------------------------------------------ puzzle list screen
local function progress_text(e)
  if not e.done then return "tap to download" end
  local sav = safe_read(sav_path(e), 4096)
  if not sav then return "downloaded, not started" end
  local f, t, s = sav:match("^(%d+) (%d+) (%d)")
  if not f then return "downloaded" end
  if s == "1" then return "SOLVED" end
  return string.format("%d%% filled", tonumber(t) > 0 and (tonumber(f) * 100 // tonumber(t)) or 0)
end

local function per_page() return math.max(1, (LH - 36 - 56) // 36) end

local function draw_list(page)
  begin_screen()
  gfx.text(10, 20, "CROSSWORDS")
  gfx.fill_rect(10, 28, LW - 20, 1)
  local per = per_page()
  local pages = math.max(1, (#index + per - 1) // per)
  if page > pages then page = pages end
  if #index == 0 then
    gfx.text(10, 60, "No puzzles yet.")
    gfx.text(10, 78, "Tap SYNC for the list.")
  end
  for k = (page - 1) * per + 1, math.min(#index, page * per) do
    local e = index[k]
    local y = 34 + (k - (page - 1) * per - 1) * 36
    if e.done then gfx.fill_rect(10, y + 8, 8, 8) else gfx.rect(10, y + 8, 8, 8) end
    gfx.text(26, y + 16, short(e.title, cpl() - 2))
    gfx.text(26, y + 31, short(progress_text(e), cpl() - 2))
    gfx.fill_rect(10, y + 35, LW - 20, 1)
    add_hit(0, y, LW, 36, "puzzle", k)
  end
  gfx.text(10, LH - 46, short(status_line, cpl()))
  local defs = { { "sync", "SYNC" } }
  if pages > 1 then defs[#defs + 1] = { "more", "MORE " .. page .. "/" .. pages } end
  defs[#defs + 1] = { "quit", "QUIT" }
  button_row(defs, LH - 40)
  gfx.present()
  return pages, page
end

local function do_sync()
  message_screen("SYNC", { "Connecting to Wi-Fi..." })
  local ok = wifi_connect(function(m) message_screen("SYNC", { m }) end)
  if not ok then
    wifi_off()
    status_line = "sync failed: no wifi"
    return
  end
  message_screen("SYNC", { "Fetching puzzle list..." })
  local items, err = fetch_list()
  wifi_off()
  if items then
    merge_feed(items)
    status_line = string.format("%d puzzles listed", #items)
  else
    status_line = "list failed"
    message_screen("SYNC failed", { tostring(err), "tap to continue" })
    input.clear()
    wait_tap()
  end
  input.clear()
end

local function do_download(e)
  message_screen("Downloading", { e.title, "This reads about 450KB over Wi-Fi, a few seconds." })
  local ok = wifi_connect(function(m) message_screen("Downloading", { m }) end)
  if not ok then
    wifi_off()
    message_screen("Download failed", { "No Wi-Fi.", "tap to continue" })
    input.clear(); wait_tap()
    return false
  end
  local done, err = download(e)
  wifi_off()
  if done then
    e.done = true
    save_index()
    input.clear()
    return true
  end
  if want_quit then return false end
  message_screen("Download failed", { tostring(err), "tap to continue" })
  input.clear(); wait_tap()
  return false
end

local function list_screen()
  local page = 1
  while not want_quit do
    local pages
    pages, page = draw_list(page)
    local kind, x, y = wait_input()
    if not kind then return "quit" end
    local b
    if kind == "tap" then b = hit_at(x, y)
    elseif kind == "key" then                       -- 1-9 open, s sync, n more, q / Backspace quit
      local c, per = x, per_page()
      if c >= 49 and c <= 57 then
        local k = (page - 1) * per + (c - 48)
        if index[k] and (c - 48) <= per then b = { id = "puzzle", arg = k } end
      elseif c == 115 or c == 83 then b = { id = "sync" }
      elseif c == 110 or c == 78 then b = { id = "more" }
      elseif c == 113 or c == 81 or c == 8 or c == 127 then b = { id = "quit" } end
    end                                              -- "redraw" (rotation) just loops
    if b then
      if b.id == "quit" then return "quit"
      elseif b.id == "sync" then do_sync(); page = 1
      elseif b.id == "more" then page = page % pages + 1
      elseif b.id == "puzzle" then
        local e = index[b.arg]
        local have = e.done or do_download(e)
        if have and not want_quit then
          local r = play(e)
          if r == "quit" then return "quit" end
        end
      end
    end
  end
  return "quit"
end

------------------------------------------------------------------ idle / input
local function clock_ms()
  local f = solaros.time and solaros.time.uptime_ms
  if type(f) == "function" then
    local ok, v = pcall(f)
    if ok and type(v) == "number" then return v end
  end
end

-- tap wait for the small screens. Returns x, y in virtual units, or nil on idle/exit/quit swipe.
-- If the screen rotates it re-measures and returns an off-screen tap (-1, -1), so menus just redraw.
function wait_tap()
  local t0, ticks = clock_ms(), 0
  while not solaros.should_exit() and not want_quit do
    local ev = input.read(200)
    if size_changed() then return -1, -1 end
    if is_quit(ev) then return nil end
    if ev then t0, ticks = clock_ms(), 0 else ticks = ticks + 1 end
    local t1 = clock_ms()
    if (t0 and t1 and t1 - t0 > IDLE_S * 1000) or (not t1 and ticks > IDLE_S * 5) then return nil end
    if ev and ev.type == "pointer" and ev.mode == input.MODE_ABSOLUTE then
      if ev.x > W or ev.y > H then TS = 2 end
      if PRESS[string.lower(tostring(ev.action_name or ""))] then
        return ev.x / (K * TS), ev.y / (K * TS)
      end
    end
  end
end

-- tap or keyboard key. Returns "tap", x, y  or  "key", code  or  "redraw" (screen rotated)  or nil on idle/exit/quit swipe.
-- gfx.getch returns a plain number (ASCII; verified with keyprobe on the device).
local has_getch = type(rawgfx.getch) == "function"
function wait_input()
  local t0, ticks = clock_ms(), 0
  while not solaros.should_exit() and not want_quit do
    local code
    if has_getch then
      local ok, v = pcall(rawgfx.getch, 250)
      if ok and type(v) == "number" and v > 0 then code = v end
      if ok == false then has_getch = false end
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
      if PRESS[string.lower(tostring(ev.action_name or ""))] then
        return "tap", ev.x / (K * TS), ev.y / (K * TS)
      end
    end
  end
end

------------------------------------------------------------------ main
local function main()
  setup_canvas()
  load_index()
  input.clear()
  list_screen()
end

rawgfx.begin()
local okm, err = pcall(main)
rawgfx["end"]()
wifi_off()
if not okm then error(err) end
