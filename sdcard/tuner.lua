-- Guitar / chromatic tuner for the Sticky. Portrait or landscape, touch (keys optional).
-- Run:  lua /tuner.lua
-- Pluck one string. AUTO shows the nearest note. Tap E2 A2 D3 G3 B3 E4 to tune to that string.
-- SENS- / SENS+ set how quiet a note can be before it is ignored. Swipe in from the left edge to quit.
-- Keys: 1-6 string, a = auto, + / - sensitivity, q or Esc quits.
-- Mic is on only while the app runs. Quits itself after 2 minutes with no touch and no note.
-- v1.5 (7 Dec): fewer wrong-octave reads on high E. v1.4 (6 Dec): band-pass filter (cuts rumble, hum and hiss), longer listen window, debug shows level hz conf. Mock tested only.
local solaros = require("solaros")
local gfx, input, storage = solaros.gfx, solaros.input, solaros.storage
local audio, dsp = solaros.audio, solaros.dsp

local CFG = "/tuner/cfg.txt"
local IDLE_MS, EDGE = 120000, 12
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }

local MIC_DB = nil        -- set a number (e.g. 20) to call audio.set_mic_gain at start. nil = leave alone.
local TARGET_RATE = 8000  -- analysis rate (Hz) after averaging down
local MIN_HZ, MAX_HZ = 60, 700
local THRESH, MIN_CONF = 0.15, 0.65
local DEBUG = true     -- top right: raw level, in-band level, detected Hz, confidence %
local HP_HZ, LP_HZ = 70, 900   -- band-pass: guitar fundamentals live between these
local dbg = ""
local HOLD_MS = 3000   -- keep the last reading on screen this long after the note fades
local AMP = 400           -- samples are scaled to +-AMP so dot products stay small
local MIN_RMS = 140       -- noise gate, applied after the SENS multiplier
local SENS = { 1, 2, 4, 8, 16, 32, 64, 128 }

local NAMES = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" }
local STRINGS = {
  { "E", 2, 82.4069 }, { "A", 2, 110.0 }, { "D", 3, 146.8324 },
  { "G", 3, 196.0 }, { "B", 3, 246.9417 }, { "E", 4, 329.6276 },
}
local LOG2 = math.log(2)

-- 5x7 pixel letters for the big note name
local GLYPH = {
  A = { "01110", "10001", "10001", "11111", "10001", "10001", "10001" },
  B = { "11110", "10001", "10001", "11110", "10001", "10001", "11110" },
  C = { "01111", "10000", "10000", "10000", "10000", "10000", "01111" },
  D = { "11110", "10001", "10001", "10001", "10001", "10001", "11110" },
  E = { "11111", "10000", "10000", "11110", "10000", "10000", "11111" },
  F = { "11111", "10000", "10000", "11110", "10000", "10000", "10000" },
  G = { "01111", "10000", "10000", "10111", "10001", "10001", "01111" },
  ["#"] = { "01010", "01010", "11111", "01010", "11111", "01010", "01010" },
}

------------------------------------------------------------------ state
local W, H = 240, 400
local btns = {}
local sens_i = 4            -- SENS[4] = 8x
local target = 0            -- 0 = AUTO, 1..6 = string
local reading = nil         -- { name, oct, cents, hz, far }
local status = "STARTING"
local level = 0
local want_quit = false
local last_sig = ""
local freqs = {}
local pending, pending_n = nil, 0
local last_seen = 0
local last_active = 0
local errors = 0

local function clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end
local function ms() return solaros.time.uptime_ms() end

------------------------------------------------------------------ settings
local function load_cfg()
  local ok, s = pcall(storage.read_file, CFG, 64)
  if not ok or type(s) ~= "string" then return end
  local a, b = s:match("(%d+)%s+(%d+)")
  a, b = tonumber(a), tonumber(b)
  if a and a >= 1 and a <= #SENS then sens_i = a end
  if b and b >= 0 and b <= #STRINGS then target = b end
end
local function save_cfg()
  pcall(storage.makedirs, "/tuner")
  pcall(storage.write_file, CFG, sens_i .. " " .. target .. "\n")
end

------------------------------------------------------------------ pitch

-- 2nd order Butterworth biquad (RBJ). kind "hp" or "lp". Returns a closure that filters in place.
local function biquad(kind, fc, fs)
  local w0 = 2 * math.pi * fc / fs
  local cw, sw = math.cos(w0), math.sin(w0)
  local alpha = sw / (2 * 0.70710678)
  local b0, b1, b2
  if kind == "hp" then
    b0, b1, b2 = (1 + cw) / 2, -(1 + cw), (1 + cw) / 2
  else
    b0, b1, b2 = (1 - cw) / 2, 1 - cw, (1 - cw) / 2
  end
  local a0, a1, a2 = 1 + alpha, -2 * cw, 1 - alpha
  b0, b1, b2, a1, a2 = b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0
  return function(t, n)
    local x1, x2, y1, y2 = 0, 0, 0, 0
    for i = 1, n do
      local x = t[i]
      local y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
      x2, x1, y2, y1 = x1, x, y1, y
      t[i] = y
    end
  end
end

-- Average the capture down to about TARGET_RATE, take out the DC offset, scale to +-AMP.
-- Returns packed int16 string, sample count, analysis rate, rms, peak (all measured before scaling).
local function prepare(pcm, ch, rate)
  local fac = math.max(1, rate // TARGET_RATE)
  local step = 2 * ch
  local nframes = #pcm // step
  local use = 0
  if ch == 2 then
    local s0, s1 = 0, 0
    for f = 0, nframes - 1, 4 do
      local a, b = string.unpack("<i2i2", pcm, 1 + f * 4)
      s0 = s0 + (a < 0 and -a or a)
      s1 = s1 + (b < 0 and -b or b)
    end
    if s1 > s0 then use = 1 end
  end
  local out, n = {}, 0
  local acc, cnt, pos = 0, 0, 1 + use * 2
  local unpack = string.unpack
  for _ = 1, nframes do
    acc = acc + unpack("<i2", pcm, pos)
    pos = pos + step
    cnt = cnt + 1
    if cnt == fac then n = n + 1; out[n] = acc / fac; acc, cnt = 0, 0 end
  end
  if n < 64 then return nil end
  local sum = 0
  for i = 1, n do sum = sum + out[i] end
  local mean = sum / n
  local sq, peak = 0, 0
  for i = 1, n do
    local v = out[i] - mean
    out[i] = v
    sq = sq + v * v
    if v < 0 then v = -v end
    if v > peak then peak = v end
  end
  local rms = math.sqrt(sq / n)
  if peak < 1 then return nil, 0, 0 end
  -- band-pass (high-pass twice, low-pass twice = 24 dB/oct), then drop the filter start-up samples
  local rate_a = rate / fac
  local hp, lp = biquad("hp", HP_HZ, rate_a), biquad("lp", LP_HZ, rate_a)
  hp(out, n); hp(out, n); lp(out, n); lp(out, n)
  local skip = math.min(96, n // 8)
  for i = 1, n - skip do out[i] = out[i + skip] end
  n = n - skip
  sq, peak = 0, 0
  for i = 1, n do
    local v = out[i]
    sq = sq + v * v
    if v < 0 then v = -v end
    if v > peak then peak = v end
  end
  local brms = math.sqrt(sq / n)
  if peak < 0.5 then return nil, 0, 0 end
  local k = AMP / peak
  local parts = {}
  local pack = string.pack
  local i = 1
  while i <= n do
    local j = math.min(n, i + 63)
    local vals = {}
    for q = i, j do vals[#vals + 1] = math.floor(out[q] * k + 0.5) end
    parts[#parts + 1] = pack("<" .. string.rep("i2", #vals), table.unpack(vals))
    i = j + 1
  end
  return table.concat(parts), n, rate / fac, rms, peak, brms
end

-- YIN on a fixed window; dsp.dot does the heavy sums natively.
local function yin(buf, n, fs)
  local maxlag = math.min(n // 2, math.floor(fs / MIN_HZ) + 1)
  local minlag = math.max(2, math.floor(fs / MAX_HZ))
  if maxlag <= minlag + 2 then return nil, 0 end
  local win = math.min(n - maxlag, 1900)
  local dot = dsp.dot
  local left = buf:sub(1, win * 2)
  local el = dot(left, left)
  local cm, cum = {}, 0
  for lag = 1, maxlag do
    local right = buf:sub(lag * 2 + 1, (lag + win) * 2)
    local d = el + dot(right, right) - 2 * dot(left, right)
    if d < 0 then d = 0 end
    cum = cum + d
    cm[lag] = (cum > 0) and (d * lag / cum) or 1.0
  end
  local cand
  local lag = minlag
  while lag <= maxlag do
    if cm[lag] < THRESH then
      while lag + 1 <= maxlag and cm[lag + 1] < cm[lag] do lag = lag + 1 end
      cand = lag
      break
    end
    lag = lag + 1
  end
  if not cand then
    cand = minlag
    for l = minlag + 1, maxlag do if cm[l] < cm[cand] then cand = l end end
    -- the deepest dip can be a whole multiple of the real period (330 Hz read as 110 Hz):
    -- prefer the first local dip that is nearly as deep
    local gm = cm[cand]
    for l = minlag + 1, cand - 1 do
      if cm[l] <= gm + 0.12 and cm[l] <= cm[l - 1] and cm[l] <= cm[l + 1] then cand = l; break end
    end
  end
  local conf = 1.0 - cm[cand]
  if conf <= 0 then return nil, 0 end
  local period = cand
  if cand > 1 and cand < maxlag then
    local a, b, c = cm[cand - 1], cm[cand], cm[cand + 1]
    local den = a - 2 * b + c
    if den ~= 0 then
      local off = 0.5 * (a - c) / den
      if off > -1 and off < 1 then period = cand + off end
    end
  end
  if period <= 0 then return nil, 0 end
  return fs / period, conf
end

local function nearest(f)
  local m = 69 + 12 * math.log(f / 440) / LOG2
  local mi = math.floor(m + 0.5)
  return NAMES[mi % 12 + 1], mi // 12 - 1, (m - mi) * 100
end

local function median3(t)
  local c = { table.unpack(t) }
  table.sort(c)
  return c[(#c + 1) // 2]
end

-- one listen cycle: capture, analyse, update reading/status/level
local CAP_FRAMES = 4096

-- nothing usable this cycle: keep the old reading for HOLD_MS, then blank it
local function nothing(st)
  freqs = {}; pending = nil
  if reading and ms() - last_seen <= HOLD_MS then return end
  reading = nil; status = st
end
local function cycle()
  local ok, pcm, fmt = pcall(audio.capture, CAP_FRAMES)
  if not ok then error("capture: " .. tostring(pcm), 0) end
  if type(fmt) ~= "table" then error("capture gave no format", 0) end
  local ch, rate = fmt.channels or 1, fmt.sample_rate or 0
  if (fmt.bits_per_sample or 16) ~= 16 then error("mic is " .. tostring(fmt.bits_per_sample) .. " bit", 0) end
  if ch < 1 or ch > 2 or rate <= 0 then error("odd format " .. tostring(ch) .. "ch " .. tostring(rate) .. "Hz", 0) end
  -- keep the capture inside 4096 frames at any rate
  local want = clamp((rate // TARGET_RATE) * 2048, 512, 4096)
  CAP_FRAMES = want
  local buf, n, fs, rawrms, peak, rms = prepare(pcm, ch, rate)
  local g = SENS[sens_i]
  if not buf then level = 0; nothing("LISTENING"); return end
  level = clamp(math.floor(rms * g * 100 / 5000), 0, 100)
  dbg = string.format("%d %d", math.floor(rawrms), math.floor(rms))
  if rms * g < MIN_RMS then
    nothing("TOO QUIET")
    return
  end
  local hz, conf = yin(buf, n, fs)
  dbg = string.format("%d %d %dHz %d%%", math.floor(rawrms), math.floor(rms), math.floor(hz or 0), math.floor((conf or 0) * 100))
  if not hz or conf < MIN_CONF then
    nothing("LISTENING")
    return
  end
  -- a new pitch must show up in two captures in a row before it replaces what is on screen
  -- (stops one-off octave jumps); small moves around the shown pitch are smoothed by a median
  local shown = reading and reading.hz
  local f
  if shown and math.abs(1200 * math.log(hz / shown) / LOG2) <= 100 then
    pending = nil
    freqs[#freqs + 1] = hz
    if #freqs > 3 then table.remove(freqs, 1) end
    f = median3(freqs)
  else
    if pending and math.abs(1200 * math.log(hz / pending) / LOG2) <= 50 then
      pending_n = pending_n + 1
    else
      pending, pending_n = hz, 1
    end
    if pending_n < 2 then return end
    freqs = { hz }; pending = nil; f = hz
  end
  last_seen = ms()
  last_active = ms()
  if target > 0 then
    local s = STRINGS[target]
    local c = 1200 * math.log(f / s[3]) / LOG2
    reading = { name = s[1], oct = s[2], cents = c, hz = f, far = math.abs(c) > 400 }
  else
    local name, oct, c = nearest(f)
    reading = { name = name, oct = oct, cents = c, hz = f }
  end
  status = ""
end

------------------------------------------------------------------ drawing
local function glyph(x, y, pat, sc)
  for r = 1, #pat do
    local line, c = pat[r], 1
    while c <= #line do
      if line:sub(c, c) == "1" then
        local s = c
        while c <= #line and line:sub(c, c) == "1" do c = c + 1 end
        gfx.fill_rect(x + (s - 1) * sc, y + (r - 1) * sc, (c - s) * sc, sc)
      else
        c = c + 1
      end
    end
  end
end

local function ctext(cx, y, s) gfx.text(cx - #s * 4, y, s) end

local function button(x, y, w, h, id, label, filled, idx)
  btns[#btns + 1] = { x = x, y = y, w = w, h = h, id = id, idx = idx }
  gfx.color(filled and gfx.BLACK or gfx.WHITE); gfx.fill_rect(x, y, w, h)
  gfx.color(gfx.BLACK); gfx.rect(x, y, w, h)
  gfx.color(filled and gfx.WHITE or gfx.BLACK)
  gfx.text(x + (w - #label * 8) // 2, y + h // 2 + 4, label)
  gfx.color(gfx.BLACK)
end

local function meter(y, cents)
  local left, right = 20, W - 20
  local span = right - left
  local center = (left + right) // 2
  local half = math.max(2, span // 20)
  gfx.color(gfx.LIGHT); gfx.fill_rect(center - half, y - 18, half * 2 + 1, 37)
  gfx.color(gfx.BLACK)
  gfx.line(left, y, right, y)
  for _, v in ipairs({ -50, -25, 0, 25, 50 }) do
    local x = left + (v + 50) * span // 100
    local t = (v == 0) and 14 or 8
    gfx.line(x, y - t, x, y + t)
  end
  if cents then
    local pos = left + math.floor((clamp(cents, -50, 50) + 50) * span / 100)
    gfx.fill_rect(pos - 2, y - 25, 5, 51)
    gfx.fill_circle(pos, y - 27, 5)
  end
  gfx.text(left - 12, y + 30, "-50")
  gfx.text(center - 4, y + 30, "0")
  gfx.text(right - 12, y + 30, "+50")
end

local function draw()
  btns = {}
  local portrait = H >= W
  gfx.clear(gfx.WHITE); gfx.color(gfx.BLACK); gfx.font(gfx.FONT_BOLD)
  gfx.text(6, 14, "TUNER " .. SENS[sens_i] .. "x")
  if DEBUG then gfx.text(W - 8 * #dbg - 6, 14, dbg) end
  -- signal bar
  gfx.rect(6, 20, W - 12, 8)
  if level > 0 then gfx.fill_rect(8, 22, math.max(1, (W - 16) * level // 100), 4) end

  local bigx, bigy, sc, infox, infoy
  if portrait then sc, bigy, infoy = 9, 38, 126 else sc, bigy, infoy = 7, 36, 54 end
  local cells = 5
  local name = reading and reading.name or nil
  if name and #name > 1 then cells = 11 end
  if portrait then bigx = (W - cells * sc) // 2 - 8 else bigx = 16 end

  if reading then
    glyph(bigx, bigy, GLYPH[name:sub(1, 1)], sc)
    if #name > 1 then gfx.color(gfx.DARK); glyph(bigx + 6 * sc, bigy, GLYPH["#"], sc); gfx.color(gfx.BLACK) end
    gfx.text(bigx + cells * sc + 6, bigy + 7 * sc, tostring(reading.oct))
  else
    local dw, dh = 22, 6
    local x = portrait and (W // 2 - dw - 6) or 16
    gfx.fill_rect(x, bigy + 3 * sc, dw, dh); gfx.fill_rect(x + dw + 12, bigy + 3 * sc, dw, dh)
  end

  local cx = portrait and (W // 2) or 250
  local hy = portrait and 126 or 46
  if reading then
    ctext(cx, hy, string.format("%.1f Hz", reading.hz))
    local c = reading.cents
    local dir = reading.far and (c < 0 and "WAY FLAT" or "WAY SHARP")
      or (math.abs(c) <= 5 and "IN TUNE" or (c < 0 and "TUNE UP" or "TUNE DOWN"))
    ctext(cx, hy + 20, string.format("%+.0f cents  %s", c, dir))
  else
    ctext(cx, hy, "--.- Hz")
    ctext(cx, hy + 20, status)
  end
  local info = (target > 0) and ("target " .. STRINGS[target][1] .. STRINGS[target][2] .. " " .. string.format("%.1f", STRINGS[target][3]) .. " Hz")
    or "AUTO: nearest note"
  ctext(cx, hy + 40, info)

  local my = portrait and 214 or 126
  meter(my, reading and clamp(reading.cents, -50, 50) or nil)

  -- strings row
  local sy = portrait and (H - 96) or (H - 74)
  local sh = portrait and 40 or 30
  local gap = 3
  local bw = (W - 8 - gap * 5) // 6
  for i, s in ipairs(STRINGS) do
    button(4 + (i - 1) * (bw + gap), sy, bw, sh, "string", s[1] .. s[2], target == i, i)
  end
  -- bottom row
  local by, bh = H - (portrait and 48 or 38), portrait and 44 or 34
  local w4 = (W - 8 - gap * 3) // 4
  button(4, by, w4, bh, "auto", "AUTO", target == 0)
  button(4 + (w4 + gap), by, w4, bh, "sdown", "SENS-")
  button(4 + 2 * (w4 + gap), by, w4, bh, "sup", "SENS+")
  button(4 + 3 * (w4 + gap), by, w4, bh, "quit", "QUIT")
  gfx.present()
end

-- redraw only when something a person would notice changed (e-ink refresh is slow and costs battery)
local function signature()
  local r = reading
  local parts = { status, sens_i, target, level // 10 }
  if DEBUG then parts[#parts + 1] = dbg end
  if r then
    parts[#parts + 1] = r.name .. r.oct
    parts[#parts + 1] = math.floor(r.cents / 2 + 0.5)
    parts[#parts + 1] = math.floor(r.hz * 2 + 0.5)
  end
  return table.concat(parts, "|")
end

local function refresh(force)
  local sig = signature()
  if force or sig ~= last_sig then last_sig = sig; draw() end
end

local function relayout()
  local w, h = gfx.size()
  if w ~= W or h ~= H then W, H = w, h; return true end
  return false
end

------------------------------------------------------------------ input
local function is_quit(ev)
  if not ev or ev.type ~= "gesture" then return false end
  local g = string.lower(tostring(ev.gesture_name or ""))
  local dir = string.lower(tostring(ev.direction_name or ""))
  return g:find("edge", 1, true) ~= nil and dir == "east"
end

local function act(b)
  last_active = ms()
  if b.id == "quit" then want_quit = true
  elseif b.id == "auto" then target = 0
  elseif b.id == "string" then target = (target == b.idx) and 0 or b.idx
  elseif b.id == "sdown" then sens_i = clamp(sens_i - 1, 1, #SENS)
  elseif b.id == "sup" then sens_i = clamp(sens_i + 1, 1, #SENS) end
  freqs = {}; pending = nil; reading = nil; status = "LISTENING"
end

local function handle_key(k)
  if not k then return end
  if k == 27 or k == 113 or k == 81 then want_quit = true
  elseif k >= 49 and k <= 54 then act({ id = "string", idx = k - 48 })
  elseif k == 97 or k == 65 or k == 48 then act({ id = "auto" })
  elseif k == 43 or k == 61 or k == 131 or k == 128 then act({ id = "sup" })
  elseif k == 45 or k == 130 or k == 129 then act({ id = "sdown" }) end
end

local function poll()
  for _ = 1, 8 do
    local ok, ev = pcall(input.read, 1)
    if not ok or not ev then break end
    if is_quit(ev) then want_quit = true; return end
    if ev.type == "pointer" and ev.mode == input.MODE_ABSOLUTE
        and PRESS[string.lower(tostring(ev.action_name or ""))] and ev.x >= EDGE then
      for i = #btns, 1, -1 do
        local b = btns[i]
        if ev.x >= b.x and ev.x < b.x + b.w and ev.y >= b.y and ev.y < b.y + b.h then act(b); break end
      end
    end
  end
  local okk, k = pcall(gfx.getch, 0)
  if okk then handle_key(k) end
end

------------------------------------------------------------------ main
local function main()
  if not audio or not audio.capture or not dsp or not dsp.dot then
    error("this firmware has no audio.capture or dsp.dot", 0)
  end
  W, H = gfx.size()
  load_cfg()
  if MIC_DB and audio.set_mic_gain then pcall(audio.set_mic_gain, MIC_DB) end
  last_active = ms()
  status = "LISTENING"
  refresh(true)
  while not solaros.should_exit() and not want_quit do
    local ok, err = pcall(cycle)
    if ok then
      errors = 0
    else
      errors = errors + 1
      reading = nil; status = "MIC: " .. tostring(err):sub(1, 22)
      if errors >= 5 then
        status = "MIC ERROR, QUIT"
        refresh(true)
        while not solaros.should_exit() and not want_quit do
          local _, ev = pcall(input.read, 500)
          if is_quit(ev) then break end
          pcall(poll)
        end
        break
      end
    end
    collectgarbage()
    if relayout() then refresh(true) end
    poll()
    if want_quit then break end
    refresh(false)
    if ms() - last_active > IDLE_MS then break end
  end
  save_cfg()
end

gfx.begin()
local ok, err = pcall(main)
pcall(audio and audio.off or function() end)
gfx["end"]()
if not ok then error(err) end
