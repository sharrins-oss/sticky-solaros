-- Cooking timer + stopwatch for SolarOS (touch). Three slots, each a timer or a stopwatch.
-- Portrait or landscape. Run:  lua /timer.lua
--
-- Tap a row to select it, then use the buttons:
--   TIMER rows: +10m +5m +1m +10s -1m CLEAR change the time (works while running too)
--   STOPWATCH rows: one big LAP button (shows the last lap and its split)
--   START / PAUSE   start or pause the selected row
--   RESET           timer: back to the time you started with. Stopwatch: back to zero
--   STOPW / TIMER   turn the selected row into a stopwatch / timer (RESET it first if it is running)
--   CLOCK           open the built-in clock app (ends this app, so if anything is running it
--                   asks twice, like QUIT)
--   QUIT            leave (asks twice if anything is running)
--   Tap the small text at the very bottom to test the alarm beep.
-- When a timer ends the row goes black and it beeps in bursts for up to 2 minutes.
-- Tap anywhere to silence. Tapping +1m / +5m / ... on a finished timer restarts it with that time.
--
-- v2 (2 Dec): swipe in from the left edge to quit (like QUIT: if anything is running, the first swipe
-- only warns and a second swipe stops it all), and the layout redraws when the device rotates, with
-- the timers carrying on. While nothing is changing it now wakes every 3 s to notice a rotation.
-- v3 (3 Dec): CLOCK button (bottom row). UNTESTED on the device.
--
-- E-ink friendly: the screen only redraws when a displayed number changes. Timers update
-- once a minute over 2 min left, then every second. Stopwatches update every second
-- (WATCH_STEP_S). Between updates the app sleeps in input.read(), so no polling, no Wi-Fi.
-- The line above the bottom text shows how long the last redraw took (set DIAG = false to hide).
-- Rows only run while this app is open (leaving the app stops them).
local solaros = require("solaros")
local rawgfx, input = solaros.gfx, solaros.input

local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }
local IDLE_S = 300                     -- quit after this long with nothing running
local MAX_MS = (10 * 3600 - 1) * 1000  -- 9:59:59 cap for timers
local RING_TICK_MS, RING_MAX_TICKS = 500, 240   -- alarm tick, and how long it keeps going (2 min)
local BEEP_HZ, BEEP_MS, BEEP_VOL = 1175, 150, 70
local STEPS = { { 120, 60 }, { 0, 1 } }   -- {if more than N seconds left, show in steps of S}
local WATCH_STEP_S = 1                 -- stopwatch display step in seconds
local DIAG = false                      -- show last redraw time
local MAX_SLEEP_MS = 3000              -- longest single sleep, so a rotation is noticed
local EDGE = 12                        -- touches starting this close to the left edge belong to the quit swipe
local CLOCK_APP = "clock"              -- native app name (it is in apps.list on the device)

------------------------------------------------------------------ scaling (same scheme as power/weather)
local K, P, W, H, TS = 1, false, 400, 240, 1
local VW, VH = 400, 240   -- virtual canvas: short side is always 240 units
local function s(v) return math.floor(v * K) end
local gfx = setmetatable({
  fill_rect = function(x, y, w, h) rawgfx.fill_rect(s(x), s(y), math.max(1, s(w)), math.max(1, s(h))) end,
  rect = function(x, y, w, h) rawgfx.rect(s(x), s(y), math.max(1, s(w)), math.max(1, s(h))) end,
  text = function(x, y, t) rawgfx.text(s(x), s(y), t) end,
}, { __index = rawgfx })

------------------------------------------------------------------ big digits (seven segment)
local SEG = {
  ["0"] = "abcdef", ["1"] = "bc", ["2"] = "abged", ["3"] = "abgcd", ["4"] = "fgbc",
  ["5"] = "afgcd", ["6"] = "afgedc", ["7"] = "abc", ["8"] = "abcdefg", ["9"] = "abcdfg",
}
local function glyph(ch, x, y, w, h, t)
  local seg = SEG[ch]
  if not seg then return end
  local mid = y + (h - t) // 2
  local function has(c) return seg:find(c, 1, true) ~= nil end
  if has("a") then gfx.fill_rect(x, y, w, t) end
  if has("g") then gfx.fill_rect(x, mid, w, t) end
  if has("d") then gfx.fill_rect(x, y + h - t, w, t) end
  if has("f") then gfx.fill_rect(x, y, t, h // 2 + t // 2) end
  if has("b") then gfx.fill_rect(x + w - t, y, t, h // 2 + t // 2) end
  if has("e") then gfx.fill_rect(x, mid, t, h - (mid - y)) end
  if has("c") then gfx.fill_rect(x + w - t, mid, t, h - (mid - y)) end
end
local GAP, COLON_W = 4, 8
local function bigtime(str, x, y, dw, dh, t)
  for ch in str:gmatch(".") do
    if ch == ":" then
      local d = math.max(3, t)
      gfx.fill_rect(x + (COLON_W - d) // 2, y + dh // 3 - d // 2, d, d)
      gfx.fill_rect(x + (COLON_W - d) // 2, y + 2 * dh // 3 - d // 2, d, d)
      x = x + COLON_W + GAP
    else
      glyph(ch, x, y, dw, dh, t)
      x = x + dw + GAP
    end
  end
end

------------------------------------------------------------------ helpers
local function short(v, n)
  v = tostring(v or ""):gsub("%s+", " ")
  return #v > n and v:sub(1, n) or v
end

local function clock_ms()
  for _, n in ipairs({ "uptime_ms", "ticks_ms", "monotonic_ms", "millis", "now_ms" }) do
    local f = solaros.time and solaros.time[n]
    if type(f) == "function" then
      local ok, v = pcall(f)
      if ok and type(v) == "number" then return v end
    end
  end
end

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

local function fmt(sec)
  local h, m, sc = sec // 3600, (sec % 3600) // 60, sec % 60
  if h > 0 then return string.format("%d:%02d:%02d", h, m, sc) end
  return string.format("%02d:%02d", m, sc)
end

-- Quit swipe: in from the left edge (field names verified on the device in weather.lua)
local function is_quit(ev)
  if not ev or ev.type ~= "gesture" then return false end
  local gname = string.lower(tostring(ev.gesture_name or ev.name or ""))
  local dir = string.lower(tostring(ev.direction_name or ev.direction or ""))
  return gname:find("edge", 1, true) ~= nil and dir == "east"
end

------------------------------------------------------------------ rows
-- mode "timer": state "set" (idle, time being chosen), "run", "pause", "done"
--   left_ms valid unless running; end_ms (uptime) valid while running.
--   set_ms = time it was started with (RESET goes back to it); total_ms = progress bar full length.
-- mode "watch": state "set" (zero), "run", "pause"
--   acc_ms = time banked before the current run; start_ms = uptime when the current run began.
--   lap_n / lap_at_ms / lap_delta_ms = last lap.
local function fresh(mode)
  return { mode = mode, state = "set", left_ms = 0, set_ms = 0, total_ms = 0, end_ms = 0, ringing = false,
           acc_ms = 0, start_ms = 0, lap_n = 0, lap_at_ms = 0, lap_delta_ms = 0 }
end
local timers = { fresh("timer"), fresh("timer"), fresh("timer") }

local function remaining(t, now)
  if t.state == "run" then return math.max(0, t.end_ms - now) end
  return t.left_ms
end

local function elapsed(t, now)
  if t.state == "run" then return t.acc_ms + (now - t.start_ms) end
  return t.acc_ms
end

local function step_for(rs)
  for _, st in ipairs(STEPS) do
    if rs > st[1] then return st[2] end
  end
  return 1
end

-- timer seconds as shown on screen: rounded UP to the current step, so 0:00 is only shown when it is really done
local function shown_sec(rem_ms)
  if rem_ms <= 0 then return 0 end
  local rs = rem_ms / 1000
  local st = step_for(rs)
  return math.ceil(rs / st) * st
end

-- ms until the displayed value of a running timer will change
local function next_change_ms(rem_ms)
  if rem_ms <= 0 then return 0 end
  local rs = rem_ms / 1000
  local st = step_for(rs)
  local shown = math.ceil(rs / st) * st
  return math.floor((rs - (shown - st)) * 1000) + 5
end

-- seconds shown for a row, either mode
local function disp_sec(t, now)
  if t.mode == "watch" then
    return (elapsed(t, now) // 1000 // WATCH_STEP_S) * WATCH_STEP_S
  end
  if t.state == "run" then return shown_sec(remaining(t, now)) end
  return math.ceil(remaining(t, now) / 1000)
end

-- ms until the displayed value of a running row changes
local function next_wait(t, now)
  if t.mode == "watch" then
    local period = WATCH_STEP_S * 1000
    return period - (elapsed(t, now) % period) + 5
  end
  return next_change_ms(t.end_ms - now)
end

local function adjust(t, delta, now)   -- timer mode only
  if t.state == "run" then
    local rem = clamp(t.end_ms - now + delta, 0, MAX_MS)
    t.end_ms = now + rem
    t.total_ms = math.max(clamp(t.total_ms + delta, 0, MAX_MS), rem)
  elseif t.state == "done" then
    if delta > 0 then   -- one more minute etc: restart straight away
      local d = clamp(delta, 0, MAX_MS)
      t.left_ms, t.set_ms, t.total_ms = d, d, d
      t.end_ms = now + d
      t.state, t.ringing = "run", false
    end
  else
    t.left_ms = clamp(t.left_ms + delta, 0, MAX_MS)
    if t.state == "set" then t.total_ms = t.left_ms
    else t.total_ms = math.max(clamp(t.total_ms + delta, 0, MAX_MS), t.left_ms) end
  end
end

-- returns a note when it could not do what was asked
local function start_pause(t, now)
  if t.mode == "watch" then
    if t.state == "run" then
      t.acc_ms = t.acc_ms + (now - t.start_ms)
      t.state = "pause"
    else
      t.start_ms = now
      t.state = "run"
    end
    return
  end
  if t.state == "run" then
    t.left_ms = math.max(0, t.end_ms - now)
    t.state = "pause"
  elseif t.state == "done" then
    if t.set_ms <= 0 then return "add some time first" end
    t.left_ms, t.total_ms = t.set_ms, t.set_ms
    t.end_ms = now + t.left_ms
    t.state, t.ringing = "run", false
  else
    if t.left_ms <= 0 then return "add some time first" end
    if t.state == "set" then t.set_ms, t.total_ms = t.left_ms, t.left_ms end
    t.end_ms = now + t.left_ms
    t.state = "run"
  end
end

local function reset(t)
  if t.mode == "watch" then
    t.state, t.acc_ms, t.start_ms = "set", 0, 0
    t.lap_n, t.lap_at_ms, t.lap_delta_ms = 0, 0, 0
    return
  end
  t.state, t.ringing = "set", false
  t.left_ms = t.set_ms
  t.total_ms = t.left_ms
end

local function clear(t)   -- timer mode
  t.state, t.ringing = "set", false
  t.left_ms, t.set_ms, t.total_ms = 0, 0, 0
end

local function lap(t, now)
  if t.state ~= "run" then return "start it first" end
  local at = elapsed(t, now)
  t.lap_n = t.lap_n + 1
  t.lap_delta_ms = at - t.lap_at_ms
  t.lap_at_ms = at
end

local function toggle_mode(t)
  if t.state == "run" or t.state == "pause" or (t.mode == "watch" and t.acc_ms > 0) then
    return "RESET it first"
  end
  local nm = (t.mode == "watch") and "timer" or "watch"
  for k, v in pairs(fresh(nm)) do t[k] = v end
end

------------------------------------------------------------------ alarm
local alert_note, used_audio = "", false

local function beep(first)
  local a = solaros.audio
  local okb, errb
  if a and type(a.tone_async) == "function" then
    okb, errb = pcall(a.tone_async, BEEP_HZ, BEEP_MS, BEEP_VOL)
    if not okb then okb, errb = pcall(a.tone_async, BEEP_HZ, BEEP_MS) end   -- volume arg not accepted? retry without
    used_audio = used_audio or okb
  else
    okb, errb = false, "no audio"
  end
  local okh = false
  if first and solaros.haptic and type(solaros.haptic.play) == "function" then
    okh = pcall(solaros.haptic.play, 1)
  end
  alert_note = okb and "beep sent" or ("beep failed: " .. short(errb, 8))
  if okh then alert_note = alert_note .. " +buzz" end
end

------------------------------------------------------------------ layout
local rows = {}
local btns_timer, btns_watch = {}, {}
local note_x, note_y, diag_y, note_hit

local function btn(x, y, w, h, id, label) return { x = x, y = y, w = w, h = h, id = id, label = label } end
local function hit(b, x, y) return x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h end

local ADD = {
  { "add600", "+10m", 600000 }, { "add300", "+5m", 300000 }, { "add60", "+1m", 60000 },
  { "add10", "+10s", 10000 }, { "sub60", "-1m", -60000 }, { "clear", "CLEAR", 0 },
}
local DELTA = {}
for _, a in ipairs(ADD) do DELTA[a[1]] = a[3] end

local function build_layout()
  rows, btns_timer, btns_watch = {}, {}, {}
  local common = {}
  if P then
    for i = 1, 3 do rows[i] = { x = 6, y = 6 + (i - 1) * 60, w = 228, h = 56 } end
    local bw = 72
    for i, a in ipairs(ADD) do
      local c, r = (i - 1) % 3, (i - 1) // 3
      btns_timer[#btns_timer + 1] = btn(6 + c * (bw + 6), 190 + r * 40, bw, 36, a[1], a[2])
    end
    btns_watch[1] = btn(6, 190, 228, 76, "lap", "LAP")
    local sw = 54   -- bottom row: four buttons
    common = { btn(6, 274, 228, 44, "startstop", "START"),
               btn(6, 324, sw, 34, "reset", "RESET"),
               btn(6 + (sw + 4), 324, sw, 34, "mode", "STOPW"),
               btn(6 + 2 * (sw + 4), 324, sw, 34, "clock", "CLOCK"),
               btn(6 + 3 * (sw + 4), 324, sw, 34, "quit", "QUIT") }
    note_x, note_y, diag_y = 6, 396, 380
    note_hit = { x = 0, y = 384, w = VW, h = 16 }
  else
    local rx, rw = VW - 8 - 184, 184
    for i = 1, 3 do rows[i] = { x = 8, y = 8 + (i - 1) * 76, w = rx - 16, h = 70 } end
    local bw = 56
    for i, a in ipairs(ADD) do
      local c, r = (i - 1) % 3, (i - 1) // 3
      btns_timer[#btns_timer + 1] = btn(rx + c * (bw + 8), 8 + r * 44, bw, 40, a[1], a[2])
    end
    btns_watch[1] = btn(rx, 8, rw, 84, "lap", "LAP")
    local hw = 88   -- bottom: two rows of two
    common = { btn(rx, 98, rw, 40, "startstop", "START"),
               btn(rx, 142, hw, 34, "reset", "RESET"),
               btn(rx + hw + 8, 142, hw, 34, "mode", "STOPW"),
               btn(rx, 180, hw, 32, "clock", "CLOCK"),
               btn(rx + hw + 8, 180, hw, 32, "quit", "QUIT") }
    note_x, note_y, diag_y = rx, VH - 6, VH - 18
    note_hit = { x = rx, y = VH - 20, w = rw, h = 20 }
  end
  for _, b in ipairs(common) do
    btns_timer[#btns_timer + 1] = b
    btns_watch[#btns_watch + 1] = b
  end
end

-- re-measure the canvas (it changes when the device is tilted) and rebuild the layout
local function setup_canvas()
  W, H = rawgfx.size()
  P = H > W
  K = math.min(W, H) / 240
  VW, VH = W / K, H / K
  build_layout()
end

------------------------------------------------------------------ drawing
local function draw_button(b, label, heavy)
  gfx.color(gfx.WHITE); gfx.fill_rect(b.x, b.y, b.w, b.h)
  gfx.color(gfx.BLACK); gfx.rect(b.x, b.y, b.w, b.h)
  if heavy then gfx.rect(b.x + 1, b.y + 1, b.w - 2, b.h - 2) end
  gfx.font(gfx.FONT_BOLD)
  gfx.text(b.x + (b.w - 8 * #label) // 2, b.y + b.h // 2 + 4, label)
end

local STATUS = { run = "RUN", pause = "PAUSE", done = "DONE", set = "" }

local function draw_row(i, r, t, now, selected)
  local inv = t.ringing
  if inv then
    gfx.color(gfx.BLACK); gfx.fill_rect(r.x, r.y, r.w, r.h)
    gfx.color(gfx.WHITE)
  else
    gfx.color(gfx.WHITE); gfx.fill_rect(r.x, r.y, r.w, r.h)
    gfx.color(gfx.BLACK)
    gfx.rect(r.x, r.y, r.w, r.h)
    if selected then
      gfx.rect(r.x + 1, r.y + 1, r.w - 2, r.h - 2)
      gfx.rect(r.x + 2, r.y + 2, r.w - 4, r.h - 4)
    end
  end
  local dh = r.h - 28
  local dt = math.max(3, dh // 9)
  gfx.font(gfx.FONT_BOLD)
  gfx.text(r.x + 9, r.y + 8 + dh // 2 + 4, tostring(i))
  if t.mode == "watch" then gfx.text(r.x + 6, r.y + 8 + dh // 2 + 20, "SW") end

  local sec = disp_sec(t, now)
  local str = fmt(sec)
  local avail = r.w - 28 - 46
  local n = 0
  for ch in str:gmatch(".") do if ch ~= ":" then n = n + 1 end end
  local colons = select(2, str:gsub(":", ""))
  local dw = math.min(math.floor(dh * 0.62), (avail - colons * COLON_W - (n + colons - 1) * GAP) // n)
  bigtime(str, r.x + 28, r.y + 8, dw, dh, dt)

  local st = STATUS[t.state]
  if t.mode == "timer" and t.state == "set" and t.left_ms > 0 then st = "SET" end
  gfx.font(gfx.FONT_BOLD)
  gfx.text(r.x + r.w - 46, r.y + 8 + 14, st)

  if t.mode == "watch" then
    if t.lap_n > 0 then   -- last lap: number, time at the lap, split since the previous one
      gfx.text(r.x + 28, r.y + 8 + dh + 16,
        string.format("L%d %s +%s", t.lap_n, fmt(t.lap_at_ms // 1000), fmt(t.lap_delta_ms // 1000)))
    end
  elseif t.state ~= "set" then   -- progress bar: full at start, empties as time runs out
    local bx, by, bw = r.x + 28, r.y + 8 + dh + 6, r.w - 28 - 10
    gfx.rect(bx, by, bw, 6)
    local frac = (t.total_ms > 0) and (sec * 1000 / t.total_ms) or 0
    local fw = math.floor((bw - 4) * clamp(frac, 0, 1))
    if fw > 0 then gfx.fill_rect(bx + 2, by + 2, fw, 2) end
  end
end

local function any_ringing()
  for _, t in ipairs(timers) do if t.ringing then return true end end
  return false
end

-- signature of everything on screen, so we only redraw when something visible changed
local function signature(now, sel, note)
  local parts = { tostring(sel), note or "" }
  for _, t in ipairs(timers) do
    parts[#parts + 1] = t.mode .. ":" .. t.state .. ":" .. disp_sec(t, now) .. ":" .. tostring(t.ringing)
      .. ":" .. t.total_ms .. ":" .. t.lap_n
  end
  return table.concat(parts, "|")
end

local draw_ms, draw_max, frame_n = 0, 0, 0

local function draw(now, sel, note)
  gfx.clear(gfx.WHITE)
  gfx.color(gfx.BLACK)
  for i, r in ipairs(rows) do draw_row(i, r, timers[i], now, i == sel) end
  local cur = timers[sel]
  for _, b in ipairs(cur.mode == "watch" and btns_watch or btns_timer) do
    if b.id == "startstop" then
      draw_button(b, cur.state == "run" and "PAUSE" or "START", true)
    elseif b.id == "mode" then
      draw_button(b, cur.mode == "watch" and "TIMER" or "STOPW")
    else
      draw_button(b, b.label)
    end
  end
  gfx.color(gfx.BLACK)
  gfx.font(rawgfx.FONT_SMALL or gfx.FONT_BOLD)
  if DIAG then gfx.text(note_x, diag_y, string.format("draw %dms max %d #%d", draw_ms, draw_max, frame_n)) end
  gfx.text(note_x, note_y, note or alert_note)
  gfx.present()
end

------------------------------------------------------------------ main loop
local function tap_target(x, y, list)
  for _, b in ipairs(list) do
    if hit(b, x, y) then return "btn", b end
  end
  for i, r in ipairs(rows) do
    if hit(r, x, y) then return "row", i end
  end
  if hit(note_hit, x, y) then return "test" end
end

local function any_running()
  for _, t in ipairs(timers) do if t.state == "run" then return true end end
  return false
end

-- Hand over to the built-in clock app. A successful launch replaces this app (no return).
-- Returns a short note if it could not.
local function open_clock()
  local apps = solaros.apps
  if not (apps and type(apps.launch) == "function") then return "no apps.launch" end
  if type(apps.find) == "function" then
    local okf, found = pcall(apps.find, CLOCK_APP)
    if okf and not found then return "no '" .. CLOCK_APP .. "' app" end
  end
  local ok, err = pcall(apps.launch, CLOCK_APP)
  if ok then return nil, true end
  return "clock: " .. short(err, 14)
end

local function main()
  setup_canvas()

  if not clock_ms() then
    gfx.clear(gfx.WHITE); gfx.color(gfx.BLACK); gfx.font(gfx.FONT_BOLD)
    gfx.text(12, 40, "no usable clock in solaros.time")
    gfx.present()
    return
  end

  local sel, note = 1, nil
  local quit_armed, clock_armed = false, false
  local now = clock_ms()
  local last_input = now
  local last_sig = nil
  local ring_next, ring_n = 0, 0

  local function redraw()
    now = clock_ms()
    local t0 = now
    draw(now, sel, note)
    local t1 = clock_ms()
    draw_ms = t1 - t0
    draw_max = math.max(draw_max, draw_ms)
    frame_n = frame_n + 1
    last_sig = signature(now, sel, note)
  end
  redraw()
  input.clear()

  while not solaros.should_exit() do
    now = clock_ms()
    -- how long to sleep: until the next visible change, the next alarm tick, or the idle quit
    local timeout = MAX_SLEEP_MS
    local running = false
    if any_ringing() then
      timeout = math.max(20, ring_next - now)
    else
      for _, t in ipairs(timers) do
        if t.state == "run" then
          running = true
          timeout = math.min(timeout, next_wait(t, now))
        end
      end
      if not running then timeout = math.min(timeout, math.max(0, IDLE_S * 1000 - (now - last_input))) end
      timeout = math.max(20, timeout)
    end

    local ev = input.read(math.floor(clamp(timeout, 20, MAX_SLEEP_MS)))
    now = clock_ms()

    -- the screen rotated: new layout, timers keep running. The event that came with it used the old layout.
    local cw, ch = rawgfx.size()
    if cw ~= W or ch ~= H then
      TS = 1
      setup_canvas()
      redraw()
      ev = nil
    end

    -- quit swipe: same rules as the QUIT button
    if is_quit(ev) then
      if any_running() and not quit_armed then
        quit_armed = true; note = "SWIPE again to stop all"
      else
        return
      end
    -- touch
    elseif ev and ev.type == "pointer" and ev.mode == input.MODE_ABSOLUTE
        and PRESS[string.lower(tostring(ev.action_name or ""))] then
      if ev.x > W or ev.y > H then TS = 2 end
      local x, y = ev.x / (K * TS), ev.y / (K * TS)
      if ev.x / TS >= EDGE then            -- a touch in the edge band is the start of a quit swipe
        last_input = now
        local was_armed, was_clock_armed = quit_armed, clock_armed
        quit_armed, clock_armed = false, false
        if any_ringing() then   -- first tap only silences
          for _, t in ipairs(timers) do t.ringing = false end
          note = "silenced"
        else
          local cur = timers[sel]
          local kind, what = tap_target(x, y, cur.mode == "watch" and btns_watch or btns_timer)
          if kind == "row" then
            sel = what; note = nil
          elseif kind == "test" then
            beep(true); note = nil
          elseif kind == "btn" then
            local id = what.id
            note = nil
            if DELTA[id] ~= nil and id ~= "clear" then adjust(cur, DELTA[id], now)
            elseif id == "clear" then clear(cur)
            elseif id == "startstop" then note = start_pause(cur, now)
            elseif id == "reset" then reset(cur)
            elseif id == "lap" then note = lap(cur, now)
            elseif id == "mode" then note = toggle_mode(cur)
            elseif id == "clock" then
              if any_running() and not was_clock_armed then
                clock_armed = true; note = "CLOCK again, stops all"
              else
                local msg, launched = open_clock()
                if launched then return end
                note = msg
              end
            elseif id == "quit" then
              if any_running() and not was_armed then
                quit_armed = true; note = "QUIT again to stop all"
              else
                return
              end
            end
          end
        end
      end
    end

    -- alarms (timers only)
    now = clock_ms()
    local fired = false
    for _, t in ipairs(timers) do
      if t.mode == "timer" and t.state == "run" and now >= t.end_ms then
        t.state, t.left_ms, t.ringing = "done", 0, true
        fired = true
      end
    end
    if fired then ring_next, ring_n = now, 0 end
    if any_ringing() and now >= ring_next then
      if ring_n % 7 < 3 then beep(ring_n % 7 == 0) end
      ring_n = ring_n + 1
      ring_next = now + RING_TICK_MS
      if ring_n > RING_MAX_TICKS then
        for _, t in ipairs(timers) do t.ringing = false end
        note = "alarm timed out"
      end
    end
    if any_ringing() then note = "TAP TO SILENCE" end

    -- idle quit (nothing running, nobody touching)
    local active = any_ringing()
    for _, t in ipairs(timers) do if t.state == "run" then active = true end end
    if not active and now - last_input > IDLE_S * 1000 then return end

    if signature(now, sel, note) ~= last_sig then redraw() end
  end
end

rawgfx.begin()
local okm, err = pcall(main)
if used_audio and solaros.audio and type(solaros.audio.off) == "function" then pcall(solaros.audio.off) end
rawgfx["end"]()
if not okm then error(err) end
