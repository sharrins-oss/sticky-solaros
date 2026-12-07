-- Tetris for SolarOS, built for one-handed touch in portrait. Run:  lua /tetris.lua
-- v3 (4 Dec): smaller white d-pad, textured pieces, level, QUIT menu. UNTESTED on the device.
-- Touch: d-pad (up = rotate) with a round DROP beside it, PAUSE, SPEED, HAND and QUIT at the side.
-- Keys: arrows (up = rotate), space = drop, p = pause, s = speed, h = hand, q = menu
-- (then n = new game, q = save and quit, Esc = back).
-- Swipe in from the left edge to quit. The game is saved and resumes next time.
local solaros = require("solaros")
local gfx, input, storage = solaros.gfx, solaros.input, solaros.storage

local COLS, ROWS = 10, 20
local DIR, SAVE = "/tetris", "/tetris/save.txt"
local HAND = "/tetris/hand.txt"
local lefty = false                             -- true = d-pad on the left
local PAUSE_AFTER, QUIT_AFTER = 45000, 300000   -- idle ms
local MODES = { "ZEN", "SLOW", "FAST" }         -- ZEN = nothing falls until you say
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }

-- each piece: box size, then the four starting cells (x,y)
local SHAPES = {
  { 4, { 0,1, 1,1, 2,1, 3,1 } },  -- I
  { 2, { 0,0, 1,0, 0,1, 1,1 } },  -- O
  { 3, { 1,0, 0,1, 1,1, 2,1 } },  -- T
  { 3, { 1,0, 2,0, 0,1, 1,1 } },  -- S
  { 3, { 0,0, 1,0, 1,1, 2,1 } },  -- Z
  { 3, { 0,0, 0,1, 1,1, 2,1 } },  -- J
  { 3, { 2,0, 0,1, 1,1, 2,1 } },  -- L
}
local ROT = {}
for k, s in ipairs(SHAPES) do
  local n, c = s[1], s[2]
  ROT[k] = {}
  for r = 1, 4 do
    ROT[k][r] = c
    local t = {}
    for i = 1, 8, 2 do t[i], t[i + 1] = n - 1 - c[i + 1], c[i] end
    c = t
  end
end

------------------------------------------------------------------ game logic
local G, bag = nil, {}

local function now() return math.floor(solaros.time.uptime_ms()) end

local function draw_from_bag()
  if #bag == 0 then
    bag = { 1, 2, 3, 4, 5, 6, 7 }
    for i = 7, 2, -1 do
      local j = math.random(i)
      bag[i], bag[j] = bag[j], bag[i]
    end
  end
  return table.remove(bag)
end

local function fits(k, r, px, py)
  local c = ROT[k][r]
  for i = 1, 8, 2 do
    local x, y = px + c[i], py + c[i + 1]
    if x < 0 or x >= COLS or y >= ROWS then return false end
    if y >= 0 and G.board[y * COLS + x + 1] ~= 0 then return false end
  end
  return true
end

local function spawn()
  G.k, G.nxt = G.nxt, draw_from_bag()
  G.r, G.x, G.y = 1, (COLS - SHAPES[G.k][1]) // 2, 0
  if not fits(G.k, G.r, G.x, G.y) then G.over = true end
end

local function new_game(mode, best)
  bag = {}
  G = { board = {}, score = 0, lines = 0, best = best or 0, mode = mode or 2, over = false }
  for i = 1, COLS * ROWS do G.board[i] = 0 end
  G.nxt = draw_from_bag()
  spawn()
end

local function lock()
  local c = ROT[G.k][G.r]
  for i = 1, 8, 2 do
    local x, y = G.x + c[i], G.y + c[i + 1]
    if y >= 0 then G.board[y * COLS + x + 1] = G.k end
  end
  local kept, cleared = {}, 0
  for y = 0, ROWS - 1 do
    local full = true
    for x = 1, COLS do if G.board[y * COLS + x] == 0 then full = false break end end
    if full then cleared = cleared + 1
    else for x = 1, COLS do kept[#kept + 1] = G.board[y * COLS + x] end end
  end
  if cleared > 0 then
    local b = {}
    for i = 1, cleared * COLS do b[i] = 0 end
    for i = 1, #kept do b[#b + 1] = kept[i] end
    G.board = b
    local level = G.lines // 10 + 1
    G.score = G.score + ({ 100, 300, 500, 800 })[cleared] * level
    G.lines = G.lines + cleared
  end
  if G.score > G.best then G.best = G.score end
  spawn()
end

local function move(dx)
  if fits(G.k, G.r, G.x + dx, G.y) then G.x = G.x + dx end
end

local function rotate()
  local r = G.r % 4 + 1
  for _, dx in ipairs({ 0, -1, 1, -2, 2 }) do     -- nudge off walls
    if fits(G.k, r, G.x + dx, G.y) then G.r, G.x = r, G.x + dx return end
  end
end

-- one row down; returns true if the piece locked instead
local function step()
  if fits(G.k, G.r, G.x, G.y + 1) then G.y = G.y + 1 return false end
  lock()
  return true
end

local function landing()
  local y = G.y
  while fits(G.k, G.r, G.x, y + 1) do y = y + 1 end
  return y
end

local function hard_drop()
  local y = landing()
  G.score = G.score + (y - G.y) * 2
  G.y = y
  lock()
end

local function interval()
  local level = G.lines // 10
  if G.mode == 2 then return math.max(500, 1300 - level * 80) end
  return math.max(300, 800 - level * 70)
end

------------------------------------------------------------------ save
local function save()
  local s = table.concat({ table.concat(G.board), G.k, G.r, G.x, G.y, G.nxt,
    G.score, G.lines, G.best, G.mode, G.over and 1 or 0 }, " ")
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, SAVE, s)
end

local function load()
  local ok, s = pcall(storage.read_file, SAVE, 1024)
  if not ok or type(s) ~= "string" then return false end
  local f = {}
  for w in s:gmatch("%S+") do f[#f + 1] = w end
  if #f ~= 11 or #f[1] ~= COLS * ROWS then return false end
  local n = {}
  for i = 2, 11 do
    n[i] = math.tointeger(tonumber(f[i]))
    if not n[i] then return false end
  end
  if not (ROT[n[2]] and ROT[n[2]][n[3]] and ROT[n[6]] and MODES[n[10]]) then return false end
  G = { board = {}, k = n[2], r = n[3], x = n[4], y = n[5], nxt = n[6],
        score = n[7], lines = n[8], best = n[9], mode = n[10], over = n[11] == 1 }
  for i = 1, COLS * ROWS do
    local v = math.tointeger(tonumber(f[1]:sub(i, i)))
    G.board[i] = (v and v <= #SHAPES) and v or 0
  end
  return true
end

------------------------------------------------------------------ layout and drawing (units: 240 short side)
local W, H, K, P
local CELL, BX, BY
local buttons, info = {}, {}
local shown = {}
local paused, confirm_new, menu = true, false, false

local function R(v) return math.floor(v * K) end
local function fill(x, y, w, h, c) gfx.color(c) gfx.fill_rect(R(x), R(y), math.max(1, R(w)), math.max(1, R(h))) end
local function box(x, y, w, h) gfx.color(gfx.BLACK) gfx.rect(R(x), R(y), R(w), R(h)) end
local function text(x, y, t) gfx.color(gfx.BLACK) gfx.font(gfx.FONT_BOLD) gfx.text(R(x), R(y), t) end
local function B(id, x, y, w, h, hidden)       -- hidden = touch zone only, drawn by draw_pad
  buttons[#buttons + 1] = { id = id, x = x, y = y, w = w, h = h, hidden = hidden }
end
local PAD_Y, ARM = 293, 34                      -- d-pad: drawn 102 x 102, touch zones bigger
local pad_x, drop_x

local function layout()
  W, H = gfx.size()
  P, K = H > W, math.min(W, H) / 240
  buttons = {}
  if P then
    CELL, BX, BY = 14, 12, 4
    info = { x = 200, y = 15, nx = 182, ny = 119 }
    B("pause", 166, 158, 68, 28) B("speed", 166, 190, 68, 28)
    B("hand", 166, 222, 68, 28) B("menu", 166, 254, 68, 28)
    local cx = lefty and 77 or 163
    pad_x, drop_x = cx - 51, lefty and 180 or 60
    -- touch zones: no gaps inside the pad
    B("left", cx - 70, 290, 50, 108, true)
    B("rot", cx - 20, 290, 40, 54, true)
    B("down", cx - 20, 344, 40, 54, true)
    B("right", cx + 20, 290, 50, 108, true)
    B("drop", lefty and 151 or 12, 306, lefty and 85 or 77, 76, true)
  else
    CELL, BX, BY = 11, 145, 10
    info = { x = 14, y = 14, nx = 300, ny = 14 }
    B("left", 14, 150, 60, 80) B("right", 78, 150, 60, 80)
    B("rot", 262, 150, 62, 80) B("drop", 328, 150, 62, 80)
    B("down", 262, 98, 128, 46) B("menu", 14, 66, 124, 36)
    B("pause", 14, 106, 60, 38) B("speed", 78, 106, 60, 38)
  end
end

local LABEL = { rot = "ROTATE", drop = "DROP", left = "LEFT", right = "RIGHT", down = "DOWN", menu = "QUIT" }

local function label_of(id)
  if id == "pause" then
    if G.over then return confirm_new and "SURE?" or "NEW" end
    return paused and "PLAY" or "PAUSE"
  end
  if id == "speed" then return MODES[G.mode] end
  if id == "hand" then return lefty and "LEFTY" or "RIGHTY" end
  return LABEL[id]
end

local function line(x0, y0, x1, y1) gfx.line(R(x0), R(y0), R(x1), R(y1)) end

-- outline with the corners cut off
local function frame(x, y, w, h)
  local c, x1, y1 = 4, x + w - 1, y + h - 1
  fill(x, y, w, h, gfx.WHITE)
  gfx.color(gfx.BLACK)
  line(x + c, y, x1 - c, y) line(x1 - c, y, x1, y + c) line(x1, y + c, x1, y1 - c)
  line(x1, y1 - c, x1 - c, y1) line(x1 - c, y1, x + c, y1) line(x + c, y1, x, y1 - c)
  line(x, y1 - c, x, y + c) line(x, y + c, x + c, y)
end

local function centred(cx, baseline, t) text(cx - #t * 4 / K, baseline, t) end

local function draw_button(b)
  frame(b.x, b.y, b.w, b.h)
  centred(b.x + b.w / 2, b.y + b.h / 2 + 5, label_of(b.id))
end

-- solid black triangle pointing "l", "r", "u" or "d", centred on cx,cy
local function arrow(cx, cy, dir)
  for i = 0, 7 do
    if dir == "l" then fill(cx - 4 + i, cy - i, 1, 2 * i + 1, gfx.BLACK)
    elseif dir == "r" then fill(cx + 4 - i, cy - i, 1, 2 * i + 1, gfx.BLACK)
    elseif dir == "u" then fill(cx - i, cy - 4 + i, 2 * i + 1, 1, gfx.BLACK)
    else fill(cx - i, cy + 4 - i, 2 * i + 1, 1, gfx.BLACK) end
  end
end

local function draw_pad()
  local x, y, a, c = pad_x, PAD_Y, ARM, 4
  local pts = {
    a + c,0,  2*a - c,0,  2*a,c,  2*a,a,  3*a - c,a,  3*a,a + c,  3*a,2*a - c,  3*a - c,2*a,
    2*a,2*a,  2*a,3*a - c,  2*a - c,3*a,  a + c,3*a,  a,3*a - c,  a,2*a,  c,2*a,  0,2*a - c,
    0,a + c,  c,a,  a,a,  a,c,
  }
  gfx.color(gfx.BLACK)
  for i = 1, #pts, 2 do
    local j = (i + 1) % #pts + 1
    line(x + pts[i], y + pts[i + 1], x + pts[j], y + pts[j + 1])
  end
  local mx, my = x + 51, y + 51
  arrow(mx - 34, my, "l") arrow(mx + 34, my, "r")
  arrow(mx, my - 34, "u") arrow(mx, my + 34, "d")
  gfx.color(gfx.BLACK) gfx.circle(R(drop_x), R(my), R(22))
  centred(drop_x, my + 5, "DROP")
end

-- one texture per piece (I O T S Z J L), drawn as a 1-bit bitmap inside an outline
local TEX = {
  function() return true end,                                         -- solid
  function(x, y) return (x + y) % 2 == 0 end,                         -- mid grey
  function(x, y) return x % 2 == 0 and y % 2 == 0 end,                -- light grey
  function(x, y) return not (x % 2 == 0 and y % 2 == 0) end,          -- dark grey
  function(x, y) return (x + y) % 4 < 2 end,                          -- diagonal
  function(_, y) return y % 3 == 0 end,                               -- stripes
  function(x, y) return (x % 4 == 0 and y % 4 == 0) or (x % 4 == 2 and y % 4 == 2) end, -- speckle
}
local tiles = {}
local function tile_bits(k, n)
  local key = k * 1000 + n
  if not tiles[key] then
    local out = {}
    for y = 0, n - 1 do
      for bx = 0, (n + 7) // 8 - 1 do
        local byte = 0
        for bit = 0, 7 do
          local x = bx * 8 + bit
          if x < n and TEX[k](x, y) then byte = byte | (1 << bit) end
        end
        out[#out + 1] = string.char(byte)
      end
    end
    tiles[key] = table.concat(out)
  end
  return tiles[key]
end

-- a textured block of size s (units) with a 1 unit gap around it
local function block(x, y, s, k)
  local px, py, n = R(x + 1), R(y + 1), math.min(32, R(s - 2))
  gfx.color(gfx.BLACK)
  gfx.bitmap(px, py, n, n, tile_bits(k, n))
  gfx.rect(px, py, n, n)
end

-- 0 empty, 1..7 a block of that piece, 8 landing marker
local function cell_states()
  local s = {}
  for i = 1, COLS * ROWS do s[i] = G.board[i] end
  if not G.over then
    local c, gy = ROT[G.k][G.r], landing()
    for _, pass in ipairs({ { gy, 8 }, { G.y, G.k } }) do
      for i = 1, 8, 2 do
        local x, y = G.x + c[i], pass[1] + c[i + 1]
        if y >= 0 then s[y * COLS + x + 1] = pass[2] end
      end
    end
  end
  return s
end

local function draw_cell(i, v)
  local x = BX + ((i - 1) % COLS) * CELL
  local y = BY + ((i - 1) // COLS) * CELL
  fill(x, y, CELL, CELL, gfx.WHITE)
  if v == 8 then
    fill(x + CELL // 2 - 2, y + CELL // 2 - 2, 4, 4, gfx.BLACK)
  elseif v > 0 then
    block(x, y, CELL, v)
  end
end

local function draw_info()
  local x, y = info.x, info.y
  local rows = { { "SCORE", G.score }, { "LEVEL", G.lines // 10 + 1 }, { "LINES", G.lines }, { "BEST", G.best } }
  if P then
    fill(164, 0, 76, 113, gfx.WHITE)
    for i, r in ipairs(rows) do
      centred(x, y + (i - 1) * 27, r[1])
      centred(x, y + (i - 1) * 27 + 12, tostring(r[2]))
    end
  else
    fill(x, 0, 124, 64, gfx.WHITE)
    for i, r in ipairs(rows) do text(x, y + (i - 1) * 15, r[1] .. " " .. r[2]) end
  end
  -- next piece
  local nx, ny = info.nx, info.ny
  fill(nx - 4, ny - 2, 56, 28, gfx.WHITE)
  local c = ROT[G.nxt][1]
  for i = 1, 8, 2 do block(nx + c[i] * 12, ny + c[i + 1] * 12, 12, G.nxt) end
end

local function draw_banner()
  if menu or not (paused or G.over) then return end
  local x, y, w = BX + 5, BY + 8 * CELL, COLS * CELL - 10
  fill(x, y, w, 36, gfx.WHITE)
  box(x, y, w, 36)
  centred(x + w / 2, y + 23, G.over and "GAME OVER" or "PAUSED")
end

local MENU = { { "new", "NEW GAME" }, { "exit", "SAVE + QUIT" }, { "back", "BACK" } }
local function menu_origin() return BX + COLS * CELL // 2, BY + (ROWS * CELL - 148) // 2 end

local function draw_menu()
  local cx, top = menu_origin()
  fill(cx - 60, top, 120, 148, gfx.WHITE)
  box(cx - 60, top, 120, 148) box(cx - 58, top + 2, 116, 144)
  centred(cx, top + 20, "MENU")
  for i, m in ipairs(MENU) do
    local y = top + 32 + (i - 1) * 36
    frame(cx - 50, y, 100, 30)
    centred(cx, y + 20, m[2])
  end
end

local function menu_at(x, y)
  local cx, top = menu_origin()
  for i, m in ipairs(MENU) do
    local by = top + 32 + (i - 1) * 36
    if x >= cx - 50 and x < cx + 50 and y >= by and y < by + 34 then return m[1] end
  end
end

-- full = repaint everything; otherwise only what changed
local last_info, banner_up = "", false
local function draw(full)
  local banner = paused or G.over
  if banner_up and not banner then full = true end
  if full then
    gfx.clear(gfx.WHITE)
    box(BX - 2, BY - 2, COLS * CELL + 4, ROWS * CELL + 4)
    shown, last_info = {}, ""
  end
  local s = cell_states()
  for i = 1, COLS * ROWS do
    if shown[i] ~= s[i] then draw_cell(i, s[i]) end
  end
  shown = s
  local key = G.score .. " " .. G.lines .. " " .. G.nxt .. " " .. G.best
  if key ~= last_info then draw_info() last_info = key end
  if full then
    for _, b in ipairs(buttons) do if not b.hidden then draw_button(b) end end
    if P then draw_pad() end
  end
  draw_banner()
  if menu then draw_menu() end
  banner_up = banner
  gfx.present()
end

------------------------------------------------------------------ main loop
local function button_at(x, y)
  for _, b in ipairs(buttons) do
    if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then return b.id end
  end
end

local KEYS = { [128] = "rot", [129] = "down", [130] = "left", [131] = "right",
  [32] = "drop", [112] = "pause", [115] = "speed", [104] = "hand", [113] = "menu", [27] = "menu", [110] = "new" }
local MENU_KEYS = { [110] = "new", [113] = "exit", [27] = "back", [112] = "back" }

local function main()
  math.randomseed(now())
  local ok, h = pcall(storage.read_file, HAND, 16)
  lefty = ok and h == "left"
  layout()
  if load() then paused = true            -- resume: wait for PLAY
  else new_game(2, 0) paused = false end
  draw(true)
  input.clear()
  local last_input, next_fall = now(), now() + interval()
  local quit = false

  local function act(id)
    if menu then
      if id == "exit" then quit = true return end
      if id == "new" then
        new_game(G.mode, G.best)
        menu, paused, confirm_new = false, false, false
        save()
      elseif id == "back" then
        menu = false
      else
        return                                  -- pad is dead while the menu is open
      end
      next_fall = now() + interval()
      draw(true)
      return
    end
    if id == "menu" then
      menu, confirm_new = true, false
      paused = not G.over
      save()
      draw(true)
      return
    end
    if id == "new" then return end
    if id == "pause" then
      if G.over then
        if confirm_new then new_game(G.mode, G.best) confirm_new, paused = false, false
        else confirm_new = true end
      else
        paused = not paused
        if paused then save() end
      end
      next_fall = now() + interval()
      draw(true)
      return
    end
    if id == "hand" then
      lefty = not lefty
      pcall(storage.makedirs, DIR)
      pcall(storage.write_file, HAND, lefty and "left" or "right")
      layout()
      draw(true)
      return
    end
    if G.over then return end
    if id == "speed" then
      G.mode = G.mode % #MODES + 1
      next_fall = now() + interval()
      draw(true)
      return
    end
    if paused then paused = false next_fall = now() + interval() draw(true) return end
    local locked = false
    if id == "left" then move(-1)
    elseif id == "right" then move(1)
    elseif id == "rot" then rotate()
    elseif id == "down" then
      locked = step()
      next_fall = now() + interval()
    elseif id == "drop" then
      hard_drop() locked = true
      next_fall = now() + interval()
    end
    if locked then save() end
    if G.over then save() draw(true) else draw(false) end
  end

  while not quit and not solaros.should_exit() do
    local idle = now() - last_input
    if idle > QUIT_AFTER then break end
    local falling = not paused and not G.over and G.mode > 1
    if falling and idle > PAUSE_AFTER then
      paused, falling = true, false
      save()
      draw(true)
    end
    -- short waits only while in use, so keyboard presses are picked up
    local wait = idle > PAUSE_AFTER and 800 or 120
    if falling then wait = math.max(1, math.min(wait, next_fall - now())) end
    local ev = input.read(wait)

    local w, h = gfx.size()
    if w ~= W or h ~= H then          -- rotated
      layout()
      paused = not G.over
      draw(true)
    end

    if ev and ev.type == "gesture" then
      local g = string.lower(tostring(ev.gesture_name or ""))
      if g:find("edge", 1, true) and string.lower(tostring(ev.direction_name or "")) == "east" then quit = true end
    elseif ev and ev.type == "pointer" and ev.mode == input.MODE_ABSOLUTE
        and PRESS[string.lower(tostring(ev.action_name or ""))] then
      local x, y = ev.x, ev.y
      if x > W or y > H then x, y = x / 2, y / 2 end
      if x >= 12 then                 -- left edge is for the quit swipe
        local id
        if menu then id = menu_at(x / K, y / K) else id = button_at(x / K, y / K) end
        if id then last_input = now() act(id) end
      end
    end

    local ch = gfx.getch(0)
    if ch and type(ch) ~= "number" then ch = string.byte(ch) end
    local key = ch and (menu and MENU_KEYS or KEYS)[ch]
    if key then last_input = now() act(key) end

    if not quit and not paused and not G.over and G.mode > 1 and now() >= next_fall then
      if step() then save() end
      next_fall = now() + interval()
      if G.over then save() draw(true) else draw(false) end
    end
  end
  save()
end

gfx.begin()
local ok, err = pcall(main)
gfx["end"]()
if not ok then error(err) end
