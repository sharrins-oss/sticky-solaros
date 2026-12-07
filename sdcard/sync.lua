-- sync.lua v2.3 : writing folder <-> Google Drive (via an Apps Script web app).
--   UP:   /writing  ->  Drive "writing"    new or changed .md / .txt files
--   DOWN: Drive "to-sticky"  ->  /writing/from-drive    (Google Docs arrive as .txt)
-- Never deletes. A file you edited on the Sticky is never overwritten: a newer
-- Drive copy is saved next to it as name.drive.md (these are not sent back up).
-- Run:  lua /sync.lua
-- Settings in /sync.cfg :  url=...  key=...  folder=/writing   (PRIVATE, keep out of GitHub)
--                          down=from-drive   (optional, subfolder of folder=)
local solaros = require("solaros")
local rawgfx, input, storage = solaros.gfx, solaros.input, solaros.storage

local CFG_FILE, STATE_FILE, DOWN_FILE = "/sync.cfg", "/sync.state", "/sync.down"
local LOG_FILE = "/sync.log"      -- timings of the last run, no url or key in it
local MAX_FILE = 65536          -- most Lua can read or write in one go
local MAX_REPLY = 70000
local WAIT_MS = 30000           -- each step; a good one takes a few seconds
local IDLE_S = 300
local EXTS = { md = true, txt = true, markdown = true }
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }

------------------------------------------------------------------ scaling (same scheme as rss)
local K, P, W, H, TS = 1, false, 400, 240, 1
local LW, LH = 400, 240
local gfx = setmetatable({
  fill_rect = function(x, y, w, h) rawgfx.fill_rect(x * K // 1, y * K // 1, math.max(1, w * K // 1), math.max(1, h * K // 1)) end,
  rect = function(x, y, w, h) rawgfx.rect(x * K // 1, y * K // 1, math.max(1, w * K // 1), math.max(1, h * K // 1)) end,
  text = function(x, y, t) rawgfx.text(x * K // 1, y * K // 1, t) end,
}, { __index = rawgfx })

------------------------------------------------------------------ helpers
local function cpl() return math.max(12, (LW - 20) // 8) end
local function short(s, n) s = tostring(s or ""):gsub("%s+", " "); return #s > n and s:sub(1, n) or s end
local function tail(s, n) return #s > n and (".." .. s:sub(-(n - 2))) or s end
local function tidy(e) return (tostring(e):gsub("^.-:%d+:%s*", "")) end
local function sleep(ms)
  local f = solaros.time and solaros.time.sleep_ms
  if type(f) == "function" and pcall(f, ms) then return end
  pcall(input.read, ms)
end

local function hash(s)
  local h = 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) & 0xFFFFFFFF end
  return string.format("%08x", h)
end

local function urlenc(s)
  return (s:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end

local function is_drive_copy(rel) return rel:lower():find("%.drive%d*%.%w+$") ~= nil end

------------------------------------------------------------------ settings and state
local cfg = { url = "", key = "", folder = "/writing", down = "from-drive" }
local sent = {}                 -- path under folder= -> content hash last in step with Drive
local got = {}                  -- path under to-sticky -> { ver = Drive version, hash = content }

local function load_cfg()
  local ok, raw = pcall(storage.read_file, CFG_FILE, 4096)
  if not ok or type(raw) ~= "string" then return "missing " .. CFG_FILE end
  for line in raw:gmatch("[^\r\n]+") do
    local k, v = line:match("^%s*(%a+)%s*=%s*(.-)%s*$")
    if k and v ~= "" then cfg[k] = v end
  end
  if cfg.folder:sub(1, 1) ~= "/" then cfg.folder = "/" .. cfg.folder end
  cfg.folder = cfg.folder:gsub("/+$", "")
  cfg.down = cfg.down:gsub("^/+", ""):gsub("/+$", "")
  if cfg.folder == "" then return "folder= cannot be /" end
  if cfg.down == "" or cfg.down:find("..", 1, true) then return "bad down= in " .. CFG_FILE end
  if not cfg.url:find("^https://") then return "set url= in " .. CFG_FILE end
  if cfg.key == "" then return "set key= in " .. CFG_FILE end
end

-- the first line of each state file holds the url, so a new deployment starts afresh
local function read_state(file)
  local ok, raw = pcall(storage.read_file, file, 65536)
  if not ok or type(raw) ~= "string" then return nil end
  if raw:match("^#([^\n]*)") ~= cfg.url then return nil end
  return raw
end

local function load_state()
  sent, got = {}, {}
  local raw = read_state(STATE_FILE)
  if raw then for path, h in raw:gmatch("\n([^\t\n]+)\t(%x+)") do sent[path] = h end end
  raw = read_state(DOWN_FILE)
  if raw then
    for path, ver, h in raw:gmatch("\n([^\t\n]+)\t(%d+)\t(%x+)") do got[path] = { ver = ver, hash = h } end
  end
end

local function save_state()
  local out = { "#" .. cfg.url }
  for path, h in pairs(sent) do out[#out + 1] = path .. "\t" .. h end
  pcall(storage.write_file, STATE_FILE, table.concat(out, "\n") .. "\n")
end

local function save_down()
  local out = { "#" .. cfg.url }
  for path, g in pairs(got) do out[#out + 1] = path .. "\t" .. g.ver .. "\t" .. g.hash end
  pcall(storage.write_file, DOWN_FILE, table.concat(out, "\n") .. "\n")
end

------------------------------------------------------------------ finding files
local function collect(t, out, depth)           -- scandir returns nested tables
  if type(t) ~= "table" or depth > 4 then return end
  if type(t.name) == "string" then out[#out + 1] = t; return end
  for _, v in pairs(t) do
    if type(v) == "table" then collect(v, out, depth + 1) end
  end
end

local function list_dir(dir)
  local raw, cursor, pages = {}, nil, 0
  repeat
    local ok, res
    if cursor then ok, res = pcall(storage.scandir, dir, cursor, 128)
    else ok, res = pcall(storage.scandir, dir) end
    if not ok then return nil, tidy(res) end
    collect(res, raw, 0)
    cursor = type(res) == "table" and res.next_cursor or nil
    pages = pages + 1
  until not cursor or pages >= 12
  return raw
end

local function walk(rel, out, depth)
  local dir = cfg.folder .. (rel == "" and "" or "/" .. rel)
  local entries, err = list_dir(dir)
  if not entries then return err end
  for _, e in ipairs(entries) do
    local nm = e.name
    if nm:sub(1, 1) ~= "." then
      local r = rel == "" and nm or rel .. "/" .. nm
      local isdir, size = e.is_dir, e.size
      if isdir == nil or size == nil then
        local ok, st = pcall(storage.stat, cfg.folder .. "/" .. r)
        if ok and type(st) == "table" then isdir, size = st.is_dir or st.type == "directory", st.size end
      end
      if isdir then
        if depth < 6 then walk(r, out, depth + 1) end
      elseif EXTS[(nm:match("%.(%w+)$") or ""):lower()] and not is_drive_copy(nm) then
        out[#out + 1] = { rel = r, size = tonumber(size) or 0 }
      end
    end
  end
end

local function read_whole(path)
  local ok, data = pcall(storage.read_file, path, MAX_FILE)
  if ok and type(data) == "string" then return data end
end

-- returns files to send, files too big, total found
local function find_work(all)
  local files = {}
  local err = walk("", files, 0)
  if err then return nil, err end
  table.sort(files, function(a, b) return a.rel < b.rel end)
  local todo, big = {}, {}
  for _, f in ipairs(files) do
    if f.size > MAX_FILE then big[#big + 1] = f
    elseif f.size > 0 then
      local data = read_whole(cfg.folder .. "/" .. f.rel)
      if not data then todo[#todo + 1] = f
      else
        if all or sent[f.rel] ~= hash(data) then todo[#todo + 1] = f end
      end
      data = nil
      collectgarbage()
    end
  end
  return todo, big, #files
end

------------------------------------------------------------------ network
local we_started = false
local function wifi_text() local ok, t = pcall(solaros.wifi.status_text); return ok and tostring(t) or "?" end
local function wifi_up() return wifi_text():sub(1, 2) == "up" end
local function wait_up(ms)
  local waited = 0
  while waited < ms and not solaros.should_exit() do
    if wifi_up() then return true end
    sleep(500); waited = waited + 500
  end
  return wifi_up()
end
local function wifi_connect()
  if wifi_up() then return true end
  local t = wifi_text()
  we_started = true
  if t == "off" then pcall(solaros.wifi.start); sleep(800); pcall(solaros.wifi.connect_saved)
  elseif t:sub(1, 10) ~= "connecting" then pcall(solaros.wifi.connect_saved) end
  if wait_up(30000) then return true end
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

local log = {}
local function now()
  local f = solaros.time and solaros.time.uptime_ms
  if type(f) == "function" then local ok, v = pcall(f); if ok then return v end end
end
local function note(line)
  log[#log + 1] = (line:gsub("https?://%S+", "<url>"))
  while #log > 80 do table.remove(log, 1) end
  pcall(storage.write_file, LOG_FILE, table.concat(log, "\n") .. "\n")
end
local function timed(step, fn, ...)
  local t0 = now()
  local ok, r = pcall(fn, ...)
  local t1 = now()
  local ms = (t0 and t1) and ((t1 - t0) // 1) .. "ms" or "?ms"
  if ok and type(r) == "table" then
    note(string.format("  %s %s %s %d bytes", step, tostring(r.status_code), ms, #(r.body or "")))
  else
    note(string.format("  %s FAILED %s %s", step, ms, tidy(r)))
  end
  return ok, r
end

-- The firmware has differed from the manual on header arguments, so try three call shapes.
-- A rejected shape fails before anything is sent.
local form = 1
local function post(url, body, follow)
  local ctype = "text/plain; charset=utf-8"
  while form <= 3 do
    local ok, r
    if form == 1 then ok, r = timed("post", solaros.http.request, "POST", url, body, { ["Content-Type"] = ctype }, WAIT_MS, MAX_REPLY, follow)
    elseif form == 2 then ok, r = timed("post", solaros.http.post, url, body, "Content-Type: " .. ctype .. "\r\n", WAIT_MS, MAX_REPLY, follow)
    else ok, r = timed("post", solaros.http.post, url, body, nil, WAIT_MS, MAX_REPLY, follow) end
    if ok then return r end
    local e = tidy(r)
    if not (e:find("bad argument") or e:find("expected")) or form == 3 then return nil, e end
    form = form + 1
  end
end

local function location(r)
  if type(r.headers) ~= "table" then return nil end
  for k, v in pairs(r.headers) do
    if tostring(k):lower() == "location" then return v end
  end
end

-- Google runs the script on the POST, then answers with a redirect to the reply.
-- Doing the two steps ourselves means a stuck reply can be asked for again on its own.
local function exchange(url, body)
  local r, err = post(url, body, false)
  if not r then return nil, err end
  local code = r.status_code
  if code ~= 301 and code ~= 302 and code ~= 303 then return r end
  local loc = location(r)
  if not loc then
    note("  no Location header, letting the firmware follow")
    return post(url, body, true)
  end
  -- NOT http.get: in SolarOS 4.19.1 it reads a body argument that a GET does not have and
  -- fails with "bad argument #0" whenever there is junk on the stack. request() is fine.
  for try = 1, 3 do
    if solaros.should_exit() then break end
    local ok, r2 = timed("reply" .. try, solaros.http.request, "GET", loc, nil, nil, WAIT_MS, MAX_REPLY)
    if ok and type(r2) == "table" then return r2 end
    err = tidy(r2)
  end
  return nil, "reply: " .. tostring(err)
end

-- one request to the script. returns the reply text, or nil + reason
local function call(query, body)
  note((query:match("^&a=(%a+)") or "upload"))
  local url = cfg.url .. "?k=" .. urlenc(cfg.key) .. query
  local r, err = exchange(url, body)
  if type(r) ~= "table" then return nil, err or "no reply" end
  local code = r.status_code
  if code ~= 200 then return nil, "HTTP " .. tostring(code) end
  if r.truncated then return nil, "reply cut short" end
  local text = tostring(r.body or "")
  if text:sub(1, 2) == "OK" then return text end
  if text:sub(1, 3) == "ERR" then return nil, short(text, 80) end
  return nil, "got a web page. Access=Anyone?"
end

-- returns true, or nil + reason
local function send(f)
  local data = read_whole(cfg.folder .. "/" .. f.rel)
  if not data then return nil, "cannot read file" end
  local h = hash(data)
  local reply, why = call("&p=" .. urlenc(f.rel), data)
  data = nil
  collectgarbage()
  if not reply then return nil, why end
  sent[f.rel] = h; save_state()
  return true
end

------------------------------------------------------------------ download
local function safe_rel(p)
  if p == "" or p:sub(1, 1) == "/" or p:find("\\", 1, true) then return false end
  for part in p:gmatch("[^/]+") do
    if part:sub(1, 1) == "." then return false end
  end
  return EXTS[(p:match("%.(%w+)$") or ""):lower()] == true and not is_drive_copy(p)
end

-- Drive's list: "OK" then one line per file:  id <tab> version <tab> path
local function remote_list()
  local reply, why = call("&a=list", "list")
  if not reply then
    if why:find("bad file name") then why = "Google script is old: redeploy" end
    return nil, why
  end
  if reply:match("^OK[^\n]*") ~= "OK list" then return nil, "Google script is old: redeploy" end
  local out = {}
  for id, ver, path in reply:gmatch("\n([^\t\n]+)\t(%d+)\t([^\t\r\n]+)") do
    if safe_rel(path) then out[#out + 1] = { id = id, ver = ver, rel = path } end
  end
  return out
end

local function parent_of(path) return path:match("^(.*)/[^/]+$") end

local function make_dirs(dir)
  if not dir or dir == "" or storage.exists(dir) then return end
  make_dirs(parent_of(dir))
  pcall(storage.makedirs, dir)
end

local function write(path, data)
  make_dirs(parent_of(path))
  local ok, res, why = pcall(storage.write_file, path, data)
  if not ok then return nil, tidy(res) end
  if res == false or (res == nil and why) then return nil, tostring(why or "write failed") end
  return true
end

-- first free name.drive.md, name.drive2.md ... (or one already holding this text)
local function copy_name(path, data)
  local stem, ext = path:match("^(.*)(%.%w+)$")
  for i = 1, 20 do
    local c = stem .. ".drive" .. (i > 1 and i or "") .. ext
    if not storage.exists(c) or read_whole(c) == data then return c end
  end
end

-- returns "new", "updated", "clash" (+ the copy's name), "same", or nil + reason
local function fetch(f)
  note("file " .. f.rel)
  local reply, why = call("&a=get&id=" .. urlenc(f.id), "get")
  if not reply then return nil, why end
  local data = reply:match("^OK get\n(.*)$")
  reply = nil
  if not data then return nil, "bad reply" end
  if #data > MAX_FILE then return nil, "over 64K" end
  local h, was = hash(data), got[f.rel]
  local rel = cfg.down .. "/" .. f.rel
  local path = cfg.folder .. "/" .. rel
  local exists = storage.exists(path)
  local result, extra
  local here = exists and read_whole(path)
  if exists and here == data then
    result = "same"
    sent[rel] = sent[rel] or h
  elseif was and was.hash == h and was.ver ~= f.ver then
    result = "same"                       -- Drive touched it, text unchanged: leave yours alone
  elseif not exists or (here and was and hash(here) == was.hash) then
    local ok, err = write(path, data)
    if not ok then return nil, err end
    result = exists and "updated" or "new"
    sent[rel] = h                         -- do not bounce it straight back up
  else
    local c = copy_name(path, data)
    if not c then return nil, "too many .drive copies" end
    local ok, err = write(c, data)
    if not ok then return nil, err end
    result, extra = "clash", c:match("[^/]+$")
  end
  got[f.rel] = { ver = f.ver, hash = h }
  save_state(); save_down()
  data = nil
  collectgarbage()
  return result, extra
end

------------------------------------------------------------------ screen
local hits = {}
local function draw(title, lines, buttons)
  hits = {}
  gfx.clear(gfx.WHITE); gfx.color(gfx.BLACK); gfx.font(gfx.FONT_BOLD)
  gfx.text(10, 20, title)
  gfx.fill_rect(10, 28, LW - 20, 1)
  local y, bottom = 48, LH - (buttons and 50 or 12)
  for _, l in ipairs(lines) do
    local s = tostring(l)
    repeat
      if y > bottom then break end
      gfx.text(10, y, s:sub(1, cpl()))
      s = s:sub(cpl() + 1); y = y + 16
    until s == ""
  end
  if buttons then
    local n = #buttons
    local bw = (LW - 20 - 6 * (n - 1)) // n
    for i, d in ipairs(buttons) do
      local x, by = 10 + (bw + 6) * (i - 1), LH - 40
      gfx.rect(x, by, bw, 32)
      gfx.text(x + math.max(2, (bw - #d[2] * 8) // 2), by + 20, d[2])
      hits[#hits + 1] = { x = x, y = by, w = bw, h = 32, id = d[1] }
    end
  end
  gfx.present()
end

local function clock_ms()
  local f = solaros.time and solaros.time.uptime_ms
  if type(f) == "function" then local ok, v = pcall(f); if ok then return v end end
end

local has_getch = type(rawgfx.getch) == "function"
local KEYS = { [115] = "sync", [10] = "sync", [13] = "sync", [97] = "all", [113] = "quit", [8] = "quit" }
local function wait_button()
  local t0, ticks = clock_ms(), 0
  while not solaros.should_exit() do
    if has_getch then
      local ok, v = pcall(rawgfx.getch, 250)
      if not ok then has_getch = false
      elseif type(v) == "number" and KEYS[v] then return KEYS[v] end
    end
    local ev = input.read(has_getch and 0 or 200)
    if ev then t0, ticks = clock_ms(), 0 else ticks = ticks + 1 end
    local t1 = clock_ms()
    if (t0 and t1 and t1 - t0 > IDLE_S * 1000) or (not t1 and ticks > IDLE_S * 4) then return "quit" end
    if ev and ev.type == "pointer" and ev.mode == input.MODE_ABSOLUTE then
      if ev.x > W or ev.y > H then TS = 2 end
      if PRESS[string.lower(tostring(ev.action_name or ""))] then
        local x, y = ev.x / (K * TS), ev.y / (K * TS)
        for _, b in ipairs(hits) do
          if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then return b.id end
        end
      end
    end
  end
  return "quit"
end

------------------------------------------------------------------ sync run
-- all = send every file again, and re-check every Drive file (brings back deleted ones)
local function run(all)
  log = {}
  draw("SYNC", { "checking files..." })
  local todo, big = find_work(all)
  if not todo then return { "cannot read " .. cfg.folder, tostring(big) } end
  draw("SYNC", { "connecting wifi...", #todo .. " to send" })
  if not wifi_connect() then
    wifi_off()
    return { "No Wi-Fi. Nothing synced.", "Save the network with the", "Wi-Fi tile first." }
  end

  local okn, fails, streak, dead = 0, {}, 0, false
  local function failed(name, why)
    fails[#fails + 1] = { name, why }
    streak = streak + 1
    if streak >= 2 or why:find("bad key") then dead = true end   -- do not burn battery on a dead link
  end

  for i, f in ipairs(todo) do
    if dead or solaros.should_exit() then break end
    draw("SYNC", { "sending " .. i .. "/" .. #todo, tail(f.rel, cpl()) })
    local ok, why = send(f)
    if ok then okn, streak = okn + 1, 0 else failed(f.rel, why) end
  end

  local fetched, clashes, down_note = 0, {}, nil
  if not dead and not solaros.should_exit() then
    draw("SYNC", { "checking Drive..." })
    local list, why = remote_list()
    if not list then down_note = why
    else
      streak = 0
      local want = {}
      for _, f in ipairs(list) do
        if all or not got[f.rel] or got[f.rel].ver ~= f.ver then want[#want + 1] = f end
      end
      for i, f in ipairs(want) do
        if dead or solaros.should_exit() then break end
        draw("SYNC", { "fetching " .. i .. "/" .. #want, tail(f.rel, cpl()) })
        local res, extra = fetch(f)
        if not res then failed(f.rel, extra)
        else
          streak = 0
          if res == "new" or res == "updated" then fetched = fetched + 1
          elseif res == "clash" then clashes[#clashes + 1] = extra end
        end
      end
    end
  end
  wifi_off()

  local out = { "Sent     " .. okn .. " of " .. #todo, "Fetched  " .. fetched }
  if #clashes > 0 then
    out[#out + 1] = "Clashes  " .. #clashes .. ", yours kept"
    out[#out + 1] = "Drive copy saved as:"
    for _, c in ipairs(clashes) do out[#out + 1] = " " .. tail(c, cpl() - 1) end
  end
  if down_note then
    out[#out + 1] = "Download failed:"
    out[#out + 1] = " " .. down_note
  end
  if #big > 0 then
    out[#out + 1] = #big .. " over 64K, NOT sent:"
    out[#out + 1] = " " .. tail(big[1].rel, cpl() - 1)
  end
  for _, x in ipairs(fails) do
    out[#out + 1] = "FAIL " .. tail(x[1], cpl() - 5)
    out[#out + 1] = " " .. x[2]
  end
  return out
end

local function main()
  W, H = rawgfx.size()
  P = H > W
  K = math.min(W, H) / 240
  LW, LH = math.floor(W / K), math.floor(H / K)
  local problem = load_cfg()
  if not problem then
    make_dirs(cfg.folder .. "/" .. cfg.down)
    if not storage.exists(cfg.folder) then problem = "cannot make " .. cfg.folder end
  end
  local lines
  if problem then lines = { problem }
  else
    load_state()
    draw("SYNC", { "checking files..." })
    local todo, big, total = find_work(false)
    if todo then
      lines = { "Folder " .. cfg.folder, total .. " text files", #todo .. " to send",
                "SYNC also checks Drive" }
      if #big > 0 then lines[#lines + 1] = #big .. " over 64K (skipped)" end
    else lines = { "cannot read " .. cfg.folder, tostring(big) } end
  end
  input.clear()
  while not solaros.should_exit() do
    draw("DRIVE SYNC", lines, problem and { { "quit", "QUIT" } }
      or { { "sync", "SYNC" }, { "all", "ALL" }, { "quit", "QUIT" } })
    local b = wait_button()
    if b == "quit" then return end
    if not problem then
      lines = run(b == "all")
      input.clear()
    end
  end
end

rawgfx.begin()
local ok, err = pcall(main)
rawgfx["end"]()
wifi_off()
if not ok then error(err) end
