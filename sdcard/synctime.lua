-- synctime.lua: one-tap clock sync. Wi-Fi on, NTP once, Wi-Fi off, shows the result.
-- Wi-Fi is only switched on for the sync and only switched off again if this script turned it on.
local solaros = require("solaros")
local gfx, T = solaros.gfx, solaros.time
local lines = {}

local function show(v)
  if type(v) ~= "table" then return tostring(v) end
  local o = {}
  for n, x in pairs(v) do o[#o + 1] = tostring(n) .. "=" .. tostring(x) end
  table.sort(o)
  return "{" .. table.concat(o, ",") .. "}"
end

local function draw()
  local W = gfx.size()
  local cols = math.max(10, math.floor(W / 8) - 1)
  gfx.clear(gfx.WHITE); gfx.color(gfx.BLACK)
  local y = 16
  for _, l in ipairs(lines) do
    while #l > 0 do
      gfx.text(4, y, l:sub(1, cols)); l = l:sub(cols + 1); y = y + 16
    end
  end
  gfx.present()
end
local function say(s) lines[#lines + 1] = s; draw() end

local function main()
  say("Clock sync")
  local we_started = false
  if solaros.wifi.status_text() == "off" then
    solaros.wifi.start(); solaros.wifi.connect_saved(); we_started = true
  end
  local up = false
  for i = 1, 25 do
    if tostring(solaros.wifi.status_text()):match("^up") then up = true; break end
    T.sleep_ms(1000)
  end
  say("wifi: " .. tostring(solaros.wifi.status_text()))
  if up then
    local ok, e = pcall(T.ntp_sync)
    say("ntp: " .. (ok and "ok " .. show(e) or "ERR " .. tostring(e)))
    T.sleep_ms(2500)
  else
    say("no wifi, not synced")
  end
  if we_started then pcall(solaros.wifi.stop) end
  local ok, v = pcall(T.is_valid)
  say("clock valid: " .. (ok and show(v) or "ERR"))
  ok, v = pcall(T.timezone)
  say("tz: " .. (ok and show(v) or "ERR"))
  ok, v = pcall(T.datetime)
  say("datetime: " .. (ok and show(v) or "ERR"))
  ok, v = pcall(T.utc_datetime)
  say("utc: " .. (ok and show(v) or "ERR"))
  say("tap to exit")
  for _ = 1, 600 do
    local ev = solaros.input.read(200)
    if ev and ev.type == "pointer" and ev.action_name == "down" then break end
  end
end

gfx.begin()
local ok, e = pcall(main)
gfx["end"]()
if not ok then print("synctime error: " .. tostring(e)) end
