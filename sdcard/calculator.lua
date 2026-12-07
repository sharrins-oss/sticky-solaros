-- Touch calculator for SolarOS. Portrait or landscape.
-- Run:  lua /calculator.lua
--
-- Keys:  0-9 .   + - * /   =   C (clear all)   DEL (backspace)   % (percent)
--        +/- (sign)   sqrt   x^2   1/x   QUIT
-- Bluetooth keyboard works too: digits . + - * / (x also multiplies), = or Enter, Backspace,
-- c or Esc clears, % , n = +/-, r = sqrt, ^ = x^2, i = 1/x, q = quit.
-- Behaviour like a pocket calculator: 2 + 3 * 4 = gives 20 (left to right),
-- = again repeats the last operation (2 + 3 = = gives 8), 200 + 10 % gives 220.
-- The pending operator key is shown inverted. Top line shows the last sum.
-- Up to 9 digits typed. Big or tiny results show as 1.2346E12 style.
--
-- v2 (2 Dec): swipe in from the left edge to quit, and the keys are re-laid out when the device
-- rotates (the sum in progress is kept). UNTESTED on the device.
--
-- E-ink friendly: only the display box (and the operator keys when the pending
-- operator changes) are redrawn on a press. Between presses it waits in gfx.getch in 250 ms
-- slices (needed to see the keyboard). No Wi-Fi. Quits itself after 5 minutes with no input.
local solaros = require("solaros")
local rawgfx, input = solaros.gfx, solaros.input

local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }
local IDLE_S = 300
local MAXD = 9        -- digits you can type
local MAXSLOTS = 10   -- glyph slots on the display (digits, minus, E)
local GAP = 4

------------------------------------------------------------------ scaling (same scheme as timer/power)
local K, P, W, H, TS = 1, false, 400, 240, 1
local VW, VH = 400, 240   -- virtual canvas: short side is always 240 units
local function s(v) return math.floor(v * K) end
local gfx = setmetatable({
  fill_rect = function(x, y, w, h) rawgfx.fill_rect(s(x), s(y), math.max(1, s(w)), math.max(1, s(h))) end,
  rect = function(x, y, w, h) rawgfx.rect(s(x), s(y), math.max(1, s(w)), math.max(1, s(h))) end,
  text = function(x, y, t) rawgfx.text(s(x), s(y), t) end,
  line = function(x0, y0, x1, y1) rawgfx.line(s(x0), s(y0), s(x1), s(y1)) end,
}, { __index = rawgfx })

------------------------------------------------------------------ calculator logic
local function slots(str) return #(str:gsub("%.", "")) end

local function expfmt(v)
  local out
  for prec = 4, 0, -1 do
    local m, e = string.format("%." .. prec .. "e", v):match("^(-?[%d%.]+)e([+-]%d+)$")
    if m:find(".", 1, true) then
      m = (m:gsub("0+$", ""))
      m = (m:gsub("%.$", ""))
    end
    local en = tonumber(e)
    local es = (en < 0) and ("-" .. -en) or tostring(en)
    out = m .. "E" .. es
    if slots(out) <= MAXSLOTS then return out end
  end
  return out
end

-- number -> display string (at most MAXSLOTS glyphs, point not counted)
local function fmt(v)
  if v == 0 then return "0" end
  local a = math.abs(v)
  if a >= 1e10 or a < 1e-8 then return expfmt(v) end
  local ip = (a >= 1) and #string.format("%d", math.floor(a)) or 0
  local dec = math.max(0, math.min(8, MAXD - math.max(ip, 1)))
  local str = string.format("%." .. dec .. "f", v)
  if str:find(".", 1, true) then
    str = (str:gsub("0+$", ""))
    str = (str:gsub("%.$", ""))
  end
  if slots(str) > MAXSLOTS then return expfmt(v) end
  if str == "-0" then return "0" end
  return str
end

local function apply(op, a, b)
  if op == "+" then return a + b
  elseif op == "-" then return a - b
  elseif op == "*" then return a * b
  elseif op == "/" then
    if b == 0 then return nil, "divide by zero" end
    return a / b
  end
end

local UNARY = {
  sqrt = function(v) if v < 0 then return nil, "sqrt of negative" end return math.sqrt(v) end,
  sq = function(v) return v * v end,
  inv = function(v) if v == 0 then return nil, "divide by zero" end return 1 / v end,
}
local UNAME = { sqrt = "sqrt", sq = "sq", inv = "1/" }

-- state:  acc/op = pending sum, entry = text on the display, val = full precision value when the
-- display shows a result (nil while typing), fresh = next digit starts a new number
local st = {}
local function reset()
  st.acc, st.op, st.entry, st.fresh, st.val = nil, nil, "0", true, nil
  st.err, st.note, st.hist = nil, nil, ""
  st.last_op, st.last_rhs = nil, nil
end
reset()

local function curval()
  if st.val ~= nil then return st.val end
  return (tonumber(st.entry) or 0) * 1.0
end

local function seterr(msg)
  st.err, st.note = msg, msg
  st.acc, st.op, st.val, st.fresh, st.entry = nil, nil, nil, true, "0"
end

local function setresult(v, msg)
  if v == nil then seterr(msg or "error"); return false end
  if v ~= v or v == math.huge or v == -math.huge then seterr("overflow"); return false end
  st.val, st.entry, st.fresh = v, fmt(v), true
  return true
end

local function begin_number()   -- called when a digit or point starts a number
  if st.fresh then
    if st.op == nil then st.acc, st.hist, st.last_op = nil, "", nil end   -- new sum after =
    st.entry, st.val, st.fresh = "0", nil, false
  end
end

local function digit(d)
  begin_number()
  local digs = select(2, st.entry:gsub("%d", ""))
  if st.entry == "0" then st.entry = d
  elseif st.entry == "-0" then st.entry = "-" .. d
  elseif digs < MAXD then st.entry = st.entry .. d end
end

local function dot()
  begin_number()
  if st.entry:find(".", 1, true) then return end
  local digs = select(2, st.entry:gsub("%d", ""))
  if digs < MAXD then st.entry = st.entry .. "." end
end

local function del()
  if st.fresh then return end
  st.entry = st.entry:sub(1, -2)
  if st.entry == "" or st.entry == "-" then st.entry = "0" end
end

local function do_op(o)
  local cur = curval()
  if st.op and not st.fresh then   -- chain: 2 + 3 * -> 5 *
    local r, e = apply(st.op, st.acc, cur)
    if r == nil then seterr(e); return end
    if r ~= r or r == math.huge or r == -math.huge then seterr("overflow"); return end
    st.acc = r
  elseif not st.op then
    st.acc = cur
  end                              -- else: operator pressed twice, just swap it
  st.op, st.fresh = o, true
  st.val, st.entry = st.acc, fmt(st.acc)
  st.hist = fmt(st.acc) .. " " .. o
end

local function equals()
  if st.op then
    local rhs = curval()
    local r, e = apply(st.op, st.acc, rhs)
    st.hist = fmt(st.acc) .. " " .. st.op .. " " .. fmt(rhs) .. " ="
    local lop = st.op
    st.op, st.acc = nil, nil
    if setresult(r, e) then st.last_op, st.last_rhs = lop, rhs end
  elseif st.last_op then           -- repeat last operation
    local cur = curval()
    local r, e = apply(st.last_op, cur, st.last_rhs)
    st.hist = fmt(cur) .. " " .. st.last_op .. " " .. fmt(st.last_rhs) .. " ="
    setresult(r, e)
  else
    setresult(curval())
  end
end

local function percent()
  local cur = curval()
  local r
  if st.op and st.acc then r = st.acc * cur / 100 else r = cur / 100 end
  st.hist = fmt(cur) .. " %"
  setresult(r)
end

local function negate()
  if st.val ~= nil then setresult(-st.val); return end
  if st.entry:sub(1, 1) == "-" then st.entry = st.entry:sub(2) else st.entry = "-" .. st.entry end
  st.fresh = false   -- so +/- first, then digits, gives a negative number
end

local function unary(id)
  local cur = curval()
  local r, e = UNARY[id](cur)
  st.hist = UNAME[id] .. "(" .. fmt(cur) .. ")"
  setresult(r, e)
end

local function press(id)
  st.note = nil
  if st.err and id ~= "C" then
    if not (id:match("^%d$") or id == ".") then return end
    reset()
  end
  if id:match("^%d$") then digit(id)
  elseif id == "." then dot()
  elseif id == "+" or id == "-" or id == "*" or id == "/" then do_op(id)
  elseif id == "=" then equals()
  elseif id == "C" then reset()
  elseif id == "DEL" then del()
  elseif id == "pct" then percent()
  elseif id == "neg" then negate()
  elseif UNARY[id] then unary(id)
  end
end

local TESTHOOK = rawget(_ENV, "CALC_TEST")
if TESTHOOK then return { st = st, press = press, fmt = fmt, reset = reset } end

------------------------------------------------------------------ seven segment glyphs
local SEG = {
  ["0"] = "abcdef", ["1"] = "bc", ["2"] = "abged", ["3"] = "abgcd", ["4"] = "fgbc",
  ["5"] = "afgcd", ["6"] = "afgedc", ["7"] = "abc", ["8"] = "abcdefg", ["9"] = "abcdfg",
  ["-"] = "g", ["E"] = "afged", ["r"] = "ge", ["o"] = "gecd", ["C"] = "afed",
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

-- right aligned big text; "." is a small square sitting after the previous digit
local function bigtext(str, right, y, dw, dh, t, pw)
  local width = 0
  for ch in str:gmatch(".") do width = width + (ch == "." and pw or dw) + GAP end
  width = width - GAP
  local x = right - width
  for ch in str:gmatch(".") do
    if ch == "." then
      gfx.fill_rect(x + (pw - t) // 2, y + dh - t, t, t)
      x = x + pw + GAP
    else
      glyph(ch, x, y, dw, dh, t)
      x = x + dw + GAP
    end
  end
end

------------------------------------------------------------------ layout
local GRID_P = {
  { "quit", "sqrt", "sq", "inv" },
  { "C", "DEL", "pct", "/" },
  { "7", "8", "9", "*" },
  { "4", "5", "6", "-" },
  { "1", "2", "3", "+" },
  { "neg", "0", ".", "=" },
}
local GRID_L = {
  { "7", "8", "9", "/", "C", "DEL" },
  { "4", "5", "6", "*", "pct", "sqrt" },
  { "1", "2", "3", "-", "neg", "sq" },
  { "0", ".", "=", "+", "inv", "quit" },
}
local HEAVY = { ["+"] = true, ["-"] = true, ["*"] = true, ["/"] = true, ["="] = true }
local OPS = { "/", "*", "-", "+" }
local TEXTLABEL = { pct = "%", neg = "+/-", sq = "x^2", inv = "1/x", quit = "QUIT" }

local keys, byid, disp = {}, {}, {}

local function build_layout()
  keys, byid = {}, {}
  local grid, ys, hs, cols
  local gap, mx = 4, 6
  if P then
    grid, cols = GRID_P, 4
    disp = { x = 6, y = 2, w = VW - 12, h = 86, hist = 14, dig = 24, dh = 40, note = 78 }
    ys = { 94, 134, 187, 240, 293, 346 }
    hs = { 36, 49, 49, 49, 49, 49 }
  else
    grid, cols = GRID_L, 6
    disp = { x = 6, y = 2, w = VW - 12, h = 60, hist = 11, dig = 14, dh = 32, note = 56 }
    ys = { 66, 109, 152, 195 }
    hs = { 39, 39, 39, 39 }
  end
  local kw = (VW - 2 * mx - (cols - 1) * gap) // cols
  local x0 = (VW - (cols * kw + (cols - 1) * gap)) // 2
  for r, row in ipairs(grid) do
    for c, id in ipairs(row) do
      local k = { id = id, x = x0 + (c - 1) * (kw + gap), y = ys[r], w = kw, h = hs[r], heavy = HEAVY[id] }
      keys[#keys + 1] = k
      byid[id] = k
    end
  end
end

-- re-measure the canvas (it changes when the device is tilted) and rebuild the key layout
local function setup_canvas()
  W, H = rawgfx.size()
  P = H > W
  K = math.min(W, H) / 240
  VW, VH = W / K, H / K
  build_layout()
end

local function key_at(x, y)
  for _, k in ipairs(keys) do
    if x >= k.x - 2 and x < k.x + k.w + 2 and y >= k.y - 2 and y < k.y + k.h + 2 then return k.id end
  end
end

------------------------------------------------------------------ drawing
local function thick_line(x0, y0, x1, y1, horizontal)
  gfx.line(x0, y0, x1, y1)
  if horizontal then gfx.line(x0, y0 + 1, x1, y1 + 1) else gfx.line(x0 + 1, y0, x1 + 1, y1) end
end

local function draw_label(k)   -- colour is already set to the foreground
  local id = k.id
  local cx, cy = k.x + k.w // 2, k.y + k.h // 2
  if id:match("^%d$") or id == "C" then
    local gh = math.min(k.h - 16, 26)
    local gw = gh * 5 // 8
    glyph(id, cx - gw // 2, cy - gh // 2, gw, gh, math.max(2, gh // 8))
    return
  end
  if id == "." then
    local gh = math.min(k.h - 16, 26)
    gfx.fill_rect(cx - 2, cy + gh // 2 - 4, 5, 5)
    return
  end
  local txt = TEXTLABEL[id]
  if txt then
    gfx.font(gfx.FONT_BOLD)
    gfx.text(cx - 4 * #txt, cy + 4, txt)
    return
  end
  local r = math.min(k.h // 5, 9)
  local t = math.max(2, r // 3)
  if id == "+" then
    gfx.fill_rect(cx - r, cy - t // 2, 2 * r, t)
    gfx.fill_rect(cx - t // 2, cy - r, t, 2 * r)
  elseif id == "-" then
    gfx.fill_rect(cx - r, cy - t // 2, 2 * r, t)
  elseif id == "*" then
    thick_line(cx - r, cy - r, cx + r, cy + r)
    thick_line(cx - r, cy + r, cx + r, cy - r)
  elseif id == "/" then
    gfx.fill_rect(cx - r, cy - t // 2, 2 * r, t)
    gfx.fill_rect(cx - t // 2, cy - r, t, t)
    gfx.fill_rect(cx - t // 2, cy + r - t, t, t)
  elseif id == "=" then
    gfx.fill_rect(cx - r, cy - t - 2, 2 * r, t)
    gfx.fill_rect(cx - r, cy + 2, 2 * r, t)
  elseif id == "sqrt" then
    thick_line(cx - r, cy + 1, cx - r + 3, cy + r)
    thick_line(cx - r + 3, cy + r, cx - 1, cy - r)
    thick_line(cx - 1, cy - r, cx + r, cy - r, true)
  elseif id == "DEL" then
    thick_line(cx - r - 3, cy, cx + r + 3, cy, true)
    thick_line(cx - r - 3, cy, cx - r + 4, cy - 7)
    thick_line(cx - r - 3, cy, cx - r + 4, cy + 7)
  end
end

local function draw_key(k, inv)
  local bg, fg = gfx.WHITE, gfx.BLACK
  if inv then bg, fg = gfx.BLACK, gfx.WHITE end
  gfx.color(bg); gfx.fill_rect(k.x, k.y, k.w, k.h)
  gfx.color(gfx.BLACK); gfx.rect(k.x, k.y, k.w, k.h)
  if k.heavy then gfx.rect(k.x + 1, k.y + 1, k.w - 2, k.h - 2) end
  gfx.color(fg)
  draw_label(k)
end

local function draw_display()
  local d = disp
  gfx.color(gfx.WHITE); gfx.fill_rect(d.x, d.y, d.w, d.h)
  gfx.color(gfx.BLACK); gfx.rect(d.x, d.y, d.w, d.h); gfx.rect(d.x + 1, d.y + 1, d.w - 2, d.h - 2)
  gfx.font(rawgfx.FONT_SMALL or gfx.FONT_BOLD)
  local maxc = (d.w - 16) // 8
  if st.hist ~= "" then
    local h = st.hist
    if #h > maxc then h = h:sub(-maxc) end
    gfx.text(d.x + 8, d.y + d.hist, h)
  end
  local str = st.err and "Error" or st.entry
  local dh = d.dh
  local t = math.max(3, dh // 9)
  local pw = t + 2
  local dw = (d.w - 20 - pw - GAP) // MAXSLOTS - GAP
  dw = math.min(dw, dh * 6 // 10)
  bigtext(str, d.x + d.w - 10, d.y + d.dig, dw, dh, t, pw)
  if st.note then gfx.text(d.x + 8, d.y + d.note, st.note) end
end

local last_sig, last_op

local function display_sig()
  return (st.err and "E" or "") .. st.entry .. "|" .. st.hist .. "|" .. (st.note or "")
end

local function draw_all()
  gfx.clear(gfx.WHITE)
  draw_display()
  for _, k in ipairs(keys) do draw_key(k, k.id == "=" or (st.op ~= nil and k.id == st.op)) end
  gfx.present()
  last_sig, last_op = display_sig(), st.op
end

local function refresh()
  local changed = false
  local sig = display_sig()
  if sig ~= last_sig then draw_display(); last_sig = sig; changed = true end
  if st.op ~= last_op then
    for _, o in ipairs(OPS) do draw_key(byid[o], st.op == o) end
    last_op = st.op
    changed = true
  end
  if changed then gfx.present() end
end

------------------------------------------------------------------ main loop
local function now_ms()
  local f = solaros.time and solaros.time.uptime_ms
  if type(f) == "function" then
    local ok, v = pcall(f)
    if ok and type(v) == "number" then return v end
  end
end

-- Quit swipe: in from the left edge (field names verified on the device in weather.lua)
local want_quit = false
local function is_quit(ev)
  if not ev or ev.type ~= "gesture" then return false end
  local gname = string.lower(tostring(ev.gesture_name or ev.name or ""))
  local dir = string.lower(tostring(ev.direction_name or ev.direction or ""))
  return gname:find("edge", 1, true) ~= nil and dir == "east"
end

-- Keyboard: gfx.getch returns a plain ASCII number (verified on the device with keyprobe, same as crossword).
local KEYMAP = {
  [43] = "+", [45] = "-", [42] = "*", [120] = "*", [88] = "*", [47] = "/", [61] = "=", [10] = "=", [13] = "=",
  [46] = ".", [44] = ".", [8] = "DEL", [127] = "DEL", [99] = "C", [67] = "C", [27] = "C", [37] = "pct",
  [110] = "neg", [78] = "neg", [114] = "sqrt", [82] = "sqrt", [94] = "sq", [105] = "inv", [73] = "inv",
  [113] = "quit", [81] = "quit",
}
local function key_id(code)
  if code >= 48 and code <= 57 then return string.char(code) end
  return KEYMAP[code]
end

local has_getch = type(rawgfx.getch) == "function"

-- one wait for either a key or a tap. Returns "key", id  or  "tap", id  or "quit"  or nil (nothing happened).
-- getch blocks up to 250 ms, then touch is checked, so a tap can wait a quarter of a second at most.
local function wait_event()
  if has_getch then
    local ok, v = pcall(rawgfx.getch, 250)
    if ok then
      if type(v) == "number" and v > 0 then return "key", key_id(v) end
    else
      has_getch = false
    end
  end
  local ev = input.read(has_getch and 0 or 250)
  if is_quit(ev) then return "quit" end
  if ev and ev.type == "pointer" and ev.mode == input.MODE_ABSOLUTE
      and PRESS[string.lower(tostring(ev.action_name or ""))] then
    if ev.x > W or ev.y > H then TS = 2 end
    return "tap", key_at(ev.x / (K * TS), ev.y / (K * TS))
  end
end

local function main()
  setup_canvas()
  draw_all()
  input.clear()
  local last_input = now_ms()

  while not solaros.should_exit() and not want_quit do
    local kind, id = wait_event()
    local now = now_ms()
    if kind == "quit" then return end
    -- screen rotated: new layout, same sum. The tap that arrives with it (if any) used the old layout, so drop it.
    local cw, ch = rawgfx.size()
    if cw ~= W or ch ~= H then
      TS = 1
      setup_canvas()
      draw_all()
      kind = nil
    end
    if kind then
      last_input = now or last_input
      if id == "quit" then return end
      if id then press(id); refresh() end
    end
    if now and last_input and now - last_input > IDLE_S * 1000 then return end
  end
end

rawgfx.begin()
local okm, err = pcall(main)
rawgfx["end"]()
if not okm then error(err) end
