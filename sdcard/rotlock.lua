-- rotlock.lua : one-tap rotation lock for the Sticky (touch, portrait or landscape).
-- Tilt auto-rotate is done by gesture bindings (tilt -> display orientation). LOCK removes the
-- tilt bindings so the screen stays put (jostling on the tube does nothing); FREE puts them back.
-- Other gesture bindings (swipe-down reboot etc.) are kept either way.
-- It reads the "gesture bind" lines from your startup script (and any .sh script it calls, such as
-- /go/gestures.sh), so keep your bindings there.
-- Hold the Sticky the way you want it, tap LOCK. After a reboot the startup script makes it FREE again.
-- Run:  lua /rotlock.lua
local solaros = require("solaros")
local rawgfx, input, storage = solaros.gfx, solaros.input, solaros.storage

local STATE = "/rotlock.txt"
local STARTUPS = { "/sdcard/.shell/startup", "/.shell/startup" }
local RUNS = { "/sdcard/rotlock_run.sh", "/rotlock_run.sh" }   -- scheduler finds the /sdcard path (as power.lua)
local IDLE_S = 120
local EDGE = 12
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }

------------------------------------------------------------------ canvas
local K, P, W, H, TS = 1, false, 400, 240, 1
local LW, LH = 400, 240
local function setup_canvas()
  W, H = rawgfx.size()
  P = H > W
  K = math.min(W, H) / 240
  LW, LH = math.floor(W / K), math.floor(H / K)
end
local gfx = setmetatable({
  fill_rect = function(x, y, w, h) rawgfx.fill_rect(x * K // 1, y * K // 1, math.max(1, w * K // 1), math.max(1, h * K // 1)) end,
  rect = function(x, y, w, h) rawgfx.rect(x * K // 1, y * K // 1, math.max(1, w * K // 1), math.max(1, h * K // 1)) end,
  text = function(x, y, t) rawgfx.text(x * K // 1, y * K // 1, t) end,
}, { __index = rawgfx })

local function size_changed()
  local cw, ch = rawgfx.size()
  if cw ~= W or ch ~= H then TS = 1; setup_canvas(); return true end
  return false
end

------------------------------------------------------------------ gesture lines and state
local function clock_ms()
  local f = solaros.time and solaros.time.uptime_ms
  if type(f) == "function" then
    local ok, v = pcall(f)
    if ok and type(v) == "number" then return v end
  end
end

local function read_startup()
  for _, p in ipairs(STARTUPS) do
    local ok, d = pcall(storage.read_file, p, 8192)
    if ok and type(d) == "string" and #d > 0 then return d end
  end
end

-- Collects every "gesture bind" line, in order, from the startup script and from any .sh script it
-- calls (one level deep, e.g. /go/gestures.sh). Returns the list and how many are tilt bindings.
local function read_any(p)
  for _, q in ipairs({ p, "/sdcard" .. p }) do
    local ok, d = pcall(storage.read_file, q, 8192)
    if ok and type(d) == "string" and #d > 0 then return d end
  end
end

local function scan(text, depth, all, seen)
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do
    local l = line:match("^%s*(.-)%s*$")
    if l:find("^gesture%s+bind%s") then
      all[#all + 1] = { text = l, tilt = l:find("gesture=tilt", 1, true) ~= nil }
    elseif depth < 1 and l:sub(1, 1) ~= "#" then
      local p = l:match("(/[%w_%.%-/]+%.sh)")
      if p and not seen[p] then
        seen[p] = true
        local d = read_any(p)
        if d then scan(d, depth + 1, all, seen) end
      end
    end
  end
end

local function bind_lines()
  local raw = read_startup()
  if not raw then return nil end
  local all, seen = {}, {}
  scan(raw, 0, all, seen)
  if #all == 0 and not seen["/go/gestures.sh"] then
    local d = read_any("/go/gestures.sh")
    if d then scan(d, 1, all, seen) end
  end
  local tilt = 0
  for _, b in ipairs(all) do if b.tilt then tilt = tilt + 1 end end
  return all, tilt
end

-- locked only counts if no reboot since (a reboot re-runs the startup script, so it is FREE again)
local function is_locked()
  local ok, d = pcall(storage.read_file, STATE, 64)
  if not ok or type(d) ~= "string" then return false end
  local when = tonumber(d:match("^locked%s+(%d+)"))
  if not d:find("^locked") then return false end
  local now = clock_ms()
  if when and now and now < when then return false end
  return true
end

local function save_state(locked)
  pcall(storage.write_file, STATE, locked and ("locked " .. tostring(clock_ms() or 0) .. "\n") or "free\n")
end

-- writes a one-shot shell script and schedules it 1 s from now. Returns nil or an error string.
local function run_script(lines)
  local body = table.concat(lines, "\n") .. "\n"
  local path
  for _, p in ipairs(RUNS) do
    if pcall(storage.write_file, p, body) then path = p; break end
  end
  if not path then return "could not write the script" end
  if not (solaros.schedule and solaros.schedule.add_in) then return "no scheduler" end
  pcall(solaros.schedule.remove, "rotlock")
  local ok, err = pcall(solaros.schedule.add_in, "rotlock", 1, "run", path)
  if not ok then return "schedule failed: " .. tostring(err):sub(1, 40) end
  return nil
end

local function apply(lock)
  local all, tilt = bind_lines()
  if not all then return "no startup script found" end
  if lock and tilt == 0 then return "no tilt bindings found" end
  local lines = { "gesture unbind all" }
  for _, b in ipairs(all) do
    if not (lock and b.tilt) then lines[#lines + 1] = b.text end
  end
  local err = run_script(lines)
  if err then return err end
  save_state(lock)
  return nil
end

------------------------------------------------------------------ drawing
local hits = {}
local function add_hit(x, y, w, h, id) hits[#hits + 1] = { x = x, y = y, w = w, h = h, id = id } end
local function hit_at(x, y)
  for _, b in ipairs(hits) do
    if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then return b.id end
  end
end

local function wrap(text, n)
  local lines, cur = {}, ""
  for w in text:gmatch("%S+") do
    if cur == "" then cur = w
    elseif #cur + 1 + #w <= n then cur = cur .. " " .. w
    else lines[#lines + 1] = cur; cur = w end
  end
  if cur ~= "" then lines[#lines + 1] = cur end
  return lines
end

local function button(x, y, w, h, label, id, solid)
  if solid then gfx.color(gfx.BLACK); gfx.fill_rect(x, y, w, h); gfx.color(gfx.WHITE)
  else gfx.color(gfx.WHITE); gfx.fill_rect(x, y, w, h); gfx.color(gfx.BLACK); gfx.rect(x, y, w, h) end
  gfx.text(x + math.max(4, (w - #label * 8) // 2), y + h // 2 + 4, label)
  gfx.color(gfx.BLACK)
  add_hit(x, y, w, h, id)
end

local function draw(locked, note)
  hits = {}
  gfx.clear(gfx.WHITE); gfx.color(gfx.BLACK)
  if gfx.FONT_BOLD then pcall(gfx.font, gfx.FONT_BOLD) end
  gfx.text(10, 20, "ROTATION")
  gfx.fill_rect(10, 28, LW - 20, 1)
  local cpl = math.max(12, (LW - 20) // 8)
  -- state box
  local by = 44
  if locked then gfx.fill_rect(10, by, LW - 20, 44); gfx.color(gfx.WHITE) else gfx.rect(10, by, LW - 20, 44) end
  local st = locked and "LOCKED" or "FREE"
  gfx.text(10 + (LW - 20 - #st * 8) // 2, by + 27, st)
  gfx.color(gfx.BLACK)
  local msg = locked and "Tilting does nothing. Tap UNLOCK to rotate again."
                       or "Screen follows tilt. Hold it how you want, then tap LOCK."
  local y = by + 66
  for _, l in ipairs(wrap(msg, cpl)) do gfx.text(10, y, l); y = y + 16 end
  if note and note ~= "" then
    y = y + 6
    for _, l in ipairs(wrap(note, cpl)) do gfx.text(10, y, l); y = y + 16 end
  end
  local bh = 40
  local qy = LH - bh - 8
  button(10, qy - bh - 8, LW - 20, bh, locked and "UNLOCK" or "LOCK", "toggle", true)
  button(10, qy, LW - 20, bh, "QUIT", "quit", false)
  gfx.present()
end

------------------------------------------------------------------ input
local want_quit = false
local function is_quit(ev)
  if not ev or ev.type ~= "gesture" then return false end
  local gname = string.lower(tostring(ev.gesture_name or ev.name or ""))
  local dir = string.lower(tostring(ev.direction_name or ev.direction or ""))
  if gname:find("edge", 1, true) and dir == "east" then want_quit = true; return true end
  return false
end

-- returns "tap", id | "redraw" | "quit" | "key", code
local function wait_input()
  local t0 = clock_ms()
  local ticks = 0
  while not solaros.should_exit() and not want_quit do
    local ev = input.read(250)
    if size_changed() then return "redraw" end
    if is_quit(ev) then return "quit" end
    if ev then t0, ticks = clock_ms(), 0 else ticks = ticks + 1 end
    local t1 = clock_ms()
    if (t0 and t1 and t1 - t0 > IDLE_S * 1000) or (not t1 and ticks > IDLE_S * 4) then return "quit" end
    if ev and ev.type == "pointer" and ev.mode == input.MODE_ABSOLUTE then
      if ev.x > W or ev.y > H then TS = 2 end
      if PRESS[string.lower(tostring(ev.action_name or ""))] and ev.x / TS >= EDGE then
        return "tap", hit_at(ev.x / (K * TS), ev.y / (K * TS))
      end
    end
  end
  return "quit"
end

------------------------------------------------------------------ main
local function main()
  setup_canvas()
  local locked, note = is_locked(), ""
  input.clear()
  while true do
    draw(locked, note)
    local kind, a = wait_input()
    if kind == "quit" then return end
    if kind == "tap" and a == "quit" then return end
    if kind == "tap" and a == "toggle" then
      local err = apply(not locked)
      if err then note = "Failed: " .. err
      else
        locked = not locked
        note = "Done. Takes about a second. Tilt to test."
      end
    end
  end
end

local T = rawget(_G, "ROTLOCK_TEST")      -- test hook, unused on the device
if T then T.api = { bind_lines = bind_lines, apply = apply, is_locked = is_locked }; return end

rawgfx.begin()
local ok, e = pcall(main)
rawgfx["end"]()
if not ok then error(e) end
