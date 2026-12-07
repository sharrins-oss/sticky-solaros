-- RSS reader for SolarOS (touch, portrait or landscape).
-- Sync over Wi-Fi with one tap, then read offline. Wi-Fi is only on while syncing.
-- Feeds live in /feeds.txt, one per line:  Name | URL   (or just the URL). # = comment.
-- Run:  lua /rss.lua
local solaros = require("solaros")
local rawgfx, input, storage = solaros.gfx, solaros.input, solaros.storage

------------------------------------------------------------------ settings
local FEEDS_FILE = "/feeds.txt"
local DIR = "/rss"
local READ_FILE = "/rss/read.txt"
local MAX_FEEDS = 12
local MAX_ITEMS = 20        -- newest items kept per feed
local MAX_SUMMARY = 500     -- chars of summary kept per item
local MAX_FULL = 14000      -- chars of full article text kept per article
local MAX_READ = 800        -- read marks remembered
local MAX_BODY = 262144     -- http.get cap (bytes)
local IDLE_S = 300          -- quit after this long without a tap
local UA = "Mozilla/5.0 (compatible; SolarOS-RSS/1.0; +feed reader)"
local ACCEPT = "application/rss+xml, application/atom+xml, application/xml;q=0.9, text/xml;q=0.8, */*;q=0.5"
local HEADERS = { ["User-Agent"] = UA, ["Accept"] = ACCEPT }                 -- table form (per manual)
local HEADERS_STR = "User-Agent: " .. UA .. "\r\nAccept: " .. ACCEPT .. "\r\n"  -- string form
local DEFAULT_FEEDS = "# One feed per line:  Name | URL   (or just the URL). Lines starting with # are ignored.\n" ..
  "BBC News | https://feeds.bbci.co.uk/news/rss.xml\n" ..
  "Guardian US | https://www.theguardian.com/world/usa/rss\n" ..
  "Guardian Food | https://www.theguardian.com/food/rss\n"
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }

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
  local apps = solaros.apps
  if apps and apps.launch then pcall(apps.launch, "lua", { "/rss.lua" }) end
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

------------------------------------------------------------------ feed parsing (string patterns, no XML parser)
-- raw inner text of the first <name ...>...</name> in s (nil if absent or self-closing)
local function tagraw(s, name)
  local init, nl = 1, #name
  while true do
    local i = s:find("<" .. name, init, true)
    if not i then return nil end
    local c = s:sub(i + nl + 2 - 1, i + nl + 2 - 1)
    if c == ">" or c == " " or c == "/" or c == "\n" or c == "\t" or c == "\r" then
      local j = s:find(">", i, true)
      if not j then return nil end
      if s:sub(j - 1, j - 1) == "/" then return nil end
      local k = s:find("</" .. name .. ">", j + 1, true)
      if not k then return nil end
      local inner = s:sub(j + 1, k - 1)
      inner = inner:gsub("^%s*<!%[CDATA%[(.*)%]%]>%s*$", "%1")
      return inner
    end
    init = i + 1
  end
end

local function short_date(raw)
  local s = clean(raw or "")
  if s == "" then return "" end
  local d, mon, _, hh, mm = s:match("(%d+)%s+(%a+)%s+(%d+)%s+(%d+):(%d+)")
  if d then return string.format("%d %s %s:%s", tonumber(d), mon:sub(1, 3), hh, mm) end
  local y, mo, da, h2, m2 = s:match("(%d%d%d%d)%-(%d%d)%-(%d%d)[T ](%d+):(%d+)")
  if y then return string.format("%d %s %s:%s", tonumber(da), MONN[tonumber(mo)] or "", h2, m2) end
  local d3, mon3 = s:match("(%d+)%s+(%a+)%s+%d+")
  if d3 then return string.format("%d %s", tonumber(d3), mon3:sub(1, 3)) end
  return ""
end

local function parse_item(chunk)
  local title = clean(tagraw(chunk, "title") or "")
  if title == "" then return nil end
  local desc = tagraw(chunk, "description") or tagraw(chunk, "summary")
  if not desc or not desc:find("%S") then
    desc = tagraw(chunk, "content:encoded") or tagraw(chunk, "content") or ""
  end
  desc = desc:sub(1, 6000)
  desc = desc:gsub("<[^>]*$", "")                 -- drop a tag cut off by the size cap
  desc = clean(desc)
  desc = desc:gsub("%s*[Cc]ontinue reading%.*%s*$", "")
  if desc == title then desc = "" end
  if #desc > MAX_SUMMARY then
    desc = desc:sub(1, MAX_SUMMARY)
    desc = (desc:gsub("%s+%S*$", "")) .. "..."
  end
  local id = tagraw(chunk, "guid") or tagraw(chunk, "id") or tagraw(chunk, "link")
  id = id and id:match("^%s*(.-)%s*$") or ""
  if id == "" then id = title end
  local date = tagraw(chunk, "pubDate") or tagraw(chunk, "published") or tagraw(chunk, "updated")
    or tagraw(chunk, "dc:date")
  local link = tagraw(chunk, "link")
  if not link or not link:find("^%s*https?://") then
    link = chunk:match('<link[^>]-rel="alternate"[^>]-href="([^"]+)"') or chunk:match('<link[^>]-href="([^"]+)"')
  end
  link = link and decode(link:match("^%s*(.-)%s*$")) or ""
  if link:find("[\t\r\n ]") or not link:find("^https?://") then link = "" end
  return { h = hash(id), date = short_date(date), title = title, sum = desc, link = link }
end

local function parse_feed(body)
  local tag = body:find("<item[%s>]") and "item" or (body:find("<entry[%s>]") and "entry")
  if not tag then return {} end
  local open, close = "<" .. tag .. "[%s>]", "</" .. tag .. ">"
  local items, pos = {}, 1
  while #items < MAX_ITEMS do
    local s = body:find(open, pos)
    if not s then break end
    local _, e2 = body:find(close, s, true)
    if not e2 then break end                      -- truncated last item: drop it
    local it = parse_item(body:sub(s, e2))
    if it then items[#items + 1] = it end
    pos = e2 + 1
  end
  return items
end

------------------------------------------------------------------ storage
local feeds = {}
local readlist, readset = {}, {}
local status_line = ""

local function load_feeds()
  local raw = safe_read(FEEDS_FILE, 8192)
  if not raw then
    raw = DEFAULT_FEEDS
    pcall(storage.write_file, FEEDS_FILE, raw)
  end
  local out = {}
  for rawline in (raw .. "\n"):gmatch("(.-)\r?\n") do
    local line = rawline:match("^%s*(.-)%s*$")
    if line ~= "" and line:sub(1, 1) ~= "#" and #out < MAX_FEEDS then
      local name, url = line:match("^(.-)%s*|%s*(https?://%S+)$")
      if not url then url = line:match("^(https?://%S+)$") end
      if url then
        if not name or name == "" then name = url:match("^https?://([^/]+)") or url end
        name = name:gsub("^www%.", "")
        out[#out + 1] = { name = name, url = url, slot = #out + 1, items = {}, fetched = "" }
      end
    end
  end
  return out
end

local function cache_path(f) return DIR .. "/f" .. f.slot .. ".txt" end

local function load_feed(f)
  f.items, f.fetched = {}, ""
  local raw = safe_read(cache_path(f), 65536)
  if not raw then return end
  local lines = {}
  for l in raw:gmatch("(.-)\n") do lines[#lines + 1] = l end
  if not lines[1] then return end
  local u, fetched = lines[1]:match("^#\t([^\t]*)\t(.*)$")
  if u ~= f.url then return end                   -- feeds.txt changed under this slot
  f.fetched = fetched or ""
  local i = 2
  while i <= #lines do
    local h, d, t, lk = lines[i]:match("^@\t(%x+)\t([^\t]*)\t([^\t]*)\t?(.*)$")
    if h then
      f.items[#f.items + 1] = { h = h, date = d, title = t, sum = lines[i + 1] or "", link = lk or "" }
      i = i + 2
    else
      i = i + 1
    end
  end
end

local function save_feed(f, items, fetched)
  local out = { "#\t" .. f.url .. "\t" .. fetched }
  for _, it in ipairs(items) do
    out[#out + 1] = "@\t" .. it.h .. "\t" .. it.date .. "\t" .. it.title .. "\t" .. (it.link or "")
    out[#out + 1] = it.sum
  end
  pcall(storage.makedirs, DIR)
  local ok, err = pcall(storage.write_file, cache_path(f), table.concat(out, "\n") .. "\n")
  return ok, err
end

local function load_read()
  local raw = safe_read(READ_FILE, 65536)
  if not raw then return end
  for h in raw:gmatch("%x+") do
    if not readset[h] then readlist[#readlist + 1] = h; readset[h] = true end
  end
end

local function mark_read(h)
  if readset[h] then return end
  readset[h] = true
  readlist[#readlist + 1] = h
  if #readlist > MAX_READ then
    local drop, nl = #readlist - MAX_READ, {}
    for i = 1, drop do readset[readlist[i]] = nil end
    for i = drop + 1, #readlist do nl[#nl + 1] = readlist[i] end
    readlist = nl
  end
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, READ_FILE, table.concat(readlist, "\n") .. "\n")
end

local function unread_count(f)
  local n = 0
  for _, it in ipairs(f.items) do if not readset[it.h] then n = n + 1 end end
  return n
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

-- The device rejected a headers TABLE in http.get ("string expected, got table"), so several
-- call forms are tried. A form that fails with an argument error is skipped for the rest of the run.
local forms_dead = {}
local function try_form(n, url)
  if n == 1 then return pcall(solaros.http.request, "GET", url, nil, HEADERS, 15000, MAX_BODY)
  elseif n == 2 then return pcall(solaros.http.get, url, HEADERS_STR, 15000, MAX_BODY)
  elseif n == 3 then return pcall(solaros.http.get, url, nil, 15000)      -- same as weather.lua
  end
end

local function tidy(e)
  e = tostring(e):gsub("^.-:%d+:%s*", "")
  e = e:gsub("bad argument #(%d+) to '[^']*' %(([^)]*)%)", "arg%1 %2")
  return e
end

-- returns item count, or nil + error text. Stages are tagged so a failure says where it happened.
local function sync_feed(f, fetched)
  local res, via
  local errs = {}
  local plain = f.url:gsub("^https://", "http://")
  local steps = {}
  for n = 1, 3 do if not forms_dead[n] then steps[#steps + 1] = { n, f.url } end end
  if plain ~= f.url then steps[#steps + 1] = { 3, plain, "http" } end    -- last resort: skip TLS
  for i, st in ipairs(steps) do
    local ok, r = try_form(st[1], st[2])
    if ok and type(r) == "table" and r.status_code == 200 and r.body then
      res, via = r, st[1] .. (st[3] and "p" or "")
      break
    end
    local tag = st[1] .. (st[3] and "p" or "")
    if ok and type(r) == "table" and r.status_code then
      errs[#errs + 1] = tag .. ":HTTP" .. tostring(r.status_code)
      if r.status_code == 404 or r.status_code == 410 then break end
    else
      local e = ok and "bad reply" or tidy(r)
      errs[#errs + 1] = tag .. ":" .. e
      if not ok and e:find("arg%d") then forms_dead[st[1]] = true end   -- call shape rejected
    end
    if i < #steps then sleep(1000) end
  end
  local lasterr = table.concat(errs, " | ")
  if not res then return nil, lasterr or "failed" end
  local pok, items = pcall(parse_feed, res.body)
  local blen = #res.body
  res = nil
  collectgarbage()
  if not pok then return nil, "parse: " .. tostring(items) end
  if #items == 0 then return nil, "no items in " .. blen .. " bytes" end
  local ok, err = save_feed(f, items, fetched)
  if not ok then return nil, "save: " .. tostring(err) end
  load_feed(f)
  return #items, via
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

------------------------------------------------------------------ feeds screen
local function feeds_per_page() return math.max(1, (LH - 36 - 56) // 34) end

local function draw_feeds(page)
  begin_screen()
  local total = 0
  for _, f in ipairs(feeds) do total = total + unread_count(f) end
  gfx.text(10, 20, "RSS")
  local info = total .. " unread"
  gfx.text(LW - 10 - #info * 8, 20, info)
  gfx.fill_rect(10, 28, LW - 20, 1)
  local per = feeds_per_page()
  local pages = math.max(1, (#feeds + per - 1) // per)
  if #feeds == 0 then
    gfx.text(10, 60, "No feeds found.")
    gfx.text(10, 78, "Edit /feeds.txt")
  end
  for k = (page - 1) * per + 1, math.min(#feeds, page * per) do
    local f = feeds[k]
    local y = 34 + (k - (page - 1) * per - 1) * 34
    local u = unread_count(f)
    marker(10, y + 8, u > 0)
    gfx.text(26, y + 16, short(f.name, cpl() - 2))
    local sub
    if f.err then sub = "ERR " .. f.err
    elseif #f.items == 0 then sub = "not synced"
    else sub = string.format("%d new of %d  %s", u, #f.items, f.fetched) end
    gfx.text(26, y + 31, short(sub, cpl() - 2))
    gfx.fill_rect(10, y + 33, LW - 20, 1)
    add_hit(0, y, LW, 34, "feed", k)
  end
  gfx.text(10, LH - 46, short(status_line, cpl()))
  local defs = { { "sync", pages > 1 and "SYNC" or "SYNC ALL" }, { "edit", "EDIT" } }
  if pages > 1 then defs[#defs + 1] = { "more", page .. "/" .. pages } end
  defs[#defs + 1] = { "quit", "QUIT" }
  button_row(defs)
  gfx.present()
  return pages
end

local sync_list = nil
local function draw_sync(st, msg)
  gfx.clear(gfx.WHITE); gfx.color(gfx.BLACK); gfx.font(gfx.FONT_BOLD)
  gfx.text(10, 20, "RSS sync")
  gfx.fill_rect(10, 28, LW - 20, 1)
  local nw = cpl() - 10
  local y = 48
  for i, f in ipairs(sync_list or feeds) do
    if y > LH - 60 then break end
    local s = st[i]
    gfx.text(10, y, string.format("%-" .. nw .. "s %s", short(f.name, nw), s.s))
    if s.d then
      local el = wrap(s.d, cpl() - 2, 6)
      for k, l in ipairs(el) do gfx.text(10, y + 16 * k, "  " .. l) end
      y = y + 16 * #el + 22
    else
      y = y + 22
    end
  end
  gfx.text(10, LH - 30, short(msg or "", cpl()))
  gfx.text(10, LH - 12, short("wifi: " .. wifi_text(), cpl()))
  gfx.present()
end

local wait_tap
local function do_sync(only)
  local list = only and { only } or feeds
  sync_list = list
  if #list == 0 then return end
  local st = {}
  for i = 1, #list do st[i] = { s = "waiting" } end
  draw_sync(st, "connecting wifi...")
  local ok = wifi_connect(function(m) draw_sync(st, m) end)
  if not ok then
    for i = 1, #list do st[i].s = "skipped" end
    draw_sync(st, "no wifi. Is a network saved?")
    sleep(2500)
    wifi_off()
    status_line = "sync failed: no wifi"
    sync_list = nil
    return
  end
  local fetched = now_str()
  local okc, log = 0, {}
  for i, f in ipairs(list) do
    if solaros.should_exit() then break end
    st[i].s = "fetching"
    draw_sync(st, "syncing " .. i .. "/" .. #list)
    local n, info = sync_feed(f, fetched)
    if n then st[i].s = "ok " .. n .. " v" .. tostring(info); okc = okc + 1; f.err = nil
    else st[i].s = "FAIL"; st[i].d = info; f.err = info end
    log[#log + 1] = f.name .. ": " .. (n and ("ok " .. n .. " via " .. tostring(info)) or ("FAIL " .. tostring(info)))
  end
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, DIR .. "/log.txt", fetched .. "\n" .. table.concat(log, "\n") .. "\n")
  wifi_off()
  if okc < #list then
    draw_sync(st, "tap to continue")
    input.clear()
    wait_tap()
  else
    draw_sync(st, "done")
  end
  status_line = string.format("synced %d/%d %s", okc, #list, fetched)
  sync_list = nil
  input.clear()
end

------------------------------------------------------------------ idle / input
local function clock_ms()
  local f = solaros.time and solaros.time.uptime_ms
  if type(f) == "function" then
    local ok, v = pcall(f)
    if ok and type(v) == "number" then return v end
  end
end

local has_getch = type(rawgfx.getch) == "function"

-- tap or keyboard key. Returns "tap", x, y  or  "key", code  or nil after idle timeout.
-- gfx.getch returns a plain number (ASCII), verified with keyprobe on the device.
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

------------------------------------------------------------------ headline list
local function layout_list(items, tcpl, avail)
  local pages, cur, y = {}, {}, 0
  for i, it in ipairs(items) do
    local lines = wrap(it.title, tcpl, 3)
    local h = #lines * 16 + 10
    if y + h > avail and #cur > 0 then pages[#pages + 1] = cur; cur = {}; y = 0 end
    cur[#cur + 1] = { i = i, lines = lines, h = h }
    y = y + h
  end
  if #cur > 0 then pages[#pages + 1] = cur end
  if #pages == 0 then pages[1] = {} end
  return pages
end

local function page_of(pages, idx)
  for p, rows in ipairs(pages) do
    for _, r in ipairs(rows) do if r.i == idx then return p end end
  end
  return 1
end

local function draw_list(f, pages, page)
  begin_screen()
  gfx.text(10, 20, short(f.name, cpl() - 6))
  local pg = page .. "/" .. #pages
  gfx.text(LW - 10 - #pg * 8, 20, pg)
  gfx.fill_rect(10, 28, LW - 20, 1)
  local y = 34
  if #f.items == 0 then
    gfx.text(10, y + 20, "No items yet. Go back")
    gfx.text(10, y + 38, "and tap SYNC.")
  end
  for _, r in ipairs(pages[page]) do
    local it = f.items[r.i]
    marker(10, y + 5, not readset[it.h])
    for k, line in ipairs(r.lines) do gfx.text(26, y + 14 + (k - 1) * 16, line) end
    gfx.fill_rect(10, y + r.h - 1, LW - 20, 1)
    add_hit(0, y, LW, r.h, "item", r.i)
    y = y + r.h
  end
  button_row({ { "prev", "PREV" }, { "next", "NEXT" }, { "sync", "SYNC" }, { "back", "BACK" } })
  gfx.present()
end

------------------------------------------------------------------ full article (on demand)
local function full_path(it) return DIR .. "/a" .. it.h .. ".txt" end

local function load_full(it)
  local raw = safe_read(full_path(it), 65536)
  if raw and raw:find("%S") then return (raw:gsub("\n+$", "")) end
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

-- Streams the article page and keeps paragraph text. Prefers paragraphs inside <article> or
-- #maincontent / <main>; falls back to every <p> on the page. Stops early once the article ends
-- or enough text is collected, so a long page is not downloaded in full.
-- Returns text or nil + error.
local function fetch_full(it)
  local ok, h = pcall(solaros.http.stream_open, "GET", it.link, nil, nil, 15000)
  if not ok then return nil, "open: " .. tidy(h) end
  local buf, seen, idle = "", 0, 0
  local started, ended = false, false
  local A, B, alen, blen, lastA, lastB = {}, {}, 0, 0, "", ""
  local err

  local function mark_start(str)
    if not started and (str:find("<article[%s>]") or str:find('id="maincontent"', 1, true)
      or str:find("<main[%s>]")) then started = true end
  end
  local function mark_end(str)
    if started and not ended and (str:find("</article>", 1, true) or str:find("</main>", 1, true)) then ended = true end
  end

  local function process()
    local pos = 1
    while true do
      local s1 = buf:find("<[ph][1-4]?[%s>]", pos)
      if not s1 then break end
      local tag = buf:match("^<(h?p?[1-4]?)", s1)
      local gt = buf:find(">", s1, true)
      if not gt then break end
      local close = (buf:sub(s1 + 1, s1 + 1) == "h") and ("</" .. buf:sub(s1 + 1, s1 + 2) .. ">") or "</p>"
      local e1, e2 = buf:find(close, gt, true)
      if not e1 then break end
      local before = buf:sub(pos, s1 - 1)
      mark_start(before); mark_end(before)
      local text = clean(buf:sub(gt + 1, e1 - 1))
      if #text >= 25 or (close ~= "</p>" and #text >= 6) then
        if text ~= lastB and blen < MAX_FULL then B[#B + 1] = text; blen = blen + #text + 1; lastB = text end
        if started and not ended and text ~= lastA and alen < MAX_FULL then
          A[#A + 1] = text; alen = alen + #text + 1; lastA = text
        end
      end
      mark_end(buf:sub(s1, e2))
      pos = e2 + 1
    end
    local rest = buf:sub(pos)
    if #rest > 24000 then                       -- no paragraph in a long stretch: skip ahead
      mark_start(rest:sub(1, -4000)); mark_end(rest:sub(1, -4000))
      rest = rest:sub(-4000)
    end
    buf = rest
  end

  while not solaros.should_exit() do
    local rok, ev = pcall(solaros.http.stream_read, h, 2000)
    if not rok then err = "read: " .. tidy(ev); break end
    if ev == nil then
      idle = idle + 1
      if idle > 15 then err = "stalled after " .. seen .. " bytes"; break end
    else
      idle = 0
      local kind = ev.type or ev.event or ev.kind or (type(ev.data) == "string" and "data") or "?"
      if kind == "response" then
        if ev.status_code and ev.status_code ~= 200 then err = "HTTP " .. tostring(ev.status_code); break end
      elseif kind == "data" then
        if type(ev.data) == "string" then
          seen = seen + #ev.data
          buf = buf .. ev.data
          process()
          if (started and ended and alen > 200) or alen >= MAX_FULL then break end
          if seen > 900000 then break end
        end
      elseif kind == "complete" then break
      elseif kind == "error" then err = "stream error"; break end
    end
  end
  pcall(solaros.http.stream_close, h)
  local parts = (#A > 0 and alen > 200) and A or B
  if #parts == 0 then return nil, err or ("no article text in " .. seen .. " bytes") end
  local text = table.concat(parts, "\n")
  if #text > MAX_FULL then text = text:sub(1, MAX_FULL) end
  if #text < 200 and err then return nil, err end
  return text
end

-- Wi-Fi on only for this fetch. Returns text or nil.
local function get_full(it)
  if it.link == "" then
    note_screen("Full article", { "No link stored for this item.", "Sync again to pick up links.", "tap to continue" })
    input.clear(); wait_tap(); return nil
  end
  note_screen("Full article", { short(it.title, 60), "Connecting to Wi-Fi..." })
  local ok = wifi_connect(function(m) note_screen("Full article", { m }) end)
  if not ok then
    wifi_off()
    note_screen("Full article", { "No Wi-Fi.", "tap to continue" })
    input.clear(); wait_tap(); return nil
  end
  note_screen("Full article", { short(it.title, 60), "Downloading..." })
  local text, err = fetch_full(it)
  wifi_off()
  if not text then
    note_screen("Full article failed", { tostring(err), "tap to continue" })
    input.clear(); wait_tap(); return nil
  end
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, full_path(it), text .. "\n")
  input.clear()
  return text
end

-- Hands the article link to browse.lua through /browse_url.txt, then starts it.
-- A successful launch replaces this app (no return). Launch name "lua" is unverified on the device,
-- so we check apps.find first and fall back to a note if it is not there.
local function open_in_browser(it)
  if not it.link or it.link == "" then
    note_screen("Open in browser", { "No link stored for this item.", "Sync again to pick up links.", "tap or press a key" })
    input.clear(); wait_tap(); return
  end
  pcall(storage.write_file, "/browse_url.txt", it.link .. "\n")
  local apps = solaros.apps
  if apps and apps.find and apps.launch then
    local okf, found = pcall(apps.find, "lua")
    if okf and found then
      local ok = pcall(apps.launch, "lua", { "/browse.lua" })
      if ok then return end
    end
  end
  note_screen("Open in browser", { "Link saved. Could not start the browser from here.", "Open Browse from the launcher and it loads this page.", "tap or press a key" })
  input.clear(); wait_tap()
end

local function reader_screen(f, it, text)
  local n, lines, top, per, pages, bw, bh
  local page = 1
  local function build()
    n = cpl()
    lines = {}
    for para in (text .. "\n"):gmatch("(.-)\n") do
      if para ~= "" then
        for _, l in ipairs(wrap(para, n)) do lines[#lines + 1] = l end
        lines[#lines + 1] = ""
      end
    end
    top = 36
    per = math.max(1, (LH - 44 - top) // 16)
    pages = math.max(1, (#lines + per - 1) // per)
    bw, bh = W, H
  end
  build()
  while true do
    if W ~= bw or H ~= bh then      -- the screen rotated: re-wrap, stay at the same place in the article
      local frac = (page - 1) / math.max(1, pages)
      build()
      page = math.min(pages, math.floor(frac * pages) + 1)
    end
    begin_screen()
    gfx.text(10, 16, short(it.title, n - 7) .. string.format(" %d/%d", page, pages))
    gfx.fill_rect(10, 22, LW - 20, 1)
    for i = 1, per do
      local l = lines[(page - 1) * per + i]
      if l then gfx.text(10, top + (i - 1) * 16, l) end
    end
    button_row({ { "prev", "< PREV" }, { "next", "NEXT >" }, { "open", "OPEN" }, { "back", "BACK" } })
    add_hit(0, 0, LW, LH - 42, "body")
    gfx.present()
    local b, quit = wait_ui(function(c)
      if c == 111 or c == 79 then return { id = "open" } end             -- o
      return std_key(c)
    end)
    if quit then return "quit" end
    if b then
      if b.id == "open" then open_in_browser(it)
      elseif b.id == "back" then return "back"
      elseif b.id == "prev" then if page > 1 then page = page - 1 end
      elseif b.id == "next" or b.id == "body" then
        if page < pages then page = page + 1 else return "back" end
      end
    end
  end
end

------------------------------------------------------------------ article
local function draw_article(f, idx)
  begin_screen()
  local it = f.items[idx]
  local n = cpl()
  local info = string.format("%d/%d  %s", idx, #f.items, it.date)
  local y
  if P then
    gfx.text(10, 18, short(f.name, n))
    gfx.text(10, 34, short(info, n))
    y = 40
  else
    gfx.text(10, 18, short(info .. "  " .. f.name, n))
    y = 24
  end
  gfx.fill_rect(10, y, LW - 20, 1)
  y = y + 20
  for _, line in ipairs(wrap(it.title, n, 4)) do
    gfx.text(10, y, line)
    y = y + 16
  end
  y = y + 2
  gfx.fill_rect(10, y, LW - 20, 1)
  y = y + 18
  local limit = (LH - 40 - 8 - y) // 16 + 1       -- lines that fit above the buttons
  local text = it.sum ~= "" and it.sum or "(no summary in feed)"
  if limit > 0 then
    for _, line in ipairs(wrap(text, n, limit)) do
      gfx.text(10, y, line)
      y = y + 16
    end
  end
  button_row({ { "prev", "PREV" }, { "next", "NEXT" }, { "full", load_full(it) and "READ" or "FULL" }, { "open", "OPEN" }, { "list", "LIST" } })
  add_hit(0, 0, LW, LH - 42, "body")              -- tap the text for next, one-handed
  gfx.present()
end

local function article_screen(fi, idx)
  local f = feeds[fi]
  while true do
    mark_read(f.items[idx].h)
    draw_article(f, idx)
    local b, quit = wait_ui(function(c)
      if c == 102 or c == 70 or c == 114 or c == 82 then return { id = "full" } end   -- f / r
      if c == 111 or c == 79 then return { id = "open" } end                           -- o
      local k = std_key(c)
      if k and k.id == "back" then return { id = "list" } end
      return k
    end)
    if quit then return "quit" end
    if b then
      if b.id == "list" then return "list", idx
      elseif b.id == "open" then open_in_browser(f.items[idx])
      elseif b.id == "prev" then if idx > 1 then idx = idx - 1 end
      elseif b.id == "full" then
        local it = f.items[idx]
        local text = load_full(it) or get_full(it)
        if text then
          if reader_screen(f, it, text) == "quit" then return "quit" end
        end
      elseif b.id == "next" or b.id == "body" then
        if idx < #f.items then idx = idx + 1 else return "list", idx end
      end
    end
  end
end

local function list_screen(fi)
  local f = feeds[fi]
  local pages = layout_list(f.items, (LW - 34) // 8, LH - 36 - 50)
  local page = 1
  local bw, bh = W, H
  while true do
    if W ~= bw or H ~= bh then      -- the screen rotated: re-lay the list, stay near the same item
      local keep = pages[page] and pages[page][1] and pages[page][1].i or 1
      pages = layout_list(f.items, (LW - 34) // 8, LH - 36 - 50)
      page = page_of(pages, keep)
      bw, bh = W, H
    end
    draw_list(f, pages, page)
    local b, quit = wait_ui(function(c)
      if c >= 49 and c <= 57 then                       -- 1-9 opens that row on this page
        local r = pages[page][c - 48]
        return r and { id = "item", arg = r.i } or nil
      end
      if c == 115 or c == 83 then return { id = "sync" } end          -- s: sync this feed only
      return std_key(c)
    end)
    if quit then return "quit" end
    if b then
      if b.id == "back" then return "feeds"
      elseif b.id == "sync" then
        do_sync(f)
        pages = layout_list(f.items, (LW - 34) // 8, LH - 36 - 50)
        page = 1
      elseif b.id == "next" then if page < #pages then page = page + 1 end
      elseif b.id == "prev" then if page > 1 then page = page - 1 end
      elseif b.id == "item" then
        local r, last = article_screen(fi, b.arg)
        if r == "quit" then return "quit" end
        page = page_of(pages, last or b.arg)
      end
    end
  end
end

-- Opens /feeds.txt in a built-in editor. A successful launch replaces this app (no return),
-- so reopen RSS afterwards and it reads the new list.
local function edit_feeds()
  for _, app in ipairs({ "edit", "writer" }) do
    local ok = solaros.apps and pcall(solaros.apps.launch, app, { FEEDS_FILE })
    if ok then return end
  end
  note_screen("Edit feeds", { "Could not open an editor.", "Edit " .. FEEDS_FILE .. " from the shell:", "edit " .. FEEDS_FILE, "tap or press a key" })
  input.clear(); wait_tap()
end

local function feeds_screen()
  local page = 1
  while true do
    local pages = draw_feeds(page)
    local per = feeds_per_page()
    local b, quit = wait_ui(function(c)
      if c >= 49 and c <= 57 then                       -- 1-9 opens that feed on this page
        local k = (page - 1) * per + (c - 48)
        return feeds[k] and { id = "feed", arg = k } or nil
      end
      if c == 115 or c == 83 then return { id = "sync" } end            -- s
      if c == 101 or c == 69 then return { id = "edit" } end            -- e
      if c == 113 or c == 81 or c == 8 or c == 127 then return { id = "quit" } end   -- q / Backspace
      if c == 110 or c == 78 then return { id = "more" } end            -- n
      return nil
    end)
    if quit then return "quit" end
    if b then
      if b.id == "quit" then return "quit"
      elseif b.id == "sync" then do_sync(); page = 1
      elseif b.id == "edit" then edit_feeds()
      elseif b.id == "more" then page = page % pages + 1
      elseif b.id == "feed" then return "list", b.arg end
    end
  end
end

------------------------------------------------------------------ main
local function main()
  W, H = rawgfx.size()
  P = H > W
  K = math.min(W, H) / 240
  LW, LH = math.floor(W / K), math.floor(H / K)   -- integers, so string.format widths stay valid
  feeds = load_feeds()
  load_read()
  for _, f in ipairs(feeds) do load_feed(f) end
  input.clear()
  local screen, fi = "feeds", 1
  while not solaros.should_exit() and not want_quit do
    if screen == "feeds" then screen, fi = feeds_screen()
    elseif screen == "list" then screen = list_screen(fi)
    else return end
  end
end

rawgfx.begin()
local okm, err = pcall(main)
rawgfx["end"]()
wifi_off()
if not okm then error(err) end
