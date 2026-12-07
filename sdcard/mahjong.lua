-- Mah jong solitaire for SolarOS. Run:  lua /mahjong.lua
-- v2 (4 Dec): NORMAL / HARD, landscape note. The v2 changes are UNTESTED on the device.
-- Tap two matching free tiles to clear them. Free = nothing on top and the left or right side open.
-- UNDO, HINT, SHUFFLE, NEW (two taps mid game). Menu: NORMAL or HARD, shade blocked tiles.
-- HARD: 96 tiles, no HINT or SHUFFLE, 3 undos a game.
-- Keys: u undo, h hint, s shuffle, n new, m/Esc menu. Swipe in from the left edge to quit.
local solaros = require("solaros")
local gfx, input, storage = solaros.gfx, solaros.input, solaros.storage
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }

------------------------------------------------------------------ shapes
-- 72 places (normal) or 96 (hard), { column, row, layer }, listed bottom layer first, top row first, left to right
local function build(spec)
  local out = {}
  for l, parts in ipairs(spec) do
    local on = {}
    for _, p in ipairs(parts) do
      for _, r in ipairs(p[1]) do
        for c = p[2], p[3] do on[r * 100 + c] = true end
      end
    end
    for r = 0, 9 do
      for c = 0, 9 do
        if on[r * 100 + c] then out[#out + 1] = { c = c, r = r, l = l - 1 } end
      end
    end
  end
  local at = {}
  for i, p in ipairs(out) do at[p.l * 10000 + p.r * 100 + p.c] = i end
  for _, p in ipairs(out) do
    local k = p.l * 10000 + p.r * 100 + p.c
    p.up, p.left, p.right = at[k + 10000], p.c > 0 and at[k - 1] or nil, at[k + 1]
    if p.up == nil then p.up = false end
  end
  return out
end

local SHAPE = {
  build({ { { { 0, 2, 3, 4, 6 }, 0, 5 }, { { 1, 5 }, 1, 4 } },          -- 1: tall (portrait)
          { { { 1, 2, 3, 4, 5 }, 1, 4 } },
          { { { 1, 2, 3, 4, 5 }, 2, 3 } },
          { { { 2, 3 }, 2, 3 } } }),
  build({ { { { 0, 2, 4 }, 0, 9 }, { { 1, 3 }, 1, 8 } },                -- 2: wide (landscape)
          { { { 1, 2, 3 }, 2, 7 } },
          { { { 1, 2, 3 }, 4, 5 } },
          { { { 2 }, 4, 5 } } }),
  -- hard: the same footprint, deeper stacks
  build({ { { { 0, 2, 3, 4, 6 }, 0, 5 }, { { 1, 5 }, 1, 4 } },          -- 3: tall, hard
          { { { 0, 1, 2, 3, 4, 5, 6 }, 1, 4 } },
          { { { 1, 2, 3, 4, 5 }, 1, 4 } },
          { { { 1, 2, 3, 4, 5 }, 2, 3 } } }),
  build({ { { { 0, 2, 4 }, 0, 9 }, { { 1, 3 }, 1, 8 } },                -- 4: wide, hard
          { { { 0, 1, 2, 3, 4 }, 2, 7 }, { { 1, 2, 3 }, 1, 8 } },
          { { { 1, 2, 3 }, 3, 6 } },
          { { { 2 }, 4, 5 } } }),
}
local SIZE = { { cols = 6, rows = 7 }, { cols = 10, rows = 5 }, { cols = 6, rows = 7 }, { cols = 10, rows = 5 } }
local UNDOS = 3                                   -- per game, on hard
local function hard_shape(s) return s > 2 end
local function tall_shape(s) return s % 2 == 1 end
local KINDS = { "d1", "d2", "d3", "d4", "d5", "d6", "b2", "b3", "b4", "b5", "b6",
  "N", "E", "S", "W", "C", "F", "P" }

------------------------------------------------------------------ game
local DIR, SAVE = "/mahjong", "/mahjong/save.txt"
local IDLE_SLOW, QUIT_AFTER = 45000, 300000
local G = nil
local screen = "table"
local sel, hint, msg = nil, nil, ""
local quit, confirm_new, told = false, false, false

local function now() return math.floor(solaros.time.uptime_ms()) end

local function is_free(face, shape, i)
  local p = SHAPE[shape][i]
  if face[i] == 0 then return false end
  if p.up and face[p.up] ~= 0 then return false end
  return not (p.left and face[p.left] ~= 0) or not (p.right and face[p.right] ~= 0)
end

local function free_list(face, shape)
  local out = {}
  for i = 1, #SHAPE[shape] do if is_free(face, shape, i) then out[#out + 1] = i end end
  return out
end

-- an order in which the filled places can be cleared two at a time, or nil
local function peel(filled, shape)
  for _ = 1, 300 do
    local s, left, pairs_ = {}, 0, {}
    for i = 1, #SHAPE[shape] do
      s[i] = filled[i] and 1 or 0
      left = left + s[i]
    end
    while left > 0 do
      local f = free_list(s, shape)
      if #f < 2 then break end
      local a = table.remove(f, math.random(#f))
      local b = f[math.random(#f)]
      s[a], s[b] = 0, 0
      left = left - 2
      pairs_[#pairs_ + 1] = { a, b }
    end
    if left == 0 then return pairs_ end
  end
end

local function shuffled(l)
  for i = #l, 2, -1 do
    local j = math.random(i)
    l[i], l[j] = l[j], l[i]
  end
  return l
end

-- way: 1 held upright, 2 held sideways
local function deal(way, hard)
  local old = G
  if hard == nil then hard = old and old.nexthard or false end
  local shape = way + (hard and 2 or 0)
  local places = #SHAPE[shape]
  local all = {}
  for i = 1, places do all[i] = true end
  local order
  repeat order = peel(all, shape) until order
  -- four of each face; hard needs 24 more, so twelve faces appear six times
  local faces, extra = {}, {}
  for k = 1, 18 do
    faces[#faces + 1] = k faces[#faces + 1] = k
    extra[k] = k
  end
  shuffled(extra)
  for n = 1, places // 2 - 36 do faces[#faces + 1] = extra[n] end
  shuffled(faces)
  local face = {}
  for n, p in ipairs(order) do face[p[1]], face[p[2]] = faces[n], faces[n] end
  G = { shape = shape, shade = old and old.shade or false, moves = 0, played = old and old.played or 0,
        won = old and old.won or 0, hplayed = old and old.hplayed or 0, hwon = old and old.hwon or 0,
        nexthard = hard, undos = UNDOS, done = false, counted = false, face = face, hist = {} }
  sel, hint, msg = nil, nil, ""
end

local function left_count()
  local n = 0
  for i = 1, #G.face do if G.face[i] ~= 0 then n = n + 1 end end
  return n
end

local function find_pair()
  local f = free_list(G.face, G.shape)
  local best
  for a = 1, #f do
    for b = a + 1, #f do
      if G.face[f[a]] == G.face[f[b]] then
        -- prefer pairs higher up the pile
        local h = SHAPE[G.shape][f[a]].l + SHAPE[G.shape][f[b]].l
        if not best or h > best.h then best = { f[a], f[b], h = h } end
      end
    end
  end
  return best
end

local function stuck() return not G.done and left_count() > 0 and not find_pair() end

local function save()
  local t = { 2, G.shape, G.shade and 1 or 0, G.moves, G.played, G.won, G.done and 1 or 0, G.counted and 1 or 0,
    G.hplayed, G.hwon, G.nexthard and 1 or 0, G.undos }
  for i = 1, #G.face do t[#t + 1] = G.face[i] end
  t[#t + 1] = #G.hist
  for _, h in ipairs(G.hist) do
    t[#t + 1] = h[1] t[#t + 1] = h[2] t[#t + 1] = h[3]
  end
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, SAVE, table.concat(t, " "))
end

local function load()
  local ok, s = pcall(storage.read_file, SAVE, 2048)
  if not (ok and type(s) == "string") then return false end
  local f, at = {}, 0
  for w in s:gmatch("%S+") do f[#f + 1] = math.tointeger(tonumber(w)) or -1 end
  local function n(max)
    at = at + 1
    local v = f[at]
    if not v or v < 0 or (max and v > max) then error("bad save") end
    return v
  end
  local good, g = pcall(function()
    local version = n(2)
    assert(version >= 1)
    local g = { shape = n(4), shade = n(1) == 1, moves = n(), played = n(), won = n(), done = n(1) == 1,
                counted = n(1) == 1, face = {}, hist = {} }
    assert(g.shape >= 1)
    if version == 1 then                           -- a save from the first version
      g.hplayed, g.hwon, g.nexthard, g.undos = 0, 0, false, UNDOS
    else
      g.hplayed, g.hwon, g.nexthard, g.undos = n(), n(), n(1) == 1, n(UNDOS)
    end
    local places = #SHAPE[g.shape]
    local filled = 0
    for i = 1, places do
      g.face[i] = n(18)
      if g.face[i] > 0 then filled = filled + 1 end
    end
    for k = 1, n(places // 2) do
      g.hist[k] = { n(places), n(places), n(18) }
      assert(g.hist[k][1] > 0 and g.hist[k][2] > 0 and g.hist[k][3] > 0)
    end
    assert(filled + 2 * #g.hist == places)
    return g
  end)
  if good then G = g end
  return good
end

local function remove_pair(a, b)
  if a == b or G.face[a] == 0 or G.face[a] ~= G.face[b] then return false end
  if not (is_free(G.face, G.shape, a) and is_free(G.face, G.shape, b)) then return false end
  G.hist[#G.hist + 1] = { a, b, G.face[a] }
  G.face[a], G.face[b] = 0, 0
  G.moves = G.moves + 1
  local hard = hard_shape(G.shape)
  if not G.counted then
    G.counted = true
    if hard then G.hplayed = G.hplayed + 1 else G.played = G.played + 1 end
  end
  if left_count() == 0 then
    G.done = true
    if hard then G.hwon = G.hwon + 1 else G.won = G.won + 1 end
  end
  return true
end

local function undo()
  local hard = hard_shape(G.shape)
  if hard and (G.undos < 1 or G.done) then return false end
  local h = table.remove(G.hist)
  if not h then return false end
  if hard then G.undos = G.undos - 1 end
  G.face[h[1]], G.face[h[2]] = h[3], h[3]
  G.moves = G.moves + 1
  if G.done then G.done, G.won = false, G.won - 1 end   -- normal only
  return true
end

-- re-lay the tiles that are left so they can all be cleared again
local function shuffle()
  if hard_shape(G.shape) then return false end
  local filled, count = {}, {}
  for i = 1, #G.face do
    local k = G.face[i]
    if k ~= 0 then
      filled[i] = true
      count[k] = (count[k] or 0) + 1
    end
  end
  local order = peel(filled, G.shape)
  if not order then return false end
  local faces = {}
  for k = 1, 18 do
    for _ = 1, (count[k] or 0) // 2 do faces[#faces + 1] = k end
  end
  if #faces ~= #order then return false end
  shuffled(faces)
  for n, p in ipairs(order) do G.face[p[1]], G.face[p[2]] = faces[n], faces[n] end
  return true
end

------------------------------------------------------------------ drawing (units: 240 short side)
local W, H, K, P = 240, 400, 1, true
local buttons = {}
local V = {}                                     -- where the pile goes: x0, y0, w, h

local function R(v) return math.floor(v * K) end
local function fill(x, y, w, h, c) gfx.color(c or gfx.BLACK) gfx.fill_rect(R(x), R(y), math.max(1, R(w)), math.max(1, R(h))) end
local function box(x, y, w, h) gfx.color(gfx.BLACK) gfx.rect(R(x), R(y), R(w), R(h)) end
local function text(x, y, t, c) gfx.color(c or gfx.BLACK) gfx.font(gfx.FONT_BOLD) gfx.text(R(x), R(y), t) end
local function centred(cx, y, t, c) text(cx - #t * 4 / K, y, t, c) end
local function rtext(rx, y, t, c) text(rx - #t * 8 / K, y, t, c) end

local cache = {}
-- draws a 1-bit picture of w x h, test(x, y) says which pixels, in chunks of 128 bytes
local function blit(key, ux, uy, w, h, test, colour)
  local n = math.max(1, math.floor(K))
  local pw, ph = w * n, h * n
  local bpr = (pw + 7) // 8
  local per = 128 // bpr
  local ck = key .. ":" .. n
  local chunks = cache[ck]
  if not chunks then
    chunks = {}
    local rows = {}
    for y = 0, ph - 1 do
      local row = {}
      for bx = 0, bpr - 1 do
        local byte = 0
        for bit = 0, 7 do
          local x = bx * 8 + bit
          if x < pw and test(x // n, y // n) then byte = byte | (1 << bit) end
        end
        row[#row + 1] = string.char(byte)
      end
      rows[#rows + 1] = table.concat(row)
      if #rows == per or y == ph - 1 then
        chunks[#chunks + 1] = { n = #rows, data = table.concat(rows) }
        rows = {}
      end
    end
    cache[ck] = chunks
  end
  local x, y = R(ux), R(uy)
  gfx.color(colour or gfx.BLACK)
  for _, c in ipairs(chunks) do
    gfx.bitmap(x, y, pw, c.n, c.data)
    y = y + c.n
  end
end

local FA = {
  [26] = {
    ".............##.....#.....",
    "...#########.##....###....",
    "...#########..##..###.....",
    ".........###..######...#..",
    "...##....##....###....###.",
    "...###..##......##...###..",
    "....######.......######...",
    ".....####.........####....",
    "....####...........###....",
    "..#########..############.",
    "###########..########.####",
    ".##......##..##....##...#.",
    ".........##..##....##.....",
    ".........##..##....##..#..",
    "...########.###....##..##.",
    "...###########.....#####..",
    "...##....#.##........##...",
    "...##.....................",
    "...##.......###########...",
    "..#########..##########...",
    "..#########...##....##....",
    ".........##...##...###....",
    ".........##....##.###.....",
    "........##......####......",
    "........##......####......",
    "........##...##########...",
    "...#######.#####....#####.",
    "....#####..##.........##.." },
  [22] = {
    "...........##....#....",
    "...#######.##...##....",
    "...#######..##.##.....",
    "...#....##...###...##.",
    "..###..##....##...###.",
    "....####......######..",
    "....###........###....",
    "...###..........###...",
    ".########..###########",
    "#########..##...##.##.",
    "........#..##...##....",
    "........#..##...##..#.",
    "...######.##....##.##.",
    "...#########....####..",
    "..##......#...........",
    "..##.......########...",
    "..#######..########...",
    "..#######...#....##...",
    ".......##...##..##....",
    ".......##....#####....",
    ".......##....####.....",
    ".......##...#######...",
    "...#####..####..#####.",
    "...#####..##.......##." },
  [17] = {
    ".........#...#...",
    "..######.#..##...",
    "..#...##..###..#.",
    "..##.##...##..##.",
    "...###.....####..",
    "...##.......###..",
    ".######..########",
    "##....#..#..##...",
    "......#..#..##...",
    "..#####.##..####.",
    "..##.####....##..",
    "..#.....#####....",
    ".######.#######..",
    "..#..##..#...#...",
    "......#...####...",
    ".....##...###....",
    ".....##.########.",
    "..####.###....##." },
  [15] = {
    "........#..#...",
    "..#####.#.##...",
    "..#..#...##..#.",
    "..####...##.##.",
    "...##.....###..",
    ".#####..#######",
    "##..##..#..#.##",
    ".....#..#..#...",
    "..######...###.",
    "..#...##....#..",
    ".##....######..",
    ".#####..#..##..",
    ".....#..##.#...",
    ".....#...###...",
    "....##..######.",
    "..###..##...##." },
}

-- tile pictures, drawn on a 48 x 58 grid
local DOTS = {
  { { 24, 29, 19 } },
  { { 24, 15, 11 }, { 24, 43, 11 } },
  { { 11, 11, 9 }, { 24, 29, 9 }, { 37, 47, 9 } },
  { { 13, 16, 10 }, { 35, 16, 10 }, { 13, 42, 10 }, { 35, 42, 10 } },
  { { 11, 12, 9 }, { 37, 12, 9 }, { 24, 29, 9 }, { 11, 46, 9 }, { 37, 46, 9 } },
  { { 13, 10, 8.5 }, { 35, 10, 8.5 }, { 13, 29, 8.5 }, { 35, 29, 8.5 }, { 13, 48, 8.5 }, { 35, 48, 8.5 } },
}
local BARS = {                                    -- centre x, top y (all 22 tall)
  b2 = { { 24, 4 }, { 24, 32 } },
  b3 = { { 24, 4 }, { 13, 32 }, { 35, 32 } },
  b4 = { { 13, 4 }, { 35, 4 }, { 13, 32 }, { 35, 32 } },
  b5 = { { 9, 4 }, { 39, 4 }, { 24, 18 }, { 9, 32 }, { 39, 32 } },
  b6 = { { 9, 4 }, { 24, 4 }, { 39, 4 }, { 9, 32 }, { 24, 32 }, { 39, 32 } },
}
local STROKES = {                                 -- x1, y1, x2, y2
  N = { { 9, 50, 9, 8 }, { 9, 8, 39, 50 }, { 39, 50, 39, 8 } },
  E = { { 11, 8, 11, 50 }, { 11, 8, 39, 8 }, { 11, 29, 34, 29 }, { 11, 50, 39, 50 } },
  S = { { 38, 13, 30, 8 }, { 30, 8, 17, 8 }, { 17, 8, 10, 14 }, { 10, 14, 10, 22 }, { 10, 22, 17, 28 },
        { 17, 28, 31, 31 }, { 31, 31, 38, 37 }, { 38, 37, 38, 44 }, { 38, 44, 31, 50 }, { 31, 50, 17, 50 },
        { 17, 50, 10, 45 } },
  W = { { 5, 8, 14, 50 }, { 14, 50, 24, 20 }, { 24, 20, 34, 50 }, { 34, 50, 43, 8 } },
  C = { { 7, 16, 41, 16 }, { 7, 38, 41, 38 }, { 7, 16, 7, 38 }, { 41, 16, 41, 38 }, { 24, 4, 24, 54 } },
}

local function near_line(x, y, s, r)
  local x1, y1, dx, dy = s[1], s[2], s[3] - s[1], s[4] - s[2]
  local t = ((x - x1) * dx + (y - y1) * dy) / (dx * dx + dy * dy)
  t = math.max(0, math.min(1, t))
  local ex, ey = x - x1 - t * dx, y - y1 - t * dy
  return ex * ex + ey * ey <= r * r
end

-- is the pixel (px, py) of an aw x ah picture of this kind black?
local function art_test(kind, aw, ah)
  local sx, sy = 48 / aw, 58 / ah
  local first = kind:sub(1, 1)
  if first == "d" then
    local list = DOTS[tonumber(kind:sub(2))]
    return function(px, py)
      local x, y = (px + 0.5) * sx, (py + 0.5) * sy
      for _, d in ipairs(list) do
        local r = math.sqrt((x - d[1]) ^ 2 + (y - d[2]) ^ 2)
        local pr = d[3] / sx                       -- radius in real pixels
        if r <= d[3] + 0.5 then
          if pr < 3.6 then return true end         -- too small for a ring
          if r >= d[3] - 1.4 * sx or r <= d[3] - 2.7 * sx then return true end
          return false
        end
      end
      return false
    end
  elseif first == "b" then
    local list = BARS[kind]
    return function(px, py)
      local x, y = (px + 0.5) * sx, (py + 0.5) * sy
      for _, b in ipairs(list) do
        local dx = math.abs(x - b[1])
        if y >= b[2] and y <= b[2] + 22 and (dx <= 3.8 or (dx <= 6 and math.abs(y - b[2] - 11) <= 2)) then
          return true
        end
      end
      return false
    end
  elseif kind == "F" then
    local rows = FA[aw]
    local top = (ah - #rows) // 2
    return function(px, py)
      local row = rows[py - top + 1]
      return row ~= nil and row:sub(px + 1, px + 1) == "#"
    end
  elseif kind == "P" then                          -- white dragon: a double frame
    local t = math.max(2, aw // 9)
    return function(px, py)
      local edge = math.min(px, py, aw - 1 - px, ah - 1 - py)
      return (edge >= 1 and edge < 1 + t) or (edge >= 2 + t + 1 and edge < 2 + t + 2)
    end
  end
  local list = STROKES[kind]
  local r = math.max(kind == "C" and 3.2 or 3.9, 0.8 * sx)
  return function(px, py)
    local x, y = (px + 0.5) * sx, (py + 0.5) * sy
    for _, s in ipairs(list) do if near_line(x, y, s, r) then return true end end
    return false
  end
end

-- picture size for a tile: one of the four sizes FA covers
local function art_size(w, h)
  local aw
  if w >= 35 then aw = 26 elseif w >= 31 then aw = h >= 36 and 22 or 17 else aw = 15 end
  return aw, math.min(h - 7, math.floor(aw * 58 / 48))
end

local function dashes(x, y, w, h)
  for t = 0, 2 do
    for i = 0, w - 1, 9 do
      local len = math.min(5, w - i)
      fill(x + i, y + t, len, 1) fill(x + i, y + h - 1 - t, len, 1)
    end
    for i = 0, h - 1, 9 do
      local len = math.min(5, h - i)
      fill(x + t, y + i, 1, len) fill(x + w - 1 - t, y + i, 1, len)
    end
  end
end

local function tile(x, y, w, h, k, picked, blocked, hinted)
  local kind = KINDS[k]
  local aw, ah = art_size(w, h)
  fill(x + 3, y + 3, w, h)                         -- the thick side, which shows the stacking
  fill(x, y, w, h, picked and gfx.BLACK or gfx.WHITE)
  if blocked and not picked then
    blit("dots" .. w .. "x" .. h, x, y, w, h, function(px, py)
      local q = (px + (py % 8 < 4 and 0 or 2)) % 4
      return q < 2 and py % 4 == 0
    end)
  end
  box(x, y, w + 1, h + 1)
  local ax, ay = x + (w - aw + 1) // 2, y + (h - ah + 1) // 2
  if blocked and not picked then fill(ax - 1, ay - 1, aw + 2, ah + 2, gfx.WHITE) end
  blit(kind .. "_" .. aw .. "x" .. ah, ax, ay, aw, ah, art_test(kind, aw, ah), picked and gfx.WHITE or gfx.BLACK)
  if hinted then dashes(x + 1, y + 1, w - 1, h - 1) end
end

local function button(id, x, y, w, h, label, solid)
  buttons[#buttons + 1] = { id = id, x = x, y = y, w = w, h = h }
  if solid then fill(x, y, w, h) else box(x, y, w, h) box(x + 1, y + 1, w - 2, h - 2) end
  centred(x + w // 2, y + h // 2 + 5, label, solid and gfx.WHITE or gfx.BLACK)
end

------------------------------------------------------------------ screens
-- tile size for each shape in each orientation
local function layout()
  local s = SIZE[G.shape]
  local w, h, x0, y0
  if P then
    if tall_shape(G.shape) then w, h, y0 = 35, 43, 30 else w, h, y0 = 21, 40, 80 end
    x0 = (240 - (s.cols * w + 15)) // 2
  else
    if not tall_shape(G.shape) then w, h = 31, 40 else w, h = 32, 28 end
    y0 = 22
    x0 = 5 + (322 - (s.cols * w + 15)) // 2
  end
  V = { x0 = x0, y0 = y0, w = w, h = h }
end

local function place(i)                           -- top left of the tile in place i
  local p = SHAPE[G.shape][i]
  return V.x0 + p.c * V.w + (3 - p.l) * 4, V.y0 + p.r * V.h + (3 - p.l) * 4
end

local function draw_table()
  local shape = SHAPE[G.shape]
  -- bottom layer first, so higher tiles cover lower ones
  for i = 1, #shape do
    local k = G.face[i]
    if k ~= 0 then
      local x, y = place(i)
      tile(x, y, V.w, V.h, k, sel == i, G.shade and not is_free(G.face, G.shape, i),
        hint and (hint[1] == i or hint[2] == i))
    end
  end
  local blocked_up = stuck()
  local n = left_count()
  local note = msg
  local hard = hard_shape(G.shape)
  if blocked_up then note = (hard and G.undos == 0) and "STUCK" or "NO PAIRS" end
  local undol = hard and ("UNDO " .. G.undos) or "UNDO"
  local newl = confirm_new and "SURE?" or "NEW"
  if P then
    text(4, 13, "MAH JONG")
    centred(140, 13, note ~= "" and note or (n .. " LEFT"))
    rtext(236, 13, "MENU")
    fill(0, 18, 240, 2)
    buttons[#buttons + 1] = { id = "menu", x = 192, y = 0, w = 48, h = 22 }
    if hard then
      button("undo", 4, 360, 114, 36, undol, blocked_up and G.undos > 0)
      button("new", 122, 360, 114, 36, newl, blocked_up and G.undos == 0)
    else
      button("undo", 4, 360, 50, 36, undol)
      button("hint", 57, 360, 50, 36, "HINT")
      button("shuffle", 110, 360, 72, 36, "SHUFFLE", blocked_up)
      button("new", 185, 360, 51, 36, newl)
    end
  else
    text(6, 13, "MAH JONG")
    rtext(324, 13, note ~= "" and note or (n .. " LEFT"))
    fill(5, 17, 322, 2)
    button("menu", 332, 2, 66, 40, "MENU")
    button("undo", 332, 50, 66, 42, undol, hard and blocked_up and G.undos > 0)
    if not hard then
      button("hint", 332, 98, 66, 42, "HINT")
      button("shuffle", 332, 146, 66, 42, "SHUFFLE", blocked_up)
    end
    button("new", 332, 194, 66, 42, newl, hard and blocked_up and G.undos == 0)
  end
  if G.done then
    local x, y = P and 40 or 86, P and 150 or 80
    fill(x, y, 160, 70, gfx.WHITE) box(x, y, 160, 70) box(x + 2, y + 2, 156, 66)
    centred(x + 80, y + 28, "ALL CLEAR")
    centred(x + 80, y + 52, "TAP NEW")
  end
  -- held upright with an untouched deal: say so once, a tap carries on
  if P and not told and not G.counted then
    fill(24, 140, 192, 100, gfx.WHITE) box(24, 140, 192, 100) box(26, 142, 188, 96)
    centred(120, 166, "BETTER IN LANDSCAPE")
    centred(120, 196, "Turn it, or tap to")
    centred(120, 214, "play like this")
  end
end

local function draw_menu()
  local x, w, cx = P and 8 or 82, P and 224 or 236, P and 120 or 200
  local y = P and 14 or 0
  local h = P and 44 or 28
  local half = (w - 4) // 2
  centred(cx, y + 18, "MAH JONG")
  fill(x, y + 26, w, 3)
  local r = y + (P and 52 or 34)
  button("easy", x, r, half, h, "NORMAL", not G.nexthard)
  button("hard", x + half + 4, r, half, h, "HARD", G.nexthard)
  local noted = G.nexthard ~= hard_shape(G.shape)
  centred(cx, r + h + 16, noted and "from the next deal" or (G.nexthard and "96 tiles, 3 undos" or "72 tiles"))
  r = r + h + (P and 30 or 22)
  button("shade", x, r, w, h, G.shade and "SHADE BLOCKED: ON" or "SHADE BLOCKED: OFF", G.shade)
  r = r + h + (P and 28 or 17)
  centred(cx, r, "NORMAL: WON " .. G.won .. " OF " .. G.played)
  centred(cx, r + (P and 22 or 15), "HARD: WON " .. G.hwon .. " OF " .. G.hplayed)
  if P then centred(cx, r + 50, "BETTER IN LANDSCAPE") end
  button("resume", x, P and 292 or 166, w, P and h + 2 or 32, "RESUME", true)
  button("newgame", x, P and 346 or 204, half, P and h or 32, confirm_new and "SURE?" or "NEW GAME")
  button("quit", x + half + 4, P and 346 or 204, half, P and h or 32, "QUIT")
end

local function orientation() local w, h = gfx.size() return h > w and 1 or 2 end

local function draw()
  W, H = gfx.size()
  P, K = H > W, math.min(W, H) / 240
  -- an untouched deal takes the shape for the way it is being held
  if not G.counted and tall_shape(G.shape) ~= (orientation() == 1) then deal(orientation(), hard_shape(G.shape)) end
  layout()
  buttons = {}
  gfx.clear(gfx.WHITE)
  if screen == "menu" then draw_menu() else draw_table() end
  gfx.present()
end

------------------------------------------------------------------ main loop
local function in_progress() return not G.done and G.counted end

local function tap_tile(i)
  if not is_free(G.face, G.shape, i) then msg = "BLOCKED" return end
  if sel == i then sel = nil
  elseif sel and G.face[sel] == G.face[i] then
    remove_pair(sel, i)
    sel = nil
  else sel = i end
end

local function warning() return screen == "table" and P and not told and not G.counted end

local function do_action(id)
  if warning() then                                -- any tap or key just clears the note
    told = true
    draw()
    return
  end
  local was_confirm = confirm_new
  confirm_new = false
  if screen == "menu" then
    if id == "shade" then G.shade = not G.shade
    elseif id == "easy" or id == "hard" then
      G.nexthard = id == "hard"
      -- nothing played yet: change straight away
      if not G.counted and G.nexthard ~= hard_shape(G.shape) then deal(orientation()) end
    elseif id == "resume" then screen = "table"
    elseif id == "quit" then quit = true return
    elseif id == "newgame" then
      if in_progress() and not was_confirm then confirm_new = true
      else deal(orientation()) screen = "table" end
    else return end
    save() draw()
    return
  end
  local i = math.tointeger(tonumber(id))
  hint, msg = nil, ""
  if id == "menu" then screen = "menu"
  elseif id == "new" then
    if in_progress() and not was_confirm then confirm_new = true else deal(orientation()) end
  elseif id == "undo" then
    sel = nil
    if not undo() then msg = "NO UNDO" end
  elseif G.done then
    draw()
    return
  elseif id == "hint" then
    if hard_shape(G.shape) then draw() return end
    sel = nil
    hint = find_pair()
  elseif id == "shuffle" then
    if hard_shape(G.shape) then draw() return end
    sel = nil
    if not shuffle() then msg = "USE UNDO" end
  elseif i then tap_tile(i)
  end
  save()
  draw()
end

-- buttons first, then the highest tile under the finger
local function hit(x, y)
  if warning() then return "told" end
  for _, b in ipairs(buttons) do
    if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then return b.id end
  end
  if screen == "menu" then return end
  for i = #G.face, 1, -1 do
    if G.face[i] ~= 0 then
      local tx, ty = place(i)
      if x >= tx and x < tx + V.w and y >= ty and y < ty + V.h then return tostring(i) end
    end
  end
end

local KEYS = { [117] = "undo", [104] = "hint", [115] = "shuffle", [110] = "new", [109] = "menu", [27] = "menu" }
local MENU_KEYS = { [10] = "resume", [32] = "resume", [27] = "resume", [109] = "resume",
  [110] = "newgame", [113] = "quit", [98] = "shade", [101] = "easy", [100] = "hard" }

local function main()
  math.randomseed(now())
  if not load() then deal(orientation()) end
  draw()
  input.clear()
  local last = now()
  while not quit and not solaros.should_exit() do
    local idle = now() - last
    if idle > QUIT_AFTER then break end
    local ev = input.read(idle > IDLE_SLOW and 800 or 120)
    local w, h = gfx.size()
    if w ~= W or h ~= H then draw() end
    if ev and ev.type == "gesture" then
      local g = string.lower(tostring(ev.gesture_name or ""))
      if g:find("edge", 1, true) and string.lower(tostring(ev.direction_name or "")) == "east" then quit = true end
    elseif ev and ev.type == "pointer" and ev.mode == input.MODE_ABSOLUTE
        and PRESS[string.lower(tostring(ev.action_name or ""))] then
      local x, y = ev.x, ev.y
      if x > W or y > H then x, y = x / 2, y / 2 end
      if x >= 5 * K then
        local id = hit(x / K, y / K)
        if id then last = now() do_action(id) end
      end
    end
    local ch = gfx.getch(0)
    if ch and type(ch) ~= "number" then ch = string.byte(ch) end
    if ch and not quit then
      local id
      if screen == "menu" then id = MENU_KEYS[ch] else id = KEYS[ch] end
      if id then last = now() do_action(id) end
    end
  end
  save()
end

if rawget(_G, "MJ_TEST") then
  _G.mj = { deal = deal, remove_pair = remove_pair, undo = undo, shuffle = shuffle, find_pair = find_pair,
    is_free = function(i) return is_free(G.face, G.shape, i) end, left = left_count, stuck = stuck,
    save = save, load = load, main = main, draw = draw, get = function() return G end,
    shape = function(s) return SHAPE[s] end, set_screen = function(s) screen = s end,
    select = function(i) sel = i end, action = do_action, tell = function() told = true end, set_hint = function() hint = find_pair() end }
  return
end

gfx.begin()
local ok, err = pcall(main)
gfx["end"]()
if not ok then error(err) end
