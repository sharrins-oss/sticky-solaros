-- Text browser for SolarOS (touch + keyboard, portrait or landscape).
-- Not for surfing: opens a web page as plain text with numbered links, follows links, goes back.
-- Start from bookmarks, recent pages, a typed address, or links picked out of a document.
-- Wi-Fi is on only while a page downloads. Pages are cached, so Back and re-reading are offline.
-- Run:  lua /browse.lua      (or write a URL to /browse_url.txt first to open it directly)
local solaros = require("solaros")
local rawgfx, input, storage = solaros.gfx, solaros.input, solaros.storage

------------------------------------------------------------------ settings
local DIR = "/browse"
local BM_FILE = DIR .. "/bookmarks.txt"
local HIST_FILE = DIR .. "/history.txt"
local HANDOFF = "/browse_url.txt"
local SET_FILE = DIR .. "/settings.txt"     -- hold=1 keeps Wi-Fi up after a fetch
local NOTES_DIR = "/notes"                  -- "Save as note" writes .txt files here
local HOLD_MS = 90000                       -- how long Wi-Fi stays up after a fetch when hold is on
local GAP = 8                               -- extra pixels between paragraphs (half a line)
local MAX_TEXT = 32000      -- chars of page text kept
local MAX_LINKS = 150
local MAX_HIST = 12
local IDLE_S = 300
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }
local DEFAULT_BM = "# One per line:  Name | URL\n" ..
  "BBC News | https://www.bbc.com/news\n" ..
  "Guardian UK | https://www.theguardian.com/uk\n" ..
  "Wikipedia | https://en.wikipedia.org/wiki/Main_Page\n" ..
  "Example | https://example.com\n"

------------------------------------------------------------------ scaling (same scheme as weather/sudoku)
local K, P, W, H, TS = 1, false, 400, 240, 1
local LW, LH = 400, 240      -- logical canvas size (what we lay out for)
local gfx = setmetatable({
  fill_rect = function(x, y, w, h) rawgfx.fill_rect(x * K // 1, y * K // 1, math.max(1, w * K // 1), math.max(1, h * K // 1)) end,
  rect = function(x, y, w, h) rawgfx.rect(x * K // 1, y * K // 1, math.max(1, w * K // 1), math.max(1, h * K // 1)) end,
  text = function(x, y, t) rawgfx.text(x * K // 1, y * K // 1, t) end,
}, { __index = rawgfx })

------------------------------------------------------------------ small helpers
-- [quit/rotate patch] swipe in from the left edge quits; the screen redraws when the device rotates
local want_quit = false
local EDGE = 12
local function setup_canvas()
  setup_canvas()
end
-- [relaunch patch] on rotation, restart this app so it gets a clean heap and the new layout
local cur_url
local function relaunch_self()
  if cur_url then pcall(storage.write_file, "/browse_url.txt", cur_url .. "\n") end
  local apps = solaros.apps
  if apps and apps.launch then pcall(apps.launch, "lua", { "/browse.lua" }) end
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

local MONN = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
local function now_str()
  local ok, t = pcall(solaros.time.datetime)
  if ok and type(t) == "table" and tonumber(t.hour) and tonumber(t.minute) and tonumber(t.month) and tonumber(t.day) then
    if t.clock_integrity == false then return "" end
    if tonumber(t.year) and t.year < 2024 then return "" end
    return string.format("%d %s %02d:%02d", t.day, MONN[t.month] or "", t.hour, t.minute)
  end
  return ""
end

------------------------------------------------------------------ text cleaning (everything ends up plain ASCII)
local HAS_UTF8 = type(utf8) == "table"
local NAMED = {
  amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ", ndash = "-", mdash = "-",
  lsquo = "'", rsquo = "'", ldquo = '"', rdquo = '"', hellip = "...", pound = "GBP ", euro = "EUR ",
  bull = "*", copy = "(c)", reg = "(R)", trade = "TM", deg = "deg", middot = "*", laquo = "<<", raquo = ">>",
}
local CP = {
  [0x2018] = "'", [0x2019] = "'", [0x201A] = ",", [0x201C] = '"', [0x201D] = '"', [0x2013] = "-",
  [0x2014] = "-", [0x2015] = "-", [0x2212] = "-", [0x2026] = "...", [0x2022] = "*", [0xA0] = " ",
  [0xA3] = "GBP ", [0x20AC] = "EUR ", [0xB0] = "deg", [0x2192] = "->", [0x2190] = "<-", [0xA9] = "(c)",
  [0xAE] = "(R)", [0x2122] = "TM", [0xB7] = "*", [0xAB] = "<<", [0xBB] = ">>", [0x2032] = "'",
  [0x2033] = '"', [0x200B] = "", [0xFEFF] = "", [0xB4] = "'", [0x2009] = " ", [0x202F] = " ",
}
-- U+00C0..U+00FF folded to plain letters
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
  s = s:gsub("&(%a+);", function(n) return NAMED[n] end)   -- nil keeps the original text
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

local BLOCK = { br = 1, p = 1, div = 1, li = 1, ul = 1, ol = 1, h1 = 1, h2 = 1, h3 = 1, h4 = 1, h5 = 1,
  h6 = 1, tr = 1, td = 1, table = 1, blockquote = 1, figure = 1, figcaption = 1 }

local function clean(s)
  if not s or s == "" then return "" end
  s = s:gsub("<!%[CDATA%[(.-)%]%]>", "%1")
  s = decode(s)                                   -- turns escaped HTML into real tags
  s = s:gsub("<[sS][cC][rR][iI][pP][tT].-</[sS][cC][rR][iI][pP][tT]>", "")
  s = s:gsub("<[sS][tT][yY][lL][eE].-</[sS][tT][yY][lL][eE]>", "")
  s = s:gsub("<%s*/?%s*(%a[%w]*)[^>]*>", function(tag)
    return BLOCK[tag:lower()] and " " or ""
  end)
  s = decode(s)
  s = ascii(s)
  s = s:gsub("%c", " "):gsub("%s+", " ")
  return (s:match("^%s*(.-)%s*$"))
end

local function hash(s)
  local h = 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) & 0xFFFFFFFF end
  return string.format("%08x", h)
end

local function wrap(text, n, maxlines)
  local lines, cur = {}, ""
  for w in text:gmatch("%S+") do
    local word = w
    while #word > n do                            -- hard-break very long words (URLs)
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
    sleep(500)
    waited = waited + 500
  end
  return wifi_up()
end

-- connect_saved is called ONCE per attempt (repeat calls can restart association).
local function wifi_connect(say)
  if wifi_up() then return true end
  local t = wifi_text()
  we_started = true
  if t == "off" then
    pcall(solaros.wifi.start)
    sleep(800)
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


local function tidy(e)
  e = tostring(e):gsub("^.-:%d+:%s*", "")
  e = e:gsub("bad argument #(%d+) to '[^']*' %(([^)]*)%)", "arg%1 %2")
  return e
end


------------------------------------------------------------------ drawing helpers
local hits = {}
local function add_hit(x, y, w, h, id, arg) hits[#hits + 1] = { x = x, y = y, w = w, h = h, id = id, arg = arg } end
local function hit_at(x, y)
  for _, b in ipairs(hits) do
    if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then return b end
  end
end

local function cpl() return math.max(12, (LW - 20) // 8) end

local function draw_button(x, y, w, h, label)
  gfx.color(gfx.WHITE); gfx.fill_rect(x, y, w, h)
  gfx.color(gfx.BLACK); gfx.rect(x, y, w, h)
  gfx.font(gfx.FONT_BOLD)
  gfx.text(x + math.max(2, (w - #label * 8) // 2), y + h // 2 + 4, label)
end

-- bottom button row: list of {id,label}; registers hit regions
local function button_row(defs)
  local n = #defs
  local bw = (LW - 20 - 6 * (n - 1)) // n
  local y = LH - 40
  for i, d in ipairs(defs) do
    local x = 10 + (bw + 6) * (i - 1)
    draw_button(x, y, bw, 32, d[2])
    add_hit(x, y, bw, 32, d[1])
  end
end

local function begin_screen()
  hits = {}
  gfx.clear(gfx.WHITE)
  gfx.color(gfx.BLACK)
  gfx.font(gfx.FONT_BOLD)
end

local function marker(x, y, filled)
  if filled then gfx.fill_rect(x, y, 8, 8) else gfx.rect(x, y, 8, 8) end
end


local wait_tap
------------------------------------------------------------------ idle / input
local function clock_ms()
  local f = solaros.time and solaros.time.uptime_ms
  if type(f) == "function" then
    local ok, v = pcall(f)
    if ok and type(v) == "number" then return v end
  end
end

local has_getch = type(rawgfx.getch) == "function"

-- Optional Wi-Fi hold: after a fetch, leave Wi-Fi up for HOLD_MS so following links is quick.
-- Costs battery, so it is off unless switched on in the page menu (saved in /browse/settings.txt).
-- Needs the uptime clock; without it Wi-Fi is switched off straight after each fetch.
local hold_on, hold_until = false, nil

local function load_settings()
  local raw = safe_read(SET_FILE, 256)
  hold_on = raw ~= nil and raw:find("hold=1", 1, true) ~= nil
end
local function save_settings()
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, SET_FILE, "hold=" .. (hold_on and "1" or "0") .. "\n")
end
local function release_wifi()
  local t = clock_ms()
  if hold_on and t and wifi_up() then hold_until = t + HOLD_MS else hold_until = nil; wifi_off() end
end
local function wifi_tick()
  if hold_until then
    local t = clock_ms()
    if not t or t >= hold_until then hold_until = nil; wifi_off() end
  end
end

-- tap or keyboard key. Returns "tap", x, y  or  "key", code  or nil after idle timeout.
-- gfx.getch returns a plain number (ASCII), verified with keyprobe on the device.
local function wait_input()
  local t0, ticks = clock_ms(), 0
  while not solaros.should_exit() and not want_quit do
    wifi_tick()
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

-- "tap to continue" screens: any key or tap. Returns x, y or nil on idle.
function wait_tap()
  local kind, x, y = wait_input()
  if not kind then return nil end
  if kind == "key" or kind == "redraw" then return -1, -1 end
  return x, y
end

-- Waits for a tap on a button or a key that map(code) turns into a button-like table
-- {id=..., arg=...}. Returns that table, or nil + true on idle/exit.
local function wait_ui(map)
  while true do
    local kind, x, y = wait_input()
    if not kind then return nil, true end
    if kind == "redraw" then return { id = "redraw" } end
    if kind == "tap" then
      local b = hit_at(x, y)
      if b then return b end
    else
      local b = map(x)
      if b then return b end
    end
  end
end

-- keys shared by every screen. Letters verified; Space/Tab/arrows are best guesses.
local function std_key(code)
  if code == 110 or code == 78 or code == 32 or code == 10 or code == 13 or code == 131 or code == 129 then return { id = "next" } end
  if code == 112 or code == 80 or code == 130 or code == 128 then return { id = "prev" } end
  if code == 8 or code == 127 or code == 98 or code == 66 or code == 108 or code == 76 then return { id = "back" } end
end


local function note_screen(title, lines)
  begin_screen()
  gfx.text(10, 20, title)
  gfx.fill_rect(10, 28, LW - 20, 1)
  local y = 50
  for _, l in ipairs(lines) do
    for _, w in ipairs(wrap(l, cpl())) do
      if y < LH - 14 then gfx.text(10, y, w) end
      y = y + 16
    end
    y = y + 6
  end
  gfx.present()
end


------------------------------------------------------------------ url helpers
local function norm_url(u)
  u = (u or ""):match("^%s*(.-)%s*$")
  if u == "" or u == "https://" or u == "http://" then return nil end
  if not u:find("^https?://") then u = "https://" .. u end
  return (u:gsub(" ", "%%20"))
end

local function resolve(base, href)
  href = (href or ""):match("^%s*(.-)%s*$")
  if href == "" or href:find("^#") then return nil end
  local low = href:sub(1, 11):lower()
  if low:find("^javascript:") or low:find("^mailto:") or low:find("^tel:") or low:find("^data:") then return nil end
  href = href:gsub("#.*$", ""):gsub(" ", "%%20")
  if href == "" then return nil end
  if href:find("^https?://") then return href end
  local scheme, host, path = base:match("^(https?)://([^/?#]+)(.*)$")
  if not scheme then return nil end
  if href:sub(1, 2) == "//" then return scheme .. ":" .. href end
  if href:sub(1, 1) == "/" then return scheme .. "://" .. host .. href end
  local bpath = path:gsub("[?#].*$", "")
  if href:sub(1, 1) == "?" then return scheme .. "://" .. host .. bpath .. href end
  local dir = bpath:match("^(.*/)") or "/"
  local full = dir .. href
  local q = full:match("[?].*$") or ""
  local p = full:gsub("[?].*$", "")
  local out = {}
  for seg in p:gmatch("[^/]+") do
    if seg == ".." then out[#out] = nil
    elseif seg ~= "." then out[#out + 1] = seg end
  end
  return scheme .. "://" .. host .. "/" .. table.concat(out, "/") .. (p:sub(-1) == "/" and #out > 0 and "/" or "") .. q
end

local function host_of(u) return (u:match("^https?://([^/?#]+)") or u):gsub("^www%.", "") end
local function pretty(u) return (u:gsub("^https?://", ""):gsub("^www%.", "")) end

------------------------------------------------------------------ page cache + history
local function page_path(url) return DIR .. "/p" .. hash(url) .. ".txt" end

local function save_page(url, pg)
  local out = { "#\t" .. url .. "\t" .. (pg.title or "") .. "\t" .. (pg.trunc and "1" or "0") }
  for _, l in ipairs(pg.links) do out[#out + 1] = "L\t" .. l.url .. "\t" .. l.label end
  out[#out + 1] = "T"
  for _, p in ipairs(pg.paras) do out[#out + 1] = p end
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, page_path(url), table.concat(out, "\n") .. "\n")
end

local function load_page(url)
  local raw = safe_read(page_path(url), 65536)
  if not raw then return nil end
  local u, title, tr = raw:match("^#\t([^\t]*)\t([^\t]*)\t(%d)\n")
  if u ~= url then return nil end
  local pg = { url = url, title = title, trunc = tr == "1", links = {}, paras = {} }
  local intext = false
  for line in raw:gmatch("(.-)\n") do
    if intext then pg.paras[#pg.paras + 1] = line
    elseif line == "T" then intext = true
    else
      local lu, ll = line:match("^L\t([^\t]*)\t(.*)$")
      if lu then pg.links[#pg.links + 1] = { url = lu, label = ll } end
    end
  end
  if #pg.paras == 0 then return nil end
  return pg
end

local history = {}      -- { url=, title= }
local function load_history()
  history = {}
  local raw = safe_read(HIST_FILE, 8192)
  if not raw then return end
  for line in raw:gmatch("(.-)\n") do
    local u, t = line:match("^([^\t]+)\t?(.*)$")
    if u and u:find("^https?://") then history[#history + 1] = { url = u, title = t or "" } end
  end
end
local function add_history(url, title)
  local nh = { { url = url, title = title or "" } }
  for _, h in ipairs(history) do
    if h.url ~= url and #nh < MAX_HIST then nh[#nh + 1] = h end
  end
  history = nh
  local out = {}
  for _, h in ipairs(history) do out[#out + 1] = h.url .. "\t" .. h.title end
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, HIST_FILE, table.concat(out, "\n") .. "\n")
end

local function load_bookmarks()
  local raw = safe_read(BM_FILE, 8192)
  if not raw then
    raw = DEFAULT_BM
    pcall(storage.makedirs, DIR)
    pcall(storage.write_file, BM_FILE, raw)
  end
  local out = {}
  for rawline in (raw .. "\n"):gmatch("(.-)\r?\n") do
    local line = rawline:match("^%s*(.-)%s*$")
    if line ~= "" and line:sub(1, 1) ~= "#" then
      local name, url = line:match("^(.-)%s*|%s*(https?://%S+)$")
      if not url then url = line:match("^(https?://%S+)$"); name = url and pretty(url) end
      if url then out[#out + 1] = { name = name, url = url } end
    end
  end
  return out
end

------------------------------------------------------------------ fetch + render (streaming HTML to text)
local SKIP = { script = 1, style = 1, svg = 1, noscript = 1, template = 1, nav = 1, footer = 1, aside = 1,
  button = 1, select = 1, iframe = 1, canvas = 1, head = 1 }
local BREAK = { p = 1, div = 1, br = 1, li = 1, ul = 1, ol = 1, h1 = 1, h2 = 1, h3 = 1, h4 = 1, h5 = 1, h6 = 1,
  tr = 1, table = 1, blockquote = 1, section = 1, article = 1, header = 1, figure = 1, figcaption = 1,
  pre = 1, dt = 1, dd = 1, hr = 1 }

local function kv(ev)
  local out = {}
  for k, v in pairs(ev) do if k ~= "data" then out[#out + 1] = tostring(k) .. "=" .. tostring(v) end end
  table.sort(out)
  return short(table.concat(out, " "), 90)
end

local function find_ci(buf, needle, from)       -- case-insensitive plain find
  local a = buf:find(needle, from, true)
  local b = buf:find(needle:upper(), from, true)
  if a and b then return math.min(a, b) end
  return a or b
end

-- returns page table, or nil + error. May return redirect: nil, nil, location
local function render_stream(h, url)
  local pg = { url = url, title = "", paras = {}, links = {}, trunc = false }
  local buf, seen, idle = "", 0, 0
  local cur, prefix, total = "", nil, 0
  local skip, incomment, intitle = nil, false, false
  local started, ended = false, false
  local inlink, label = nil, ""
  local err

  local function newpara()
    local t = cur:match("^%s*(.-)%s*$")
    if t ~= "" and t ~= pg.paras[#pg.paras] then
      pg.paras[#pg.paras + 1] = t
      total = total + #t
    end
    cur = ""
  end

  local function text(raw)
    if raw == "" then return end
    local t = ascii(decode(raw)):gsub("%c", " "):gsub("%s+", " ")
    if t == "" then return end
    if intitle then pg.title = pg.title .. t; return end
    local plain = t
    if cur == "" then
      t = t:gsub("^ ", "")
      if t == "" then return end
      plain = t
      if prefix then t = prefix .. t; prefix = nil end
    end
    cur = cur .. t
    if inlink and #label < 80 then label = label .. plain end
  end

  local function restart()                       -- <main> seen: drop the navigation junk before it
    pg.paras, pg.links, cur, total, prefix, inlink, label = {}, {}, "", 0, nil, nil, ""
  end

  local function tag(tg)
    if tg:sub(1, 4) == "<!--" then return end
    local closing, name = tg:match("^<(/?)%s*([%a][%w:%-]*)")
    if not name then return end
    name = name:lower()
    if inlink and BREAK[name] and not label:find("%s$") then label = label .. " " end
    local selfclose = tg:sub(-2) == "/>"
    if closing == "/" then
      if name == "a" then
        if inlink then
          if label:find("%S") then
            if cur == "" and #pg.paras > 0 then          -- paragraph already closed: tack it on
              pg.paras[#pg.paras] = pg.paras[#pg.paras] .. " [" .. inlink .. "]"
            else
              cur = cur .. " [" .. inlink .. "]"
            end
            pg.links[inlink].label = label:match("^%s*(.-)%s*$")
          else
            pg.links[inlink] = nil
          end
        end
        inlink, label = nil, ""
      elseif name == "title" then intitle = false
      elseif name == "main" and started then ended = true
      elseif BREAK[name] then newpara() end
      return
    end
    if name == "title" and not selfclose then intitle = true; return end
    if SKIP[name] and not selfclose then
      if name ~= "head" then skip = name end
      return
    end
    if name == "main" or tg:find('id="maincontent"', 1, true) or tg:find('id="main%-content"') or tg:find('role="main"', 1, true) then
      if not started then started = true; restart() end
    end
    if name == "a" then
      local href = tg:match('[Hh][Rr][Ee][Ff]%s*=%s*"([^"]*)"') or tg:match("[Hh][Rr][Ee][Ff]%s*=%s*'([^']*)'")
      local ru = href and resolve(url, decode(href))
      if ru and #pg.links < MAX_LINKS then
        pg.links[#pg.links + 1] = { url = ru, label = "" }
        inlink, label = #pg.links, ""
      end
      return
    end
    if BREAK[name] then
      newpara()
      if name == "li" then prefix = "* "
      elseif name == "blockquote" then prefix = "> "
      elseif name == "h1" then prefix = "# "
      elseif name == "hr" then cur = "----"; newpara() end
    end
  end

  local function process()
    local pos = 1
    while true do
      if skip then
        local e = find_ci(buf, "</" .. skip, pos)
        if not e then buf = buf:sub(-16); return end
        local gt = buf:find(">", e, true)
        if not gt then buf = buf:sub(e); return end
        pos = gt + 1; skip = nil
      elseif incomment then
        local e = buf:find("-->", pos, true)
        if not e then buf = buf:sub(-3); return end
        pos = e + 3; incomment = false
      else
        local lt = buf:find("<", pos, true)
        if not lt then
          local keep = buf:find("&[%w#]*$", pos)
          if keep and #buf - keep < 10 then text(buf:sub(pos, keep - 1)); buf = buf:sub(keep)
          else text(buf:sub(pos)); buf = "" end
          return
        end
        text(buf:sub(pos, lt - 1))
        if buf:sub(lt, lt + 3) == "<!--" then incomment = true; pos = lt + 4
        else
          local gt = buf:find(">", lt, true)
          if not gt then
            if #buf - lt > 6000 then buf = buf:sub(lt + 1) else buf = buf:sub(lt) end
            return
          end
          tag(buf:sub(lt, gt))
          pos = gt + 1
        end
      end
      if total >= MAX_TEXT then pg.trunc = true; return true end
      if ended then return true end
    end
  end

  local redirect
  while not solaros.should_exit() do
    local ok, ev = pcall(solaros.http.stream_read, h, 2000)
    if not ok then err = "read: " .. tidy(ev); break end
    if ev == nil then
      idle = idle + 1
      if idle > 15 then err = "stalled after " .. seen .. " bytes"; break end
    else
      idle = 0
      local kind = ev.type or ev.event or ev.kind or (type(ev.data) == "string" and "data") or "?"
      if kind == "response" then
        local st = tonumber(ev.status_code or ev.status)
        if st and st >= 300 and st < 400 then
          local loc = ev.location or ev.Location or (type(ev.headers) == "table" and (ev.headers.location or ev.headers.Location))
          if type(loc) == "string" then redirect = loc; break end
          err = "HTTP " .. st .. " (no location: " .. kv(ev) .. ")"; break
        elseif st and st ~= 200 then err = "HTTP " .. st; break end
      elseif kind == "data" then
        if type(ev.data) == "string" then
          seen = seen + #ev.data
          buf = buf .. ev.data
          if process() then break end
          if seen > 1500000 then pg.trunc = true; break end
        end
      elseif kind == "complete" then break
      elseif kind == "error" then err = "stream error " .. kv(ev); break end
    end
  end
  if redirect then return nil, nil, redirect end
  newpara()
  if #pg.paras == 0 then return nil, err or ("no text in " .. seen .. " bytes (page may need JavaScript)") end
  pg.title = pg.title:match("^%s*(.-)%s*$")
  if pg.title == "" then pg.title = pretty(url) end
  return pg
end

local function fetch_page(url)
  local target, hops = url, 0
  while true do
    local ok, h = pcall(solaros.http.stream_open, "GET", target, nil, nil, 15000)
    if not ok then return nil, "open: " .. tidy(h) end
    local pg, err, redirect = render_stream(h, target)
    pcall(solaros.http.stream_close, h)
    if redirect and hops < 4 then
      target = resolve(target, redirect) or redirect; hops = hops + 1
    else
      if pg then pg.url = url end
      return pg, err
    end
  end
end

-- connects Wi-Fi only for this fetch
local function get_page(url)
  hold_until = nil
  note_screen("Loading", { pretty(url), "Connecting to Wi-Fi..." })
  local ok = wifi_connect(function(m) note_screen("Loading", { m }) end)
  if not ok then
    wifi_off()
    note_screen("Loading failed", { "No Wi-Fi.", "tap or press a key" })
    input.clear(); wait_tap(); return nil
  end
  note_screen("Loading", { pretty(url), "Downloading..." })
  local pg, err = fetch_page(url)
  if pg then release_wifi() else hold_until = nil; wifi_off() end
  if not pg then
    note_screen("Loading failed", { pretty(url), tostring(err), "tap or press a key" })
    input.clear(); wait_tap(); return nil
  end
  save_page(url, pg)
  input.clear()
  return pg
end

------------------------------------------------------------------ screens
local function nav_key(code)
  local k = std_key(code)
  return k
end

-- list of links; returns chosen url or nil. entries: {url=, label=}
local function links_screen(title, links)
  local n, per, pages
  local page, typed = 1, ""
  while true do
    n = cpl()
    per = math.max(1, (LH - 36 - 50) // 34)
    pages = math.max(1, (#links + per - 1) // per)
    if page > pages then page = pages end
    begin_screen()
    gfx.text(10, 20, short(title, n - 8))
    local pg = page .. "/" .. pages
    gfx.text(LW - 10 - #pg * 8, 20, pg)
    gfx.fill_rect(10, 28, LW - 20, 1)
    if #links == 0 then gfx.text(10, 60, "No links.") end
    for k = (page - 1) * per + 1, math.min(#links, page * per) do
      local l = links[k]
      local y = 34 + (k - (page - 1) * per - 1) * 34
      local lab = (l.label ~= "" and l.label or pretty(l.url))
      local ll = wrap(k .. " " .. lab, n, 2)
      gfx.text(10, y + 14, ll[1] or "")
      if ll[2] then gfx.text(10, y + 29, ll[2]) end
      gfx.fill_rect(10, y + 33, LW - 20, 1)
      add_hit(0, y, LW, 34, "item", k)
    end
    if typed ~= "" then gfx.text(10, LH - 46, "go to: " .. typed .. "  (Enter)") end
    button_row({ { "prev", "< PREV" }, { "next", "NEXT >" }, { "back", "BACK" } })
    gfx.present()
    local b, quit = wait_ui(function(c)
      if c >= 48 and c <= 57 then typed = typed .. string.char(c); return { id = "redraw" } end
      if c == 8 or c == 127 then
        if typed ~= "" then typed = typed:sub(1, -2); return { id = "redraw" } end
        return { id = "back" }
      end
      if (c == 10 or c == 13) and typed ~= "" then return { id = "item", arg = tonumber(typed) } end
      return std_key(c)
    end)
    if quit then return nil, true end
    if b.id == "back" then return nil
    elseif b.id == "next" then if page < pages then page = page + 1 end; typed = ""
    elseif b.id == "prev" then if page > 1 then page = page - 1 end; typed = ""
    elseif b.id == "item" then
      if b.arg and links[b.arg] then return links[b.arg].url end
      typed = ""
    end
  end
end

-- appends "Name | URL" to bookmarks.txt unless the URL is already there. Returns a message.
local function add_bookmark(url, title)
  local raw = safe_read(BM_FILE, 8192) or ""
  for _, b in ipairs(load_bookmarks()) do
    if b.url == url then return "Already in bookmarks." end
  end
  if raw ~= "" and raw:sub(-1) ~= "\n" then raw = raw .. "\n" end
  local name = short((title or ""):gsub("|", "-"), 40)
  if name == "" then name = pretty(url) end
  pcall(storage.makedirs, DIR)
  local ok = pcall(storage.write_file, BM_FILE, raw .. name .. " | " .. url .. "\n")
  return ok and "Bookmarked." or "Could not write bookmarks."
end

-- writes the page text to /notes/<slug>.txt so Reader or Writer can open it later
local function save_note(pg)
  local slug = (pg.title or ""):lower():gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
  slug = slug:sub(1, 28):gsub("%-+$", "")
  if slug == "" then slug = host_of(pg.url):gsub("[^%w]+", "-") end
  local path = NOTES_DIR .. "/" .. slug .. ".txt"
  local k = 2
  while safe_read(path, 1) do path = NOTES_DIR .. "/" .. slug .. "-" .. k .. ".txt"; k = k + 1 end
  local out = { pg.title or "", pg.url, "" }
  for _, para in ipairs(pg.paras) do out[#out + 1] = para; out[#out + 1] = "" end
  if #pg.links > 0 then
    out[#out + 1] = "Links"
    for i, l in ipairs(pg.links) do out[#out + 1] = "[" .. i .. "] " .. l.url end
  end
  pcall(storage.makedirs, NOTES_DIR)
  local ok = pcall(storage.write_file, path, table.concat(out, "\n") .. "\n")
  return ok and path or nil
end

-- one-line message that clears itself
local function flash(title, lines)
  note_screen(title, lines)
  sleep(1400)
end

-- page menu. Returns an action id or nil (back). Number keys pick a row.
local function menu_screen()
  while true do
    local rows = {
      { "mark", "Bookmark this page" },
      { "save", "Save as note" },
      { "hold", "Keep Wi-Fi 90s: " .. (hold_on and "ON" or "OFF") },
      { "reload", "Reload page" },
      { "url", "Type an address" },
      { "home", "Home" },
    }
    begin_screen()
    gfx.text(10, 20, "MENU")
    gfx.fill_rect(10, 28, LW - 20, 1)
    local y = 36
    for i, r in ipairs(rows) do
      gfx.rect(10, y, LW - 20, 26)
      gfx.text(18, y + 17, short(i .. " " .. r[2], cpl() - 2))
      add_hit(10, y, LW - 20, 26, r[1])
      y = y + 30
    end
    button_row({ { "back", "BACK" } })
    gfx.present()
    local b, quit = wait_ui(function(c)
      if c >= 49 and c <= 54 then return { id = rows[c - 48][1] } end
      if c == 8 or c == 127 or c == 98 or c == 66 then return { id = "back" } end
      return nil
    end)
    if quit then return "quit" end
    if b.id == "back" then return nil end
    if b.id == "redraw" then
      -- the screen rotated: loop round and redraw
    elseif b.id == "hold" then
      hold_on = not hold_on
      save_settings()
      if not hold_on then hold_until = nil; wifi_off() end
    else
      return b.id
    end
  end
end

-- returns action, arg: "open" url | "back" | "home" | "url" | "reload" | "quit"
local function page_view(pg)
  local n, items, top, avail, pgs, pages, bw, bh
  local page = 1
  local function build()
    n = cpl()
    -- items: one per wrapped line; `after` = extra pixels below it (paragraph gap)
    items = {}
    for _, para in ipairs(pg.paras) do
      local wl = wrap(para, n)
      for i, l in ipairs(wl) do items[#items + 1] = { t = l, after = (i == #wl) and GAP or 0 } end
    end
    top = 36
    avail = LH - 44 - top
    pgs = {}
    local cur, y = nil, 0
    for i, it in ipairs(items) do
      if not cur or y + 16 > avail then cur = { first = i, last = i }; pgs[#pgs + 1] = cur; y = 0 end
      cur.last = i
      y = y + 16 + it.after
    end
    if #pgs == 0 then pgs[1] = { first = 1, last = 0 } end
    pages = #pgs
    bw, bh = W, H
  end
  build()
  while true do
    if W ~= bw or H ~= bh then      -- the screen rotated: re-wrap, stay at the same place in the page
      local frac = (pgs[page].first - 1) / math.max(1, #items)
      build()
      local want = math.floor(frac * #items) + 1
      page = 1
      for i, g in ipairs(pgs) do if g.first <= want then page = i end end
    end
    begin_screen()
    local pg_s = string.format("%d/%d", page, pages)
    gfx.text(10, 16, short(pg.title, n - #pg_s - 1))
    gfx.text(LW - 10 - #pg_s * 8, 16, pg_s)
    gfx.fill_rect(10, 22, LW - 20, 1)
    local yy = top
    for i = pgs[page].first, pgs[page].last do
      gfx.text(10, yy, items[i].t)
      yy = yy + 16 + items[i].after
    end
    if page == pages and pg.trunc then gfx.text(10, LH - 48, "(page cut short)") end
    button_row({ { "prev", "<" }, { "next", ">" }, { "links", "LINK" }, { "back", "BACK" }, { "menu", "MENU" } })
    add_hit(0, 0, LW, LH - 42, "body")
    gfx.present()
    local b, quit = wait_ui(function(c)
      if c == 108 or c == 76 then return { id = "links" } end
      if c == 104 or c == 72 then return { id = "home" } end
      if c == 117 or c == 85 then return { id = "url" } end
      if c == 114 or c == 82 then return { id = "reload" } end
      if c == 113 or c == 81 then return { id = "quit" } end
      if c == 109 or c == 77 then return { id = "mark" } end
      if c == 115 or c == 83 then return { id = "save" } end
      if c == 119 or c == 87 then return { id = "hold" } end
      if c == 111 or c == 79 then return { id = "menu" } end
      return std_key(c)
    end)
    if quit then return "quit" end
    local id = b.id
    if id == "redraw" then id = nil end
    if id == "menu" then
      id = menu_screen()
      if id == "quit" then return "quit" end
    end
    if id == "next" or id == "body" then if page < pages then page = page + 1 end
    elseif id == "prev" then if page > 1 then page = page - 1 end
    elseif id == "links" then
      local u, q = links_screen(pg.title, pg.links)
      if q then return "quit" end
      if u then return "open", u end
    elseif id == "mark" then
      flash("Bookmark", { add_bookmark(pg.url, pg.title) })
    elseif id == "save" then
      local path = save_note(pg)
      if path then flash("Saved note", { path, "Open it in Reader or Writer." })
      else flash("Save failed", { "Could not write to " .. NOTES_DIR }) end
    elseif id == "hold" then
      hold_on = not hold_on
      save_settings()
      if not hold_on then hold_until = nil; wifi_off() end
      flash("Wi-Fi hold", { hold_on and "ON: Wi-Fi stays up 90s after a page loads." or "OFF: Wi-Fi drops after each page." })
    elseif id then return id end
  end
end

-- single line editor, keyboard only. Returns url or nil.
local function url_entry(initial)
  local buf = initial or "https://"
  while true do
    begin_screen()
    gfx.text(10, 20, "Open address")
    gfx.fill_rect(10, 28, LW - 20, 1)
    local n = cpl() - 1
    local show = buf
    local lines = wrap(show, n)
    if #show > n * 6 then lines = wrap(show:sub(-(n * 6)), n) end
    local y = 54
    for _, l in ipairs(lines) do gfx.text(10, y, l); y = y + 16 end
    gfx.text(10, y, "_")
    gfx.text(10, LH - 62, "Type with the keyboard.")
    gfx.text(10, LH - 46, "Enter = go   Esc = cancel")
    button_row({ { "cancel", "CANCEL" } })
    gfx.present()
    local b, quit = wait_ui(function(c)
      if c == 27 then return { id = "cancel" } end
      if c == 10 or c == 13 then return { id = "go" } end
      if c == 8 or c == 127 then buf = buf:sub(1, -2); return { id = "redraw" } end
      if c >= 32 and c <= 126 and #buf < 400 then buf = buf .. string.char(c); return { id = "redraw" } end
    end)
    if quit then return nil end
    if b.id == "cancel" then return nil end
    if b.id == "go" then return norm_url(buf) end
  end
end

local function find_urls(text)
  local out, seen = {}, {}
  for u0 in text:gmatch("https?://[%w%-%._~:/%?#%[%]@!%$&'%(%)%*%+,;=%%]+") do
    local u = u0:gsub("[%.,;:!%?'%)%]]+$", "")
    if #u > 10 and not seen[u] and #out < 150 then seen[u] = true; out[#out + 1] = { url = u, label = "" } end
  end
  return out
end

------------------------------------------------------------------ file picker (to pull links out of documents)
local TEXT_EXT = { txt = 1, md = 1, markdown = 1, html = 1, htm = 1, rst = 1, org = 1, csv = 1, log = 1, json = 1 }

local function collect(t, out, depth)
  if type(t) ~= "table" or depth > 4 then return end
  if type(t.name) == "string" then out[#out + 1] = t; return end
  for _, v in pairs(t) do collect(v, out, depth + 1) end
end

local function list_dir(path)
  local items, cursor, guard = {}, nil, 0
  repeat
    local ok, page = pcall(storage.scandir, path, cursor, 128)
    if not ok or type(page) ~= "table" then break end
    collect(page, items, 0)
    cursor = page.next_cursor
    guard = guard + 1
  until not cursor or guard > 8
  local dirs, files = {}, {}
  for _, e in ipairs(items) do
    if e.name:sub(1, 1) ~= "." then
      if e.is_dir == true or e.type == "directory" then dirs[#dirs + 1] = e.name
      else
        local ext = (e.name:match("%.([%w]+)$") or ""):lower()
        if TEXT_EXT[ext] then files[#files + 1] = e.name end
      end
    end
  end
  table.sort(dirs, function(a, b) return a:lower() < b:lower() end)
  table.sort(files, function(a, b) return a:lower() < b:lower() end)
  return dirs, files
end

local function join(dir, name) return (dir == "/" and "" or dir) .. "/" .. name end
local function parent(dir) return dir:match("^(.*)/[^/]+$") ~= "" and dir:match("^(.*)/[^/]+$") or "/" end

-- returns a file path, or nil
local function file_picker()
  local dir, page = "/", 1
  while true do
    local dirs, files = list_dir(dir)
    local rows = {}
    for _, d in ipairs(dirs) do rows[#rows + 1] = { name = d .. "/", dir = true, path = join(dir, d) } end
    for _, f in ipairs(files) do rows[#rows + 1] = { name = f, path = join(dir, f) } end
    local per = math.max(1, (LH - 36 - 50) // 24)
    local pages = math.max(1, (#rows + per - 1) // per)
    if page > pages then page = pages end
    begin_screen()
    gfx.text(10, 20, short(dir, cpl()))
    gfx.fill_rect(10, 28, LW - 20, 1)
    if #rows == 0 then gfx.text(10, 60, "Nothing here.") end
    for k = (page - 1) * per + 1, math.min(#rows, page * per) do
      local y = 34 + (k - (page - 1) * per - 1) * 24
      gfx.text(10, y + 16, short(k - (page - 1) * per .. " " .. rows[k].name, cpl()))
      add_hit(0, y, LW, 24, "row", k)
    end
    button_row({ { "up", "UP" }, { "next", "MORE " .. page .. "/" .. pages }, { "back", "BACK" } })
    gfx.present()
    local b, quit = wait_ui(function(c)
      if c >= 49 and c <= 57 then
        local k = (page - 1) * per + (c - 48)
        return rows[k] and { id = "row", arg = k } or nil
      end
      if c == 8 or c == 127 then return { id = "up" } end
      if c == 113 or c == 81 then return { id = "back" } end
      if c == 110 or c == 78 or c == 32 then return { id = "next" } end
      return nil
    end)
    if quit or b.id == "back" then return nil end
    if b.id == "up" then
      if dir == "/" then return nil end
      dir = parent(dir); page = 1
    elseif b.id == "next" then page = page % pages + 1
    elseif b.id == "row" then
      local r = rows[b.arg]
      if r.dir then dir = r.path; page = 1 else return r.path end
    end
  end
end

------------------------------------------------------------------ browsing session
-- returns "home" or "quit"
local function visit(first)
  local stack = { first }
  local force = false
  while #stack > 0 do
    local u = stack[#stack]
    cur_url = u
    local pg = (not force) and load_page(u) or nil
    force = false
    if not pg then pg = get_page(u) end
    if not pg then
      stack[#stack] = nil
    else
      add_history(u, pg.title)
      local act, arg = page_view(pg)
      if act == "quit" then return "quit"
      elseif act == "home" then return "home"
      elseif act == "back" then stack[#stack] = nil
      elseif act == "reload" then force = true
      elseif act == "open" then
        if #stack >= 30 then table.remove(stack, 1) end
        stack[#stack + 1] = arg
      elseif act == "url" then
        local nu = url_entry()
        if nu then
          if #stack >= 30 then table.remove(stack, 1) end
          stack[#stack + 1] = nu
        end
      end
    end
  end
  return "home"
end

local function home_screen(bms)
  local per
  local page = 1
  while true do
    per = math.max(1, (LH - 36 - 56) // 24)
    bms = load_bookmarks()
    cur_url = nil
    local rows, isbm = {}, {}
    for _, b in ipairs(bms) do rows[#rows + 1] = { name = b.name, url = b.url, bm = true }; isbm[b.url] = true end
    for _, h in ipairs(history) do
      if not isbm[h.url] then rows[#rows + 1] = { name = (h.title ~= "" and h.title or pretty(h.url)), url = h.url } end
    end
    local pages = math.max(1, (#rows + per - 1) // per)
    if page > pages then page = 1 end
    begin_screen()
    gfx.text(10, 20, "BROWSE")
    gfx.fill_rect(10, 28, LW - 20, 1)
    for k = (page - 1) * per + 1, math.min(#rows, page * per) do
      local r = rows[k]
      local y = 34 + (k - (page - 1) * per - 1) * 24
      if r.bm then gfx.fill_rect(10, y + 8, 8, 8) else gfx.rect(10, y + 8, 8, 8) end
      gfx.text(26, y + 16, short(k - (page - 1) * per .. " " .. r.name, cpl() - 2))
      add_hit(0, y, LW, 24, "row", k)
    end
    local defs = { { "url", "URL" }, { "file", "FILE" } }
    if pages > 1 then defs[#defs + 1] = { "more", page .. "/" .. pages } end
    defs[#defs + 1] = { "quit", "QUIT" }
    button_row(defs)
    gfx.present()
    local b, quit = wait_ui(function(c)
      if c >= 49 and c <= 57 then
        local k = (page - 1) * per + (c - 48)
        return rows[k] and { id = "row", arg = k } or nil
      end
      if c == 117 or c == 85 then return { id = "url" } end
      if c == 102 or c == 70 then return { id = "file" } end
      if c == 110 or c == 78 then return { id = "more" } end
      if c == 113 or c == 81 or c == 8 or c == 127 then return { id = "quit" } end
      return nil
    end)
    if quit or b.id == "quit" then return "quit" end
    if b.id == "more" then page = page % pages + 1
    elseif b.id == "row" then
      if visit(rows[b.arg].url) == "quit" then return "quit" end
    elseif b.id == "url" then
      local u = url_entry()
      if u and visit(u) == "quit" then return "quit" end
    elseif b.id == "file" then
      local path = file_picker()
      if path then
        local raw = safe_read(path, 65536)
        local links = raw and find_urls(raw) or {}
        if #links == 0 then
          note_screen("Links in file", { short(path, 60), "No web links found.", "tap or press a key" })
          input.clear(); wait_tap()
        else
          local u, q = links_screen(short(path:match("[^/]+$") or path, 24), links)
          if q then return "quit" end
          if u and visit(u) == "quit" then return "quit" end
        end
      end
    end
  end
end

------------------------------------------------------------------ main
local function main()
  W, H = rawgfx.size()
  P = H > W
  K = math.min(W, H) / 240
  LW, LH = math.floor(W / K), math.floor(H / K)
  load_history()
  load_settings()
  local bms = load_bookmarks()
  input.clear()
  -- handoff: another app or script can write a URL to /browse_url.txt, then run this
  local ho = safe_read(HANDOFF, 1024)
  if ho then
    local u = norm_url((ho:match("[^\r\n]+")))
    pcall(storage.write_file, HANDOFF, "")
    if u and visit(u) == "quit" then return end
  end
  home_screen(bms)
end

rawgfx.begin()
local okm, err = pcall(main)
rawgfx["end"]()
wifi_off()
if not okm then error(err) end
