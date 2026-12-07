-- Power status for SolarOS (touch): Sticky battery + BLE keyboard battery.
-- Portrait or landscape. Run:  lua /power.lua
-- Reads only when opened or when REFRESH is tapped (no polling, no Wi-Fi).
-- SLEEP = light sleep (KEY wakes). POWER OFF = shutdown, needs a second tap to confirm.
-- Both run a one-line script (/pwr_sleep.sh, /pwr_off.sh) through solaros.schedule.
local solaros = require("solaros")
local rawgfx, input, storage = solaros.gfx, solaros.input, solaros.storage

local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }
local IDLE_S = 120

------------------------------------------------------------------ scaling (same scheme as weather)
local K, P, W, H, TS = 1, false, 400, 240, 1
local gfx = setmetatable({
  fill_rect = function(x, y, w, h) rawgfx.fill_rect(x * K // 1, y * K // 1, math.max(1, w * K // 1), math.max(1, h * K // 1)) end,
  rect = function(x, y, w, h) rawgfx.rect(x * K // 1, y * K // 1, math.max(1, w * K // 1), math.max(1, h * K // 1)) end,
  text = function(x, y, t) rawgfx.text(x * K // 1, y * K // 1, t) end,
}, { __index = rawgfx })

------------------------------------------------------------------ big digits (seven segment)
local SEG = {
  ["0"] = "abcdef", ["1"] = "bc", ["2"] = "abged", ["3"] = "abgcd", ["4"] = "fgbc",
  ["5"] = "afgcd", ["6"] = "afgedc", ["7"] = "abc", ["8"] = "abcdefg", ["9"] = "abcdfg",
  ["-"] = "g", [" "] = "",
}
local function glyph(ch, x, y, w, h, t)
  local s = SEG[ch]
  if not s or s == "" then return end
  local mid = y + (h - t) // 2
  local function has(c) return s:find(c, 1, true) ~= nil end
  if has("a") then gfx.fill_rect(x, y, w, t) end
  if has("g") then gfx.fill_rect(x, mid, w, t) end
  if has("d") then gfx.fill_rect(x, y + h - t, w, t) end
  if has("f") then gfx.fill_rect(x, y, t, h // 2 + t // 2) end
  if has("b") then gfx.fill_rect(x + w - t, y, t, h // 2 + t // 2) end
  if has("e") then gfx.fill_rect(x, mid, t, h - (mid - y)) end
  if has("c") then gfx.fill_rect(x + w - t, mid, t, h - (mid - y)) end
end
local function bignum(str, x, y, w, h, t)   -- returns x after the last glyph
  for ch in str:gmatch(".") do
    glyph(ch, x, y, w, h, t); x = x + w + 6
  end
  return x
end

------------------------------------------------------------------ helpers
local function short(s, n)
  s = tostring(s or ""):gsub("%s+", " ")
  return #s > n and s:sub(1, n) or s
end

local function pick(t, ...)   -- first non-nil field among the given names
  for i = 1, select("#", ...) do
    local v = t[select(i, ...)]
    if v ~= nil then return v end
  end
  return nil
end

local function dump(t)   -- "k=v k=v" sorted, so unexpected field names are visible on screen
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = tostring(k) end
  table.sort(keys)
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = k .. "=" .. tostring(t[k]) end
  return table.concat(out, " ")
end

local function wrap(s, n, maxlines)
  local lines, line = {}, ""
  for w0 in tostring(s or ""):gmatch("%S+") do
    local word = w0
    while #word > n do   -- hard-split very long words
      if line ~= "" then lines[#lines + 1] = line; line = "" end
      lines[#lines + 1] = word:sub(1, n); word = word:sub(n + 1)
    end
    if line == "" then line = word
    elseif #line + 1 + #word <= n then line = line .. " " .. word
    else lines[#lines + 1] = line; line = word end
  end
  if line ~= "" then lines[#lines + 1] = line end
  while #lines > maxlines do table.remove(lines) end
  return lines
end

------------------------------------------------------------------ data
local function read_sticky()
  local r = {}
  local b = solaros.battery
  if b == nil then r.err = "no solaros.battery"; return r end
  local s = b.status
  if type(s) == "function" then
    local ok, v = pcall(s)
    if not ok then r.err = short(v, 40); return r end
    s = v
  end
  if type(s) ~= "table" then r.err = "status is " .. type(s); return r end
  r.raw = dump(s)
  local v = tonumber(pick(s, "voltage_mv", "voltage", "mv", "millivolts"))
  if v then r.volts = v > 100 and v / 1000 or v end
  local p = tonumber(pick(s, "percent", "percentage", "pct", "level"))
  if p then r.pct = math.max(0, math.min(100, math.floor(p + 0.5))) end
  r.est = s.percent_estimated and true or false
  r.ext, r.ext_known = s.external_power and true or false, s.external_power_known and true or false
  r.chg, r.chg_known = s.charging and true or false, s.charging_known and true or false
  local ok, st = pcall(function() return solaros.charger.status() end)
  if ok and type(st) == "table" then r.charger = tostring(st.state or dump(st)) end
  return r
end

local function read_keyboard()
  local k = {}
  local ok, c = pcall(function() return solaros.ble.connected() end)
  if ok then k.connected = c and true or false else k.err = short(c, 40) end
  local ok2, s = pcall(function() return solaros.ble.status() end)
  if ok2 then
    if type(s) == "table" then s = dump(s) end
    s = tostring(s or "")
    k.raw = s
    local p = s:lower():match("battery%s*[:=]?%s*(%d+)") or s:match("(%d+)%s*%%")
    if p then k.pct = math.max(0, math.min(100, tonumber(p))) end
  elseif not k.err then
    k.err = short(s, 40)
  end
  return k
end

local function power_state(s)
  local est = s.ext_known and "" or " ~"
  if s.chg then return "CHARGING" .. (s.chg_known and "" or " ~") end
  if s.ext then return "USB power" .. est end
  return "ON BATTERY" .. est
end

------------------------------------------------------------------ drawing
local btns = {}
local function btn(x, y, w, h, id, label) return { x = x, y = y, w = w, h = h, id = id, label = label } end
local function hit(b, x, y) return x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h end
local function draw_button(b)
  gfx.color(gfx.WHITE); gfx.fill_rect(b.x, b.y, b.w, b.h)
  gfx.color(gfx.BLACK); gfx.rect(b.x, b.y, b.w, b.h)
  gfx.font(gfx.FONT_BOLD)
  gfx.text(b.x + 8, b.y + b.h // 2 + 4, b.label)
end

local function bar(x, y, w, h, pct)
  gfx.color(gfx.BLACK)
  gfx.rect(x, y, w, h)
  if pct then
    local fw = math.floor((w - 4) * pct / 100)
    if fw > 0 then gfx.fill_rect(x + 2, y + 2, fw, h - 4) end
  end
end

local function big_pct(pct, x, y, suffix)
  local nx = bignum(pct and string.format("%d", pct) or "--", x, y, 20, 34, 4)
  gfx.text(nx + 2, y + 30, "%" .. (suffix or ""))
end

local function sec_sticky(x, y, w, s)
  gfx.font(gfx.FONT_BOLD)
  gfx.text(x, y, "STICKY")
  if s.err then gfx.text(x, y + 18, s.err); return end
  big_pct(s.pct, x, y + 10, s.est and " est" or "")
  bar(x, y + 52, w, 14, s.pct)
  gfx.text(x, y + 84, s.volts and string.format("%.2f V", s.volts) or "-- V")
  gfx.text(x, y + 100, power_state(s))
  if s.charger then gfx.text(x, y + 116, "charger: " .. short(s.charger, 18)) end
end

local function sec_kb(x, y, w, cw, k)
  gfx.font(gfx.FONT_BOLD)
  gfx.text(x, y, "KEYBOARD")
  if k.err then gfx.text(x, y + 18, k.err); return end
  if k.pct then
    big_pct(k.pct, x, y + 10)
    bar(x, y + 52, w, 14, k.pct)
  else
    gfx.text(x, y + 30, "battery: not reported")
    bar(x, y + 52, w, 14, nil)
  end
  gfx.text(x, y + 84, k.connected and "connected" or "NOT connected")
  for i, line in ipairs(wrap(k.raw, cw, 2)) do gfx.text(x, y + 84 + i * 16, line) end
end

local function draw(sticky, kb, note, armed)
  gfx.clear(gfx.WHITE)
  gfx.color(gfx.BLACK)
  gfx.font(gfx.FONT_BOLD)
  -- raw battery fields are shown only when voltage or percent failed to parse (field names differ)
  local incomplete = sticky.raw and not (sticky.volts and sticky.pct)
  local raw = incomplete and wrap(sticky.raw, P and 28 or 18, P and 2 or 3) or {}
  local offlabel = armed and "TAP AGAIN" or "POWER OFF"
  if P then
    sec_sticky(12, 22, 216, sticky)
    gfx.fill_rect(12, 150, 216, 1)
    sec_kb(12, 172, 216, 27, kb)
    btns = { btn(12, 298, 108, 30, "refresh", "REFRESH"), btn(126, 298, 102, 30, "quit", "QUIT"),
             btn(12, 334, 108, 30, "sleep", "SLEEP"), btn(126, 334, 102, 30, "off", offlabel) }
    if #raw > 0 then
      for i, line in ipairs(raw) do gfx.text(12, 370 + i * 12, line) end
    else
      gfx.text(12, 386, note or "")
    end
  else
    sec_sticky(12, 22, 176, sticky)
    gfx.fill_rect(200, 10, 1, 150)
    sec_kb(212, 22, 176, 22, kb)
    btns = { btn(12, 166, 120, 30, "refresh", "REFRESH"), btn(138, 166, 100, 30, "quit", "QUIT"),
             btn(12, 202, 120, 30, "sleep", "SLEEP"), btn(138, 202, 100, 30, "off", offlabel) }
    gfx.text(252, 184, note or "")
    for i, line in ipairs(raw) do gfx.text(252, 184 + i * 13, line) end
  end
  for _, b in ipairs(btns) do draw_button(b) end
  gfx.present()
end

------------------------------------------------------------------ input / main
local function clock_ms()
  for _, n in ipairs({ "uptime_ms", "ticks_ms", "monotonic_ms", "millis", "now_ms" }) do
    local f = solaros.time and solaros.time[n]
    if type(f) == "function" then
      local ok, v = pcall(f)
      if ok and type(v) == "number" then return v end
    end
  end
end

local function wait_tap()
  local t0, ticks = clock_ms(), 0
  while not solaros.should_exit() do
    local ev = input.read(200)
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

-- No documented Lua call for sleep/shutdown, so write a one-line shell script and let
-- solaros.schedule run it 1 second from now (the "run" action takes an absolute script path).
-- The scheduler found the script at /sdcard/... but not at a bare /... path (verified on device),
-- so write and schedule the explicit /sdcard path, falling back to the bare path if that write fails.
local function power_action(kind)
  local file = kind == "sleep" and "pwr_sleep.sh" or "pwr_off.sh"
  local cmd = kind == "sleep" and "sleep" or "shutdown"
  local name = "pwr_" .. kind
  local path, err
  for _, p in ipairs({ "/sdcard/" .. file, "/" .. file }) do
    local ok, e = pcall(storage.write_file, p, cmd .. "\n")
    if ok then path = p; break end
    err = e
  end
  if not path then return "write failed: " .. short(err, 30) end
  pcall(solaros.schedule.remove, name)   -- clear any old entry of the same name
  local ok2, err2 = pcall(solaros.schedule.add_in, name, 1, "run", path)
  if not ok2 then return "schedule failed: " .. short(err2, 30) end
  return nil
end

local function goodbye()
  gfx.clear(gfx.WHITE)
  gfx.color(gfx.BLACK)
  gfx.font(gfx.FONT_BOLD)
  gfx.text(12, 40, "Powered off.")
  gfx.text(12, 60, "Press KEY to start.")
  gfx.present()
end

local function main()
  W, H = rawgfx.size()
  P = H > W
  K = math.min(W, H) / 240
  local sticky, kb = read_sticky(), read_keyboard()
  local armed = false   -- POWER OFF needs a second tap to confirm
  draw(sticky, kb, "read at open")
  input.clear()
  while not solaros.should_exit() do
    local x, y = wait_tap()
    if not x then break end
    local hitb
    for _, b in ipairs(btns) do
      if hit(b, x, y) then hitb = b; break end
    end
    local was_armed = armed
    armed = false   -- any other tap cancels the confirm
    if hitb then
      if hitb.id == "quit" then return
      elseif hitb.id == "sleep" then
        draw(sticky, kb, "sleeping, KEY wakes")
        local err = power_action("sleep")
        if err then draw(sticky, kb, err) else input.clear() end
      elseif hitb.id == "off" then
        if not was_armed then
          armed = true
          draw(sticky, kb, "tap again to power off", true)
        else
          goodbye()
          local err = power_action("off")
          if err then draw(sticky, kb, err) else input.clear() end
        end
      else
        sticky, kb = read_sticky(), read_keyboard()
        draw(sticky, kb, "refreshed")
      end
    elseif was_armed then
      draw(sticky, kb, "cancelled")
    end
  end
end

rawgfx.begin()
local okm, err = pcall(main)
rawgfx["end"]()
if not okm then error(err) end
