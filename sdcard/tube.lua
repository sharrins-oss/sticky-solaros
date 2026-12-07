-- London line status (TfL Unified API, no key). Portrait or landscape, touch.
-- Run:  lua /tube.lua
-- LINES picks which lines to show (saved). Tap a line for the reason. Swipe in from the left edge to quit.
-- Wi-Fi is switched off again as soon as the fetch finishes, if this app switched it on.
-- v1 (3 Dec): mock tested only. UNTESTED on the device.
local solaros = require("solaros")
local gfx, input, storage = solaros.gfx, solaros.input, solaros.storage

local DIR, SEL_FILE, CACHE_FILE = "/tube", "/tube/lines.txt", "/tube/cache.txt"
local IDLE_S, EDGE = 180, 12
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }

local LINES = {
  { "bakerloo", "Bakerloo" }, { "central", "Central" }, { "circle", "Circle" }, { "district", "District" },
  { "hammersmith-city", "H'smith&City" }, { "jubilee", "Jubilee" }, { "metropolitan", "Metropolitan" },
  { "northern", "Northern" }, { "piccadilly", "Piccadilly" }, { "victoria", "Victoria" },
  { "waterloo-city", "W'loo&City" }, { "elizabeth", "Elizabeth" }, { "dlr", "DLR" },
  { "liberty", "Liberty" }, { "lioness", "Lioness" }, { "mildmay", "Mildmay" },
  { "suffragette", "Suffragette" }, { "weaver", "Weaver" }, { "windrush", "Windrush" }, { "tram", "Tram" },
}
local NAME = {}
for _, l in ipairs(LINES) do NAME[l[1]] = l[2] end

------------------------------------------------------------------ state
local sel = { central = true, jubilee = true, elizabeth = true }
local data, stamp = {}, ""        -- data[id] = { sev=, desc=, reason= }
local view, page, detail = "status", 1, nil
local msg = ""
local W, H = 240, 400
local btns = {}
local want_quit, we_started = false, false

local function read(path, max)
  local ok, s = pcall(storage.read_file, path, max or 4096)
  if ok and type(s) == "string" and #s > 0 then return s end
end
local function write(path, s)
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, path, s)
end

local function load_sel()
  local s = read(SEL_FILE)
  if not s then return end
  local t, n = {}, 0
  for id in s:gmatch("[%a%-]+") do if NAME[id] then t[id] = true; n = n + 1 end end
  if n > 0 then sel = t end
end
local function chosen()
  local t = {}
  for _, l in ipairs(LINES) do if sel[l[1]] then t[#t + 1] = l[1] end end
  return t
end
local function save_sel() write(SEL_FILE, table.concat(chosen(), "\n") .. "\n") end

local function save_cache()
  local out = { "stamp\t" .. stamp }
  for id, d in pairs(data) do
    out[#out + 1] = table.concat({ id, d.sev, d.desc, d.reason }, "\t")
  end
  write(CACHE_FILE, table.concat(out, "\n") .. "\n")
end
local function load_cache()
  local s = read(CACHE_FILE, 32768)
  if not s then return end
  for line in s:gmatch("[^\n]+") do
    local st = line:match("^stamp\t(.*)$")
    if st then stamp = st
    else
      local id, sev, desc, reason = line:match("^([^\t]+)\t(%d+)\t([^\t]*)\t(.*)$")
      if id then data[id] = { sev = tonumber(sev), desc = desc, reason = reason } end
    end
  end
end

------------------------------------------------------------------ parsing (no JSON library on the device)
local ESC = { n = " ", r = " ", t = " ", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }

-- read the JSON string that starts just after an opening quote
local function json_string(s, i)
  local out = {}
  while i <= #s do
    local j = s:find('[\\"]', i)
    if not j then break end
    out[#out + 1] = s:sub(i, j - 1)
    if s:sub(j, j) == '"' then break end
    local c = s:sub(j + 1, j + 1)
    if c == "u" then
      local code = tonumber(s:sub(j + 2, j + 5), 16) or 63
      out[#out + 1] = (code == 0x2019 or code == 0x2018) and "'" or (code == 0x2013 or code == 0x2014) and "-"
        or (code < 128 and string.char(code)) or " "
      i = j + 6
    else
      out[#out + 1] = ESC[c] or c
      i = j + 2
    end
  end
  return (table.concat(out):gsub("\226\128[\152\153]", "'"):gsub("\226\128[\147\148]", "-"):gsub("%s+", " "))
end

local function parse(body)
  local starts, from = {}, 1
  while true do
    local a = body:find("Entities%.Line,", from)
    if not a then break end
    starts[#starts + 1] = a
    from = a + 1
  end
  local out, n = {}, 0
  for k, a in ipairs(starts) do
    local chunk = body:sub(a, (starts[k + 1] or #body + 1) - 1)
    local id = chunk:match('"id"%s*:%s*"([%a%-]+)"')
    if id then
      local worst, reasons, descs, seen = nil, {}, {}, {}
      for sev, desc in chunk:gmatch('"statusSeverity"%s*:%s*(%d+)%s*,%s*"statusSeverityDescription"%s*:%s*"([^"]*)"') do
        sev = tonumber(sev)
        local good = (sev == 10 or sev == 18)
        local rank = good and 100 or sev      -- lower severity number = worse
        if not worst or rank < worst.rank then worst = { rank = rank, sev = sev } end
        if not seen[desc] then seen[desc] = true; descs[#descs + 1] = desc end
      end
      local pos = 1
      while true do
        local _, e = chunk:find('"reason"%s*:%s*"', pos)
        if not e then break end
        local r = json_string(chunk, e + 1)
        if not seen[r] then seen[r] = true; reasons[#reasons + 1] = r end
        pos = e + 1
      end
      if worst then
        out[id] = { sev = worst.sev, desc = table.concat(descs, ", "), reason = table.concat(reasons, " | "):sub(1, 1500) }
        n = n + 1
      end
    end
  end
  return out, n
end

------------------------------------------------------------------ drawing helpers
local function relayout()
  local w, h = gfx.size()
  if w ~= W or h ~= H then W, H = w, h; page = 1; return true end
  return false
end
local function text(x, y, s) gfx.text(x, y, s) end
local function button(x, y, w, h, id, label, filled)
  btns[#btns + 1] = { x = x, y = y, w = w, h = h, id = id }
  gfx.color(filled and gfx.BLACK or gfx.WHITE); gfx.fill_rect(x, y, w, h)
  gfx.color(gfx.BLACK); gfx.rect(x, y, w, h)
  gfx.color(filled and gfx.WHITE or gfx.BLACK)
  text(x + 6, y + h // 2 + 4, label)
  gfx.color(gfx.BLACK)
end
local function wrap(s, n)
  local lines, cur = {}, ""
  for word in s:gmatch("%S+") do
    while #word > n do
      if cur ~= "" then lines[#lines + 1] = cur; cur = "" end
      lines[#lines + 1] = word:sub(1, n); word = word:sub(n + 1)
    end
    if cur == "" then cur = word
    elseif #cur + 1 + #word <= n then cur = cur .. " " .. word
    else lines[#lines + 1] = cur; cur = word end
  end
  if cur ~= "" then lines[#lines + 1] = cur end
  return lines
end
local function bottom(list)
  local w = (W - 8 - (#list - 1) * 4) // #list
  for i, b in ipairs(list) do button(4 + (i - 1) * (w + 4), H - 36, w, 32, b[1], b[2]) end
end

local function draw_status()
  local ids = chosen()
  text(6, 16, "LINE STATUS " .. stamp)
  text(6, 32, msg)
  local per = math.max(1, (H - 40 - 40) // 40)
  local pages = math.max(1, (#ids + per - 1) // per)
  if page > pages then page = 1 end
  for k = 1, per do
    local id = ids[(page - 1) * per + k]
    if not id then break end
    local d = data[id]
    local y = 40 + (k - 1) * 40
    local bad = d and d.sev ~= 10 and d.sev ~= 18
    btns[#btns + 1] = { x = 4, y = y, w = W - 8, h = 37, id = "line", line = id }
    gfx.color(bad and gfx.BLACK or gfx.WHITE); gfx.fill_rect(4, y, W - 8, 37)
    gfx.color(gfx.BLACK); gfx.rect(4, y, W - 8, 37)
    gfx.color(bad and gfx.WHITE or gfx.BLACK)
    text(10, y + 15, NAME[id])
    text(10, y + 31, d and d.desc:sub(1, (W - 20) // 8) or "no data")
    gfx.color(gfx.BLACK)
  end
  bottom({ { "refresh", "REFRESH" }, { "pick", "LINES" },
           pages > 1 and { "more", page .. "/" .. pages } or { "quit", "QUIT" } })
end

local function draw_pick()
  text(6, 16, "Tap to tick, then DONE")
  local cols = (H > W) and 2 or 4
  local rows = (#LINES + cols - 1) // cols
  local cw, rh = (W - 8) // cols, (H - 24 - 40) // rows
  for i, l in ipairs(LINES) do
    local c, r = (i - 1) % cols, (i - 1) // cols
    local x, y = 4 + c * cw, 24 + r * rh
    button(x, y, cw - 3, rh - 3, "tick", "", sel[l[1]])
    btns[#btns].line = l[1]
    gfx.color(sel[l[1]] and gfx.WHITE or gfx.BLACK)
    text(x + 4, y + (rh - 3) // 2 + 4, l[2]:sub(1, (cw - 8) // 8))
    gfx.color(gfx.BLACK)
  end
  bottom({ { "none", "CLEAR" }, { "done", "DONE" } })
end

local function draw_detail()
  local d = data[detail]
  text(6, 16, NAME[detail])
  local n = (W - 12) // 8
  local lines = wrap(d and (d.desc .. ". " .. (d.reason ~= "" and d.reason or "No problems reported.")) or "No data yet.", n)
  local per = math.max(1, (H - 24 - 40) // 16)
  local pages = math.max(1, (#lines + per - 1) // per)
  if page > pages then page = 1 end
  for k = 1, per do
    local s = lines[(page - 1) * per + k]
    if s then text(6, 24 + k * 16, s) end
  end
  bottom(pages > 1 and { { "back", "BACK" }, { "more", page .. "/" .. pages } } or { { "back", "BACK" } })
end

local function draw()
  relayout()
  btns = {}
  gfx.clear(gfx.WHITE); gfx.color(gfx.BLACK); gfx.font(gfx.FONT_BOLD)
  if view == "pick" then draw_pick() elseif view == "detail" then draw_detail() else draw_status() end
  gfx.present()
end

------------------------------------------------------------------ input
local function is_quit(ev)
  if not ev or ev.type ~= "gesture" then return false end
  local g = string.lower(tostring(ev.gesture_name or ""))
  local dir = string.lower(tostring(ev.direction_name or ""))
  return g:find("edge", 1, true) ~= nil and dir == "east"
end
local function pause(ms)
  local ok, ev = pcall(input.read, ms)
  if ok and is_quit(ev) then want_quit = true end
end

------------------------------------------------------------------ network
local function wifi_text()
  local ok, t = pcall(solaros.wifi.status_text)
  return ok and tostring(t) or "?"
end
local function wifi_off()
  if we_started then
    pcall(solaros.wifi.disconnect); pcall(solaros.wifi.stop)
    we_started = false
  end
end

-- HH:MM from the server's Date header (GMT, so an hour behind UK clocks in summer)
local function server_time(res)
  for k, v in pairs(type(res.headers) == "table" and res.headers or {}) do
    if tostring(k):lower() == "date" then
      local t = tostring(v):match("(%d%d:%d%d):%d%d")
      if t then return t .. " GMT" end
    end
  end
  return ""
end

local function fetch()
  local ids = chosen()
  if #ids == 0 then msg = "no lines ticked: tap LINES"; draw(); return end
  local url = "https://api.tfl.gov.uk/Line/" .. table.concat(ids, ",") .. "/Status"
  msg = "connecting..."; draw()
  if wifi_text() == "off" then
    pcall(solaros.wifi.start); we_started = true
    pause(800)
    pcall(solaros.wifi.connect_saved)
    pause(2500)
  end
  local err = ""
  for try = 1, 10 do
    if want_quit then break end
    local ok, res = pcall(solaros.http.request, "GET", url, nil, nil, 15000, 196608)
    if ok and type(res) == "table" and res.status_code == 200 and res.body then
      local got, n = parse(res.body)
      local cut = res.truncated
      if n > 0 then
        for id, d in pairs(got) do data[id] = d end
        stamp = server_time(res)
        save_cache()
        msg = cut and "reply cut short: tick fewer" or "updated"
      else
        msg = "could not read the reply"
      end
      err = nil
      break
    end
    err = ok and ("HTTP " .. tostring(type(res) == "table" and res.status_code or res)) or tostring(res)
    msg = "try " .. try .. " " .. err:sub(1, 20); draw()
    if try == 5 then   -- one full radio restart half way
      pcall(solaros.wifi.stop); pause(1500)
      pcall(solaros.wifi.start); we_started = true; pause(1000)
      pcall(solaros.wifi.connect_saved); pause(3000)
    else
      pause(2000)
    end
  end
  wifi_off()
  if err then msg = "offline, old data: " .. err:sub(1, 8) end
  collectgarbage()
  if not want_quit then draw(); input.clear() end
end

------------------------------------------------------------------ main
local function act(b)
  local id = b.id
  if id == "quit" then want_quit = true
  elseif id == "refresh" then fetch(); return
  elseif id == "pick" then view, page = "pick", 1
  elseif id == "more" then page = page + 1
  elseif id == "line" then view, detail, page = "detail", b.line, 1
  elseif id == "back" then view, page = "status", 1
  elseif id == "tick" then sel[b.line] = (not sel[b.line]) or nil
  elseif id == "none" then sel = {}
  elseif id == "done" then
    save_sel(); view, page = "status", 1
    for _, l in ipairs(chosen()) do
      if not data[l] then fetch(); return end   -- newly ticked line: go and get it
    end
  end
  if not want_quit then draw() end
end

local function main()
  W, H = gfx.size()
  load_sel(); load_cache()
  draw()
  fetch()
  local idle = 0
  while not solaros.should_exit() and not want_quit do
    local ev = input.read(1000)
    if relayout() then draw(); ev = nil end
    if ev then idle = 0 else idle = idle + 1 end
    if idle >= IDLE_S then break end
    if is_quit(ev) then break end
    if ev and ev.type == "pointer" and ev.mode == input.MODE_ABSOLUTE
        and PRESS[string.lower(tostring(ev.action_name or ""))] and ev.x >= EDGE then
      for i = #btns, 1, -1 do
        local b = btns[i]
        if ev.x >= b.x and ev.x < b.x + b.w and ev.y >= b.y and ev.y < b.y + b.h then act(b); break end
      end
    end
  end
  if view == "pick" then save_sel() end
end

gfx.begin()
local ok, err = pcall(main)
wifi_off()
gfx["end"]()
if not ok then error(err) end
