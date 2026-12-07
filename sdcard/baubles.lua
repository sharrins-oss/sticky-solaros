-- Baubles (bubble shooter) for SolarOS. Run:  lua /baubles.lua
-- v1 (5 Dec). Mock tested only, UNTESTED on the device.
-- Tap the board to aim, < and > to nudge, FIRE. Three or more matching and touching pop,
-- and anything left hanging falls. The ceiling drops every few shots. Cross the dashed line and it is over.
-- Tap the NEXT bauble to swap it with the loaded one. While a shot moves, FIRE becomes SKIP.
-- Keys: left/right = nudge, space/up/enter = fire, s = swap, q or Esc = menu
-- (then r = restart, n = next, p = previous, f = fall on/off, q = save and quit, Esc = back).
-- Swipe in from the left edge to quit. The game is saved and resumes next time.
local solaros = require("solaros")
local gfx, input, storage = solaros.gfx, solaros.input, solaros.storage

local DIR, SAVE = "/baubles", "/baubles/save.txt"
local ROWS, ROWH, TOPY = 14, 21, 46            -- hex grid, in board units
local LX, LY, LINE = 120, 327, 290             -- launcher, danger line
local DROP_EVERY = 6                           -- shots between ceiling drops
local JUMP, FALL, FRAME_MS = 42, 40, 60        -- shot jump, fall step, pause per frame
local MIN_A, MAX_A = 10, 170
local IDLE_SLOW, QUIT_AFTER = 45000, 300000
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }

-- 1 solid, 2 hollow, 3 bullseye, 4 striped, 5 cross. Even rows hold 10, odd rows 9.
local LEVELS = {
  { "Warm up",  "1122331122", "112233112", "3311223311", "331122331" },
  { "Stripes",  "1111122222", "333333333", "2222211111", "111222333" },
  { "Pillars",  "11..22..33", "11.22.33.", "11..22..33", "44.44.44.", "22..33..11", "22.33.11." },
  { "Vee",      "1234123412", "123412341", ".22334411.", "..23341..", "...4411...", "....22..." },
  { "Chandelier", "4444444444", "...111...", "...2222...", "..33.33..", ".44....11.", ".2.....3." },
  { "Mixed",    "1122334411", "223344112", "3344112233", "441122334", "1.3.2.4.1." },
  { "Diamonds", "5155255355", "115223533", "5155255355", "444555111", "5455155255" },
  { "Curtains", "123..51234", "123..5123", "234..12345", "234..1234", "345..23451", "345..2345" },
  { "Anchor",   "5555555555", "....3....", "...1221...", "..1.4.1..", "..2.44.2..", ".33.5.33.", "..225522.." },
  { "Full house", "1122334411", "223344112", "4411223344", "112233441", "3.1.4.2.3." },
}

------------------------------------------------------------------ game logic
local G
local anim = true

local function now() return math.floor(solaros.time.uptime_ms()) end
local function width(r) return 10 - r % 2 end
local function idx(r, c) return r * 10 + c + 1 end
local function rc(i) return (i - 1) // 10, (i - 1) % 10 end
local function cx(r, c) return 12 + c * 24 + (r % 2) * 12 end
local function cy(r) return TOPY + (r + G.drop) * ROWH end

local function neighbours(i)
  local r, c = rc(i)
  local out = {}
  local function add(rr, cc)
    if rr >= 0 and rr < ROWS and cc >= 0 and cc < width(rr) then out[#out + 1] = idx(rr, cc) end
  end
  local a = r % 2 == 0 and c - 1 or c
  add(r, c - 1) add(r, c + 1) add(r - 1, a) add(r - 1, a + 1) add(r + 1, a) add(r + 1, a + 1)
  return out
end

local function count()
  local n = 0
  for i = 1, ROWS * 10 do if G.board[i] > 0 then n = n + 1 end end
  return n
end

local function pick()
  local have, list = {}, {}
  for i = 1, ROWS * 10 do
    local v = G.board[i]
    if v > 0 and not have[v] then have[v] = true list[#list + 1] = v end
  end
  if #list == 0 then return 1, have end
  return list[math.random(#list)], have
end

local function reload()                         -- never hold a kind that has gone
  local _, have = pick()
  if not have[G.cur] then G.cur = pick() end
  if not have[G.nxt] then G.nxt = pick() end
end

local function load_level(n, score)
  local L = LEVELS[n]
  G = { level = n, shots = 0, drop = 0, score = score or 0, start = score or 0,
    best = G and G.best or 0, angle = 90, board = {}, state = 0, cur = 0, nxt = 0 }
  for r = 0, ROWS - 1 do
    local row = L[r + 2] or ""
    for c = 0, 9 do
      local v = c < width(r) and math.tointeger(tonumber(row:sub(c + 1, c + 1))) or 0
      G.board[idx(r, c)] = v
    end
  end
  reload()
end

local function direction(a)
  local rad = a * math.pi / 180
  return math.cos(rad), -math.sin(rad)
end

local function touching(x, y)
  for i = 1, ROWS * 10 do
    if G.board[i] > 0 then
      local r, c = rc(i)
      local dx, dy = x - cx(r, c), y - cy(r)
      if dx * dx + dy * dy < 400 then return true end
    end
  end
  return false
end

-- fly from the launcher; returns the points visited and the number of wall bounces at each
local function flight(a, step)
  local dx, dy = direction(a)
  local x, y, bounces = LX, LY, 0
  local ceil = TOPY + G.drop * ROWH
  local pts = {}
  for _ = 1, 600 do
    x, y = x + dx * step, y + dy * step
    if x < 12 then x, dx, bounces = 24 - x, -dx, bounces + 1
    elseif x > 228 then x, dx, bounces = 456 - x, -dx, bounces + 1 end
    if y < ceil then y = ceil end
    pts[#pts + 1] = { x, y, bounces }
    if y <= ceil or touching(x, y) then break end
  end
  return pts
end

local function landing(x, y)
  local best, bd
  for r = 0, ROWS - 1 do
    for c = 0, width(r) - 1 do
      local i = idx(r, c)
      if G.board[i] == 0 then
        local ok = r == 0
        if not ok then
          for _, j in ipairs(neighbours(i)) do if G.board[j] > 0 then ok = true break end end
        end
        if ok then
          local d = (x - cx(r, c)) ^ 2 + (y - cy(r)) ^ 2
          if not bd or d < bd then best, bd = i, d end
        end
      end
    end
  end
  return best
end

local function flood(starts, same)
  local seen, list = {}, {}
  for _, i in ipairs(starts) do seen[i] = true list[#list + 1] = i end
  local k = 1
  while k <= #list do
    for _, j in ipairs(neighbours(list[k])) do
      if not seen[j] and G.board[j] > 0 and (not same or G.board[j] == same) then
        seen[j] = true
        list[#list + 1] = j
      end
    end
    k = k + 1
  end
  return seen, list
end

local function lowest()
  local low = -1
  for i = 1, ROWS * 10 do if G.board[i] > 0 then low = math.max(low, (rc(i)) + G.drop) end end
  return low
end

-- resolve a whole shot at once; the returned record is only used for drawing
local function shoot()
  if G.state ~= 0 then return end
  local path = flight(G.angle, 3)
  local last = path[#path]
  local at = landing(last[1], last[2])
  if not at then G.state = 2 return end
  local kind = G.cur
  local shot = { path = path, kind = kind, at = at, popped = {}, fallen = {} }
  G.board[at] = kind
  shot.before = {}
  for i = 1, ROWS * 10 do shot.before[i] = G.board[i] end
  shot.drop = G.drop
  G.shots = G.shots + 1
  local _, group = flood({ at }, kind)
  if #group >= 3 then
    for _, i in ipairs(group) do
      local r, c = rc(i)
      shot.popped[#shot.popped + 1] = { cx(r, c), cy(r), i }
      G.board[i] = 0
    end
    local roots = {}
    for c = 0, 9 do if G.board[idx(0, c)] > 0 then roots[#roots + 1] = idx(0, c) end end
    local held = flood(roots)
    for i = 1, ROWS * 10 do
      if G.board[i] > 0 and not held[i] then
        local r, c = rc(i)
        shot.fallen[#shot.fallen + 1] = { cx(r, c), cy(r), G.board[i], i }
        G.board[i] = 0
      end
    end
    G.score = G.score + 10 * #shot.popped + 20 * #shot.fallen
  end
  G.cur, G.nxt = G.nxt, pick()
  if count() == 0 then
    G.state = 1
    G.score = G.score + 100
  else
    reload()
    if G.shots % DROP_EVERY == 0 then G.drop = G.drop + 1 end
    if lowest() > 11 then G.state = 2 end
  end
  G.best = math.max(G.best, G.score)
  return shot
end

local function nudge(d) G.angle = math.max(MIN_A, math.min(MAX_A, G.angle + d)) end

local function aim_at(x, y)
  if y > LY - 14 then return end
  G.angle = math.max(MIN_A, math.min(MAX_A, math.atan(LY - y, x - LX) * 180 / math.pi))
end

------------------------------------------------------------------ save
local function save()
  local cells = {}
  for i = 1, ROWS * 10 do cells[i] = tostring(G.board[i]) end
  local s = string.format("v1 %d %d %d %d %d %d %d %d %d %d %d %s", G.level, G.shots, G.drop, G.score,
    G.start, G.best, G.cur, G.nxt, math.floor(G.angle * 10 + 0.5), G.state, anim and 1 or 0, table.concat(cells))
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, SAVE, s)
end

local function load()
  local ok, s = pcall(storage.read_file, SAVE, 1024)
  if not ok or type(s) ~= "string" or s:sub(1, 3) ~= "v1 " then return false end
  local v = {}
  for w in s:sub(4):gmatch("%d+") do v[#v + 1] = w end
  local cells = v[12]
  if not cells or #cells ~= ROWS * 10 then return false end
  for i = 1, 11 do v[i] = math.tointeger(tonumber(v[i])) if not v[i] then return false end end
  if not LEVELS[v[1]] then return false end
  load_level(v[1], v[5])
  G.shots, G.drop, G.score, G.best = v[2], v[3], v[4], v[6]
  G.cur, G.nxt = math.max(1, math.min(5, v[7])), math.max(1, math.min(5, v[8]))
  G.angle, G.state = math.max(MIN_A, math.min(MAX_A, v[9] / 10)), v[10]
  anim = v[11] == 1
  for i = 1, ROWS * 10 do
    local n = math.tointeger(tonumber(cells:sub(i, i))) or 0
    G.board[i] = n <= 5 and n or 0
  end
  return true
end

------------------------------------------------------------------ layout and drawing
local W, H, K, P
local S, OX, OY
local buttons = {}
local menu, busy = false, false

local function R(v) return math.floor(v * K + 0.5) end
local function BX(x) return R(OX + x * S) end
local function BY(y) return R(OY + y * S) end
local function BS(v) return math.max(1, math.floor(v * S * K + 0.5)) end
local function ink(c) gfx.color(c) end
local function fill(x, y, w, h, c) ink(c) gfx.fill_rect(R(x), R(y), math.max(1, R(w)), math.max(1, R(h))) end
local function box(x, y, w, h) ink(gfx.BLACK) gfx.rect(R(x), R(y), R(w), R(h)) end
local function text(x, y, t, c) ink(c or gfx.BLACK) gfx.font(gfx.FONT_BOLD) gfx.text(R(x), R(y), t) end
local function centred(x, y, t, c) text(x - #t * 4 / K, y, t, c) end
local function bfill(x, y, w, h, c) ink(c) gfx.fill_rect(BX(x), BY(y), BS(w), BS(h)) end
local function bline(x1, y1, x2, y2) gfx.line(BX(x1), BY(y1), BX(x2), BY(y2)) end
local function disc(x, y, r, c) ink(c) gfx.fill_circle(BX(x), BY(y), BS(r)) end

local function bauble(x, y, v)
  disc(x, y, 11, gfx.BLACK)
  if v == 1 then bfill(x - 6, y - 6, 4, 4, gfx.WHITE) return end
  disc(x, y, 9, gfx.WHITE)
  ink(gfx.BLACK)
  if v == 3 then disc(x, y, 5, gfx.BLACK)
  elseif v == 4 then
    bfill(x - 9, y - 5, 18, 2, gfx.BLACK)
    bfill(x - 10, y, 20, 2, gfx.BLACK)
    bfill(x - 9, y + 5, 18, 2, gfx.BLACK)
  elseif v == 5 then
    for d = -1, 1 do
      bline(x - 7 + d, y - 7, x + 7 + d, y + 7)
      bline(x + 7 + d, y - 7, x - 7 + d, y + 7)
    end
  end
end

local function burst(x, y)
  ink(gfx.BLACK)
  bline(x - 11, y - 11, x - 5, y - 5) bline(x + 11, y - 11, x + 5, y - 5)
  bline(x - 11, y + 11, x - 5, y + 5) bline(x + 11, y + 11, x + 5, y + 5)
  bline(x - 11, y, x - 6, y) bline(x + 6, y, x + 11, y)
end

local function B(id, x, y, w, h, tx, ty, tw, th)   -- drawn box, then touch zone
  buttons[#buttons + 1] = { id = id, x = x, y = y, w = w, h = h,
    tx = tx or x, ty = ty or y, tw = tw or w, th = th or h }
end

local function layout()
  W, H = gfx.size()
  P, K = H > W, math.min(W, H) / 240
  buttons = {}
  if P then
    S, OX, OY = 1, 0, 0
    B("less", 6, 354, 44, 38, 0, 346, 52, 54)
    B("more", 54, 354, 44, 38, 52, 346, 48, 54)
    B("fire", 102, 354, 82, 38, 100, 346, 86, 54)
    B("menu", 188, 354, 46, 38, 186, 346, 54, 54)
  else
    S, OX, OY = 0.75, 14, -14
    B("menu", 250, 70, 136, 34)
    B("less", 206, 184, 56, 46) B("fire", 268, 184, 70, 46) B("more", 344, 184, 50, 46)
  end
end

local function label_of(id)
  if id == "menu" then return "MENU" end
  if id == "less" then return "<" end
  if id == "more" then return ">" end
  if busy then return "SKIP" end
  if G.state == 1 then return "NEXT" end
  if G.state == 2 then return "RETRY" end
  return "FIRE"
end

local function trace()
  local dots = {}
  for n, p in ipairs(flight(G.angle, 3)) do
    if p[3] > 1 then break end
    if n % 4 == 0 then dots[#dots + 1] = p end
  end
  return dots
end

-- view = what to draw on the board: { board, drop, shot = {x,y,v}, bursts, falling, aim }
local function draw(view)
  view = view or { board = G.board, drop = G.drop, aim = G.state == 0 }
  local dots = view.aim and trace() or {}
  gfx.clear(gfx.WHITE)
  if not P then
    ink(gfx.BLACK)
    gfx.rect(BX(0), BY(26), BX(240) - BX(0), H - BY(26))
  end
  bfill(0, 28, 240, 6 + view.drop * ROWH, gfx.BLACK)
  ink(gfx.BLACK)
  for x = 0, 232, 13 do bline(x, LINE, x + 7, LINE) end
  for i = 1, ROWS * 10 do
    local v = view.board[i]
    if v > 0 then
      local r, c = rc(i)
      bauble(cx(r, c), TOPY + (r + view.drop) * ROWH, v)
    end
  end
  for _, d in ipairs(dots) do bfill(d[1] - 1, d[2] - 1, 3, 3, gfx.BLACK) end
  for _, p in ipairs(view.bursts or {}) do burst(p[1], p[2]) end
  for _, f in ipairs(view.falling or {}) do bauble(f[1], f[2], f[3]) end
  if view.shot then bauble(view.shot[1], view.shot[2], view.shot[3]) end
  if G.state == 0 or busy then
    if not busy then bauble(LX, LY, G.cur) end
    bauble(LX - 36, LY, G.nxt)
  end
  local to_drop = DROP_EVERY - G.shots % DROP_EVERY
  if P then
    text(6, 17, "LEVEL " .. G.level)
    local s = "SCORE " .. G.score
    text(234 - #s * 8, 17, s)
    ink(gfx.BLACK) gfx.line(0, R(24), W, R(24))
    text(18, LY + 5, "NEXT")
    text(150, LY + 5, "DROP IN " .. to_drop)
  else
    text(210, 18, "LEVEL " .. G.level)
    text(210, 36, LEVELS[G.level][1])
    text(210, 54, "BEST " .. G.best)
    text(210, 130, "SCORE " .. G.score)
    text(210, 150, "DROP IN " .. to_drop)
    text(210, 170, "NEXT: tap to swap")
  end
  for _, b in ipairs(buttons) do
    local solid = b.id == "fire"
    fill(b.x, b.y, b.w, b.h, solid and gfx.BLACK or gfx.WHITE)
    box(b.x, b.y, b.w, b.h)
    centred(b.x + b.w / 2, b.y + b.h / 2 + 5, label_of(b.id), solid and gfx.WHITE or gfx.BLACK)
  end
  if G.state ~= 0 and not busy then
    local mx, my = OX + 120 * S, OY + 200 * S
    fill(mx - 64, my - 26, 128, 52, gfx.WHITE)
    box(mx - 64, my - 26, 128, 52)
    centred(mx, my - 4, G.state == 1 and "CLEARED!" or "TOO LOW")
    centred(mx, my + 17, "SCORE " .. G.score)
  end
end

local function show(view) draw(view) gfx.present() end

local function menu_items()
  return { { "restart", "RESTART" }, { "next", "NEXT LEVEL" }, { "prev", "PREV LEVEL" },
    { "fall", anim and "MOVES: ON" or "MOVES: OFF" }, { "exit", "SAVE + QUIT" }, { "back", "BACK" } }
end
local function menu_origin() return P and 120 or 200, P and 80 or 6 end

local function draw_menu()
  draw()
  local mx, top = menu_origin()
  fill(mx - 70, top, 140, 228, gfx.WHITE)
  box(mx - 70, top, 140, 228) box(mx - 68, top + 2, 136, 224)
  centred(mx, top + 20, LEVELS[G.level][1])
  for i, m in ipairs(menu_items()) do
    local y = top + 28 + (i - 1) * 33
    box(mx - 58, y, 116, 28)
    centred(mx, y + 19, m[2])
  end
  gfx.present()
end

local function menu_at(x, y)
  local mx, top = menu_origin()
  for i, m in ipairs(menu_items()) do
    local by = top + 28 + (i - 1) * 33
    if x >= mx - 70 and x < mx + 70 and y >= by - 2 and y < by + 31 then return m[1] end
  end
end

------------------------------------------------------------------ main loop
local function button_at(x, y)
  for _, b in ipairs(buttons) do
    if x >= b.tx and x < b.tx + b.tw and y >= b.ty and y < b.ty + b.th then return b.id end
  end
end

local KEYS = { [130] = "less", [131] = "more", [128] = "fire", [32] = "fire", [10] = "fire", [13] = "fire",
  [115] = "swap", [113] = "menu", [27] = "menu" }
local MENU_KEYS = { [114] = "restart", [110] = "next", [112] = "prev", [102] = "fall", [113] = "exit",
  [27] = "back" }

local quit = false

local function edge_quit(ev)
  if ev and ev.type == "gesture" then
    local g = string.lower(tostring(ev.gesture_name or ""))
    return g:find("edge", 1, true) and string.lower(tostring(ev.direction_name or "")) == "east"
  end
end

local function tapped(ev)
  if ev and ev.type == "pointer" and ev.mode == input.MODE_ABSOLUTE
      and PRESS[string.lower(tostring(ev.action_name or ""))] then
    local x, y = ev.x, ev.y
    if x > W or y > H then x, y = x / 2, y / 2 end
    if x >= 12 then return x / K, y / K end       -- left edge is for the quit swipe
  end
end

-- show one frame, then wait briefly; true means skip the rest
local function frame(view)
  show(view)
  local ev = input.read(FRAME_MS)
  if edge_quit(ev) then quit = true return true end
  local x, y = tapped(ev)
  if x and button_at(x, y) == "fire" then return true end
  local ch = gfx.getch(0)
  if ch and type(ch) ~= "number" then ch = string.byte(ch) end
  return ch and KEYS[ch] == "fire" or false
end

local function animate(shot)
  local board = {}
  for i = 1, ROWS * 10 do board[i] = shot.before[i] end
  board[shot.at] = 0
  busy = true
  local path, step = shot.path, math.max(1, JUMP // 3)
  for n = step, #path - 1, step do
    if frame({ board = board, drop = shot.drop, shot = { path[n][1], path[n][2], shot.kind } }) then
      busy = false return
    end
  end
  board[shot.at] = shot.kind
  if frame({ board = board, drop = shot.drop }) or #shot.popped == 0 then busy = false return end
  local bursts = {}
  for _, p in ipairs(shot.popped) do board[p[3]] = 0 bursts[#bursts + 1] = p end
  local falling = {}
  for _, f in ipairs(shot.fallen) do board[f[4]] = 0 falling[#falling + 1] = { f[1], f[2], f[3] } end
  if frame({ board = board, drop = shot.drop, bursts = bursts, falling = falling }) then busy = false return end
  while #falling > 0 do
    local keep = {}
    for _, f in ipairs(falling) do
      f[2] = f[2] + FALL
      if f[2] <= LINE then keep[#keep + 1] = f end
    end
    falling = keep
    if frame({ board = board, drop = shot.drop, falling = falling }) then break end
  end
  busy = false
end

local function main()
  math.randomseed(now())
  if not load() then load_level(1) end
  layout()
  show()
  input.clear()
  local last_input = now()

  local function start_level(n, score)
    load_level((n - 1) % #LEVELS + 1, score)
    save()
  end

  local function act(id)
    if menu then
      if id == "exit" then quit = true return end
      if id == "restart" then start_level(G.level, G.start)
      elseif id == "next" then start_level(G.level + 1, 0)
      elseif id == "prev" then start_level(G.level - 1, 0)
      elseif id == "fall" then anim = not anim save() draw_menu() return
      elseif id ~= "back" then return end
      menu = false
      show()
      return
    end
    if id == "menu" then
      menu = true
      draw_menu()
      return
    end
    if id == "fire" then
      if G.state == 1 then start_level(G.level + 1, G.score)
      elseif G.state == 2 then start_level(G.level, G.start)
      else
        local shot = shoot()
        save()                                    -- saved before drawing, so quitting mid-shot is safe
        if shot and anim then animate(shot) end
        input.clear()
      end
      if not quit then show() end
    elseif G.state == 0 then
      if id == "less" then nudge(2)
      elseif id == "more" then nudge(-2)
      elseif id == "swap" then G.cur, G.nxt = G.nxt, G.cur save()
      else return end
      show()
    end
  end

  while not quit and not solaros.should_exit() do
    local idle = now() - last_input
    if idle > QUIT_AFTER then break end
    local ev = input.read(idle > IDLE_SLOW and 800 or 120)

    local w, h = gfx.size()
    if w ~= W or h ~= H then layout() if menu then draw_menu() else show() end end

    if edge_quit(ev) then quit = true end
    local ux, uy = tapped(ev)
    if ux then
      local id
      if menu then id = menu_at(ux, uy) else id = button_at(ux, uy) end
      local bx, by = (ux - OX) / S, (uy - OY) / S
      if not id and not menu then
        if bx >= LX - 56 and bx < LX + 14 and by >= LY - 18 and by <= LY + 20 then id = "swap" end
      end
      if id then
        last_input = now()
        act(id)
      elseif not menu and G.state == 0 and bx >= 0 and bx <= 240 and by >= 26 and by < LY - 14 then
        last_input = now()
        aim_at(bx, by)
        show()
      end
    end

    local ch = gfx.getch(0)
    if ch and type(ch) ~= "number" then ch = string.byte(ch) end
    local key
    if ch then if menu then key = MENU_KEYS[ch] else key = KEYS[ch] end end
    if key and not quit then last_input = now() act(key) end
  end
  save()
end

if BAUBLES_TEST then
  return { levels = LEVELS, load_level = load_level, shoot = shoot, aim = function(a) G.angle = a end,
    game = function() return G end, width = width, idx = idx, flood = flood, count = count,
    save = save, load = load, lowest = lowest }
end

gfx.begin()
local ok, err = pcall(main)
gfx["end"]()
if not ok then error(err) end
