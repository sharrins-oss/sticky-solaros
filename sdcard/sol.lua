-- Solitaire (Klondike) for SolarOS. Run:  lua /sol.lua
-- v1 (4 Dec). Mock tested only, UNTESTED on the device.
-- Touch: tap a card and it moves itself (foundation first). Two places to go: tap the column you want.
-- Tap the stock to draw. UNDO, HINT, NEW (FINISH once nothing is face down). Menu: draw 1 or 3.
-- Keys: space draw, 1-7 column, w waste, u undo, h hint, n new, f finish, m menu.
-- Swipe in from the left edge to quit. The game is saved after every move.
local solaros = require("solaros")
local gfx, input, storage = solaros.gfx, solaros.input, solaros.storage
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }

------------------------------------------------------------------ game
-- card 0..51: rank = c // 4 + 1 (1 = ace .. 13 = king), suit = c % 4 (spade, heart, diamond, club)
local function rank(c) return c // 4 + 1 end
local function suit(c) return c % 4 end
local function red(c) local s = c % 4 return s == 1 or s == 2 end
local NAME = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }

local DIR, SAVE = "/solitaire", "/solitaire/save.txt"
local IDLE_SLOW, QUIT_AFTER = 45000, 300000
local UNDO_MAX = 150
local G, history = nil, {}
local screen = "table"
local pick, hint, msg = nil, nil, ""
local quit, confirm_new = false, false

local function now() return math.floor(solaros.time.uptime_ms()) end

local function snapshot()
  local t = { 1, G.draw, G.nextdraw, G.moves, G.played, G.won, G.done and 1 or 0 }
  local function list(l) t[#t + 1] = #l for _, v in ipairs(l) do t[#t + 1] = v end end
  list(G.stock) list(G.waste) list(G.found)
  for i = 1, 7 do t[#t + 1] = G.down[i] list(G.col[i]) end
  return table.concat(t, " ")
end

local function restore(s)
  local f, at = {}, 0
  for w in s:gmatch("%S+") do f[#f + 1] = math.tointeger(tonumber(w)) or -1 end
  local function n()
    at = at + 1
    local v = f[at]
    if not v or v < 0 then error("bad save") end
    return v
  end
  local good, g = pcall(function()
    assert(n() == 1)
    local g = { draw = n(), nextdraw = n(), moves = n(), played = n(), won = n(), done = n() == 1, down = {}, col = {} }
    assert((g.draw == 1 or g.draw == 3) and (g.nextdraw == 1 or g.nextdraw == 3))
    local total = 0
    local function list()
      local l = {}
      for i = 1, n() do l[i] = n() assert(l[i] < 52) end
      return l
    end
    g.stock, g.waste, g.found = list(), list(), list()
    assert(#g.found == 4)
    for i = 1, 4 do assert(g.found[i] <= 13) total = total + g.found[i] end
    total = total + #g.stock + #g.waste
    for i = 1, 7 do
      g.down[i] = n()
      g.col[i] = list()
      assert(g.down[i] <= #g.col[i])
      total = total + #g.col[i]
    end
    assert(total == 52)
    return g
  end)
  if good then G = g end
  return good
end

local function save()
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, SAVE, snapshot())
end

local function deal()
  local old = G
  local deck = {}
  for c = 0, 51 do deck[c + 1] = c end
  for i = 52, 2, -1 do
    local j = math.random(i)
    deck[i], deck[j] = deck[j], deck[i]
  end
  local nd = old and old.nextdraw or 1
  G = { draw = nd, nextdraw = nd, moves = 0, played = (old and old.played or 0), won = old and old.won or 0,
        done = false, stock = {}, waste = {}, found = { 0, 0, 0, 0 }, down = {}, col = {} }
  for i = 1, 7 do
    G.col[i], G.down[i] = {}, i - 1
    for k = 1, i do G.col[i][k] = table.remove(deck) end
  end
  G.stock = deck
  history, pick, hint, msg = {}, nil, nil, ""
end

local function to_found(c) return G.found[suit(c) + 1] == rank(c) - 1 end

local function fits_col(c, i)
  local col = G.col[i]
  local top = col[#col]
  if not top then return rank(c) == 13 end
  return #col > G.down[i] and red(top) ~= red(c) and rank(top) == rank(c) + 1
end

-- source: { "waste" } | { "found", suit 1..4 } | { "col", i, k }
local function cards_of(src)
  if src[1] == "waste" then
    local c = G.waste[#G.waste]
    return c and { c } or {}
  elseif src[1] == "found" then
    local n = G.found[src[2]]
    return n > 0 and { (n - 1) * 4 + src[2] - 1 } or {}
  end
  local out, col = {}, G.col[src[2]]
  if src[3] <= G.down[src[2]] then return out end
  for k = src[3], #col do out[#out + 1] = col[k] end
  return out
end

-- columns this source could move to (only the first empty one)
local function targets(src)
  local cs, out, empty = cards_of(src), {}, false
  if #cs == 0 then return out end
  for i = 1, 7 do
    if not (src[1] == "col" and src[2] == i) and fits_col(cs[1], i) then
      if #G.col[i] > 0 then out[#out + 1] = i
      elseif not empty and not (src[1] == "col" and src[3] == 1) then
        empty = true
        out[#out + 1] = i
      end
    end
  end
  return out
end

local function remember()
  history[#history + 1] = snapshot()
  if #history > UNDO_MAX then table.remove(history, 1) end
end

local function take(src)
  if src[1] == "waste" then table.remove(G.waste)
  elseif src[1] == "found" then G.found[src[2]] = G.found[src[2]] - 1
  else
    local i, col = src[2], G.col[src[2]]
    for k = #col, src[3], -1 do col[k] = nil end
    if G.down[i] > 0 and G.down[i] >= #col then G.down[i] = #col - 1 end   -- turn the next one up
  end
end

local function check_won()
  if G.found[1] + G.found[2] + G.found[3] + G.found[4] == 52 and not G.done then
    G.done, G.won = true, G.won + 1
  end
end

local function count_start()
  if G.moves == 0 and #history == 1 then G.played = G.played + 1 end
end

-- dest = column 1..7, or "found"
local function move(src, dest)
  local cs = cards_of(src)
  if #cs == 0 then return false end
  if dest == "found" then
    if #cs ~= 1 or src[1] == "found" or not to_found(cs[1]) then return false end
  elseif not fits_col(cs[1], dest) then return false end
  remember() count_start()
  take(src)
  if dest == "found" then G.found[suit(cs[1]) + 1] = rank(cs[1])
  else for _, c in ipairs(cs) do G.col[dest][#G.col[dest] + 1] = c end end
  G.moves = G.moves + 1
  check_won()
  return true
end

local function draw_stock()
  if #G.stock == 0 and #G.waste == 0 then return false end
  remember() count_start()
  if #G.stock == 0 then
    for k = #G.waste, 1, -1 do G.stock[#G.stock + 1] = G.waste[k] end
    G.waste = {}
  else
    for _ = 1, G.draw do
      if #G.stock > 0 then G.waste[#G.waste + 1] = table.remove(G.stock) end
    end
  end
  G.moves = G.moves + 1
  return true
end

local function undo()
  local s = table.remove(history)
  if not s then return false end
  local played, nd = G.played, G.nextdraw
  restore(s)
  if G.moves == 0 then played = math.max(0, played - 1) end   -- undone right back to the deal
  G.played, G.nextdraw = played, nd
  return true
end

local function all_face_up()
  for i = 1, 7 do if G.down[i] > 0 then return false end end
  return true
end

-- once nothing is face down the game is won: send everything home
local function finish()
  if G.done or not all_face_up() then return false end
  remember()
  for s = 1, 4 do G.found[s] = 13 end
  G.stock, G.waste = {}, {}
  for i = 1, 7 do G.col[i] = {} end
  check_won()
  return true
end

-- a tap on a card: foundation first, else the only column, else ask
local function tap_source(src)
  local cs = cards_of(src)
  if #cs == 0 then return false end
  if src[1] ~= "found" and #cs == 1 and move(src, "found") then return true end
  local t = targets(src)
  if #t == 0 then msg = "nowhere to go" return false end
  if #t == 1 then return move(src, t[1]) end
  pick = { src = src, targets = t }
  msg = "TAP A COLUMN"
  return false
end

local function find_hint()
  local function say(src, where) return { src = src, text = where } end
  local w = G.waste[#G.waste]
  for i = 1, 7 do
    local c = G.col[i][#G.col[i]]
    if c and to_found(c) then return say({ "col", i, #G.col[i] }, "to the top") end
  end
  if w and to_found(w) then return say({ "waste" }, "to the top") end
  -- moves that turn a card over, or clear a column for a king
  for i = 1, 7 do
    local k = G.down[i] + 1
    if G.col[i][k] and not (k == 1 and rank(G.col[i][k]) == 13) then
      local t = targets({ "col", i, k })
      if t[1] and (G.down[i] > 0 or #G.col[t[1]] > 0) then return say({ "col", i, k }, "to column " .. t[1]) end
    end
  end
  if w then
    local t = targets({ "waste" })
    if t[1] then return say({ "waste" }, "to column " .. t[1]) end
  end
  if #G.stock + #G.waste > 0 then return { src = { "stock" }, text = "try the stock" } end
  return nil
end

------------------------------------------------------------------ drawing (units: 240 short side)
local W, H, K, P = 240, 400, 1, true
local buttons = {}

local function R(v) return math.floor(v * K) end
local function fill(x, y, w, h, c) gfx.color(c or gfx.BLACK) gfx.fill_rect(R(x), R(y), math.max(1, R(w)), math.max(1, R(h))) end
local function box(x, y, w, h) gfx.color(gfx.BLACK) gfx.rect(R(x), R(y), R(w), R(h)) end
local function line(x0, y0, x1, y1) gfx.line(R(x0), R(y0), R(x1), R(y1)) end
local function text(x, y, t, c) gfx.color(c or gfx.BLACK) gfx.font(gfx.FONT_BOLD) gfx.text(R(x), R(y), t) end
local function centred(cx, y, t, c) text(cx - #t * 4 / K, y, t, c) end
local function rtext(rx, y, t, c) text(rx - #t * 8 / K, y, t, c) end

-- 5x7 rank letters, one number per row (bit 4 = left); "10" is 8 wide
local GLYPH = {
  ["2"] = { 14, 17, 1, 2, 4, 8, 31 }, ["3"] = { 30, 1, 1, 14, 1, 1, 30 },
  ["4"] = { 2, 6, 10, 18, 31, 2, 2 }, ["5"] = { 31, 16, 30, 1, 1, 17, 14 },
  ["6"] = { 6, 8, 16, 30, 17, 17, 14 }, ["7"] = { 31, 1, 2, 4, 8, 8, 8 },
  ["8"] = { 14, 17, 17, 14, 17, 17, 14 }, ["9"] = { 14, 17, 17, 15, 1, 2, 12 },
  ["10"] = { 158, 161, 161, 161, 161, 161, 158 },
  J = { 7, 2, 2, 2, 2, 18, 12 }, Q = { 14, 17, 17, 17, 21, 18, 13 },
  K = { 17, 18, 20, 24, 20, 18, 17 }, A = { 14, 17, 17, 31, 17, 17, 17 },
}

local function tri(x, y, ax, ay, bx, by, cx, cy)
  local d1 = (x - bx) * (ay - by) - (ax - bx) * (y - by)
  local d2 = (x - cx) * (by - cy) - (bx - cx) * (y - cy)
  local d3 = (x - ax) * (cy - ay) - (cx - ax) * (y - ay)
  return not ((d1 < 0 or d2 < 0 or d3 < 0) and (d1 > 0 or d2 > 0 or d3 > 0))
end
local function disc(x, y, cx, cy, r) return (x - cx) ^ 2 + (y - cy) ^ 2 <= r * r end

-- suit shapes in a 0..1 square
local SUIT = {
  function(x, y) return disc(x, y, .27, .60, .25) or disc(x, y, .73, .60, .25)     -- spade
      or tri(x, y, .5, 0, .04, .54, .96, .54) or tri(x, y, .5, .55, .27, 1, .73, 1) end,
  function(x, y) return disc(x, y, .27, .30, .27) or disc(x, y, .73, .30, .27)     -- heart
      or tri(x, y, .02, .40, .98, .40, .5, 1) end,
  function(x, y) return math.abs(x - .5) / .44 + math.abs(y - .5) / .52 <= 1 end,  -- diamond
  function(x, y) return disc(x, y, .5, .24, .24) or disc(x, y, .24, .60, .24)      -- club
      or disc(x, y, .76, .60, .24) or disc(x, y, .5, .55, .14) or tri(x, y, .5, .5, .28, 1, .72, 1) end,
}

local cache = {}
-- draws a 1-bit picture of w x h, test(x, y) says which pixels, in chunks of 128 bytes
local function blit(key, ux, uy, w, h, test)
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
  gfx.color(gfx.BLACK)
  for _, c in ipairs(chunks) do
    gfx.bitmap(x, y, pw, c.n, c.data)
    y = y + c.n
  end
end

local function draw_rank(name, cx, y, s)
  local g, gw = GLYPH[name], name == "10" and 8 or 5
  blit("r" .. name .. s, cx - gw * s // 2, y, gw * s, 7 * s, function(px, py)
    return (g[py // s + 1] >> (gw - 1 - px // s)) & 1 == 1
  end)
end

local function draw_suit(suit, cx, y, size)
  local f, hollow = SUIT[suit], suit == 2 or suit == 3
  local function inside(px, py)
    if px < 0 or py < 0 or px >= size or py >= size then return false end
    return f((px + 0.5) / size, (py + 0.5) / size)
  end
  blit("s" .. suit .. "_" .. size, cx - size // 2, y, size, size, function(px, py)
    if not inside(px, py) then return false end
    if not hollow then return true end
    for dx = -2, 2 do
      for dy = -2, 2 do
        if dx * dx + dy * dy <= 4 and not inside(px + dx, py + dy) then return true end
      end
    end
    return false
  end)
end

local function card_back(x, y, w, h)
  box(x, y, w, h) box(x + 1, y + 1, w - 2, h - 2)
  gfx.color(gfx.BLACK)
  for d = 6, w + h - 6, 6 do
    -- diagonal from the left/bottom edge to the top/right edge
    local x0, y0 = math.max(0, d - (h - 1)), math.min(d, h - 1)
    local x1, y1 = math.min(d, w - 1), math.max(0, d - (w - 1))
    line(x + x0, y + y0, x + x1, y + y1)
    if x0 + 1 <= x1 then line(x + x0 + 1, y + y0, x + x1, y + y1 + 1) end
  end
end

local function card_slot(x, y, w, h)
  gfx.color(gfx.BLACK)
  for i = 0, w - 1, 8 do
    local e = math.min(i + 3, w - 1)
    line(x + i, y, x + e, y) line(x + i, y + h - 1, x + e, y + h - 1)
  end
  for i = 0, h - 1, 8 do
    local e = math.min(i + 3, h - 1)
    line(x, y + i, x, y + e) line(x + w - 1, y + i, x + w - 1, y + e)
  end
end

local function button(id, x, y, w, h, label, solid, sub)
  buttons[#buttons + 1] = { id = id, x = x, y = y, w = w, h = h }
  if solid then fill(x, y, w, h) else box(x, y, w, h) box(x + 1, y + 1, w - 2, h - 2) end
  local c = solid and gfx.WHITE or gfx.BLACK
  if sub then
    centred(x + w // 2, y + h // 2 - 3, label, c)
    centred(x + w // 2, y + h // 2 + 13, sub, c)
  else
    centred(x + w // 2, y + h // 2 + 5, label, c)
  end
end

------------------------------------------------------------------ screens
local CW, CH = 31, 44
local L = {}
local function layout()
  if P then
    L = { colx = 2, coly = 72, colh = 286, down = 6, step = 16,
          stockx = 2, wastex = 35, topy = 22, foundx = 101, foundy = 22 }
  else
    L = { colx = 2, coly = 2, colh = 236, down = 5, step = 16,
          stockx = 246, wastex = 281, topy = 40, foundx = 246, foundy = 92 }
  end
end
local function colx(i) return L.colx + (i - 1) * (CW + 3) end

local function column_y(i)                        -- top of every card in column i
  local col, d = G.col[i], G.down[i]
  local up = #col - d
  local step = L.step
  if up > 1 then step = math.min(step, (L.colh - CH - d * L.down) // (up - 1)) end
  local ys, y = {}, L.coly
  for k = 1, #col do
    ys[k] = y
    y = y + (k <= d and L.down or step)
  end
  return ys
end

local function empty_slot(x, y, label, s)
  card_slot(x, y, CW, CH)
  if s then draw_suit(s, x + CW // 2, y + 14, 15)
  elseif label then centred(x + CW // 2 + 1, y + 27, label) end
end

local function card_at(x, y, c, marked, lift)
  fill(x, y, CW, CH, gfx.WHITE)
  box(x, y, CW, CH)
  local s = suit(c) + 1
  local name = NAME[rank(c)]
  draw_rank(name, x + (name == "10" and 10 or 8), y + 2, 2)
  draw_suit(s, x + CW - 7, y + 3, 11)
  draw_suit(s, x + CW // 2, y + 21, 19)
  if marked then
    box(x + 1, y + 1, CW - 2, CH - 2) box(x + 2, y + 2, CW - 4, CH - 4)
  end
end

local function marked(kind, i, k)
  local src = (pick and pick.src) or (hint and hint.src)
  if not src or src[1] ~= kind then return false end
  if kind == "col" then return src[2] == i and k >= src[3] end
  if kind == "found" then return src[2] == i end
  return true
end

local function zone(id, x, y, w, h) buttons[#buttons + 1] = { id = id, x = x, y = y, w = w, h = h } end

local function draw_table()
  -- stock and waste
  local sx, wx, ty = L.stockx, L.wastex, L.topy
  if #G.stock > 0 then
    card_back(sx, ty, CW, CH)
    fill(sx + 6, ty + 14, 19, 17, gfx.WHITE)
    centred(sx + 16, ty + 27, tostring(#G.stock))
  else empty_slot(sx, ty, #G.waste > 0 and "<<" or "") end
  if marked("stock") then fill(sx, ty + CH + 1, CW, 3) end
  zone("stock", sx - 2, ty - 2, CW + 3, CH + 4)
  local nw = #G.waste
  if nw == 0 then empty_slot(wx, ty)
  else
    local show = G.draw == 3 and math.min(3, nw) or 1
    for k = show - 1, 0, -1 do
      card_at(wx + (show - 1 - k) * 17, ty, G.waste[nw - k], k == 0 and marked("waste"))
    end
  end
  zone("waste", wx, ty - 2, CW + (G.draw == 3 and 34 or 1), CH + 4)
  -- foundations
  for s = 1, 4 do
    local x = L.foundx + (s - 1) * (CW + 3)
    local n = G.found[s]
    if n == 0 then empty_slot(x, L.foundy, nil, s)
    else card_at(x, L.foundy, (n - 1) * 4 + s - 1, marked("found", s)) end
    zone("f" .. s, x - 1, L.foundy - 2, CW + 3, CH + 4)
  end
  -- columns
  for i = 1, 7 do
    local x, col, ys = colx(i), G.col[i], column_y(i)
    if #col == 0 then empty_slot(x, L.coly, "K") end
    for k, c in ipairs(col) do
      if k <= G.down[i] then card_back(x, ys[k], CW, k == #col and CH or L.down + 1)
      else card_at(x, ys[k], c, marked("col", i, k)) end
    end
  end
  local note = msg
  if hint then note = hint.text end
  local mid = G.done
  if P then
    text(4, 13, "SOLITAIRE")
    centred(140, 13, note ~= "" and note:sub(1, 13) or (G.moves .. " MOVES"))
    rtext(236, 13, "MENU")
    fill(0, 18, 240, 2)
    zone("menu", 192, 0, 48, 20)
    local newx = (not G.done and all_face_up()) and "finish" or "new"
    button("undo", 4, 362, 74, 36, "UNDO")
    button("hint", 83, 362, 74, 36, "HINT")
    button(newx, 162, 362, 74, 36, newx == "finish" and "FINISH" or (confirm_new and "SURE?" or "NEW"), newx == "finish")
  else
    fill(240, 0, 2, 240)
    text(246, 13, G.moves .. " MOVES")
    rtext(396, 13, "MENU")
    zone("menu", 345, 0, 55, 22)
    centred(320, 30, note:sub(1, 19))
    local newx = (not G.done and all_face_up()) and "finish" or "new"
    button("undo", 246, 146, 74, 42, "UNDO")
    button("hint", 324, 146, 74, 42, "HINT")
    button(newx, 246, 194, 152, 42, newx == "finish" and "FINISH" or (confirm_new and "SURE?" or "NEW"), newx == "finish")
  end
  if mid then
    local x, y = P and 40 or 40, P and 160 or 90
    fill(x, y, 160, 70, gfx.WHITE) box(x, y, 160, 70) box(x + 2, y + 2, 156, 66)
    centred(x + 80, y + 28, "YOU WIN")
    centred(x + 80, y + 52, G.moves .. " MOVES")
  end
end

local function draw_menu()
  local x, w, cx = P and 8 or 82, P and 224 or 236, P and 120 or 200
  local y = P and 14 or 0
  local h = P and 44 or 32
  centred(cx, y + 18, "SOLITAIRE")
  fill(x, y + 26, w, 3)
  local half = (w - 4) // 2
  local r = y + (P and 60 or 48)
  text(x, r - 6, "CARDS PER DRAW (next deal)")
  button("d1", x, r, half, h, "DRAW 1", G.nextdraw == 1)
  button("d3", x + half + 4, r, half, h, "DRAW 3", G.nextdraw == 3)
  centred(cx, r + h + 24, "WON " .. G.won .. " OF " .. G.played)
  button("resume", x, P and 292 or 146, w, h + 2, "RESUME", true)
  button("newgame", x, P and 346 or 196, half, h, confirm_new and "SURE?" or "NEW GAME")
  button("quit", x + half + 4, P and 346 or 196, half, h, "QUIT")
end

local function draw()
  W, H = gfx.size()
  P, K = H > W, math.min(W, H) / 240
  layout()
  buttons = {}
  gfx.clear(gfx.WHITE)
  if screen == "menu" then draw_menu() else draw_table() end
  gfx.present()
end

------------------------------------------------------------------ main loop
local function in_progress() return not G.done and G.moves > 0 end

local function do_action(id)
  local was_confirm = confirm_new
  confirm_new = false
  if screen == "menu" then
    if id == "d1" or id == "d3" then G.nextdraw = id == "d1" and 1 or 3
    elseif id == "resume" then screen = "table"
    elseif id == "quit" then quit = true return
    elseif id == "newgame" then
      if in_progress() and not was_confirm then confirm_new = true
      else deal() screen = "table" end
    else return end
    save() draw()
    return
  end
  local col, k = id:match("^c(%d):(%d+)$")
  col, k = tonumber(col), tonumber(k)
  hint, msg = nil, ""
  if pick then                                   -- waiting for you to choose a column
    local p = pick
    pick = nil
    for _, t in ipairs(p.targets) do
      if col == t then move(p.src, t) end
    end
    save() draw()
    return
  end
  if id == "menu" then screen = "menu"
  elseif id == "undo" then if not undo() then msg = "no more undo" end
  elseif id == "new" then
    if in_progress() and not was_confirm then confirm_new = true else deal() end
  elseif G.done then
    draw()
    return
  elseif id == "stock" then draw_stock()
  elseif id == "waste" then tap_source({ "waste" })
  elseif id == "hint" then
    hint = find_hint()
    if not hint then msg = "no moves left" end
  elseif id == "finish" then finish()
  elseif id:match("^f%d$") then tap_source({ "found", tonumber(id:sub(2)) })
  elseif col and k > 0 then
    if k > G.down[col] then tap_source({ "col", col, k }) end
  end
  save()
  draw()
end

-- what was touched: buttons first, then the card in a column
local function hit(x, y)
  for _, b in ipairs(buttons) do
    if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then return b.id end
  end
  if screen == "menu" or y < L.coly or y > L.coly + L.colh then return end
  for i = 1, 7 do
    if x >= colx(i) - 1 and x < colx(i) + CW + 2 then
      local ys, found = column_y(i), 0
      for k = 1, #ys do if y >= ys[k] then found = k end end
      if found == #ys and found > 0 and y > ys[found] + CH + 12 and not pick then return end
      return "c" .. i .. ":" .. found
    end
  end
end

local KEYS = { [32] = "stock", [117] = "undo", [104] = "hint", [110] = "new", [102] = "finish",
  [119] = "waste", [109] = "menu", [27] = "menu" }
local MENU_KEYS = { [49] = "d1", [51] = "d3", [10] = "resume", [32] = "resume", [27] = "resume",
  [110] = "newgame", [113] = "quit" }

local function key_action(ch)
  if screen == "menu" then return MENU_KEYS[ch] end
  if ch >= 49 and ch <= 55 then                  -- 1-7: that column
    local i = ch - 48
    if pick then return "c" .. i .. ":" .. #G.col[i] end
    if #G.col[i] == 0 then return end
    for k = G.down[i] + 1, #G.col[i] do           -- the longest part that can move
      if #targets({ "col", i, k }) > 0 then return "c" .. i .. ":" .. k end
    end
    return "c" .. i .. ":" .. #G.col[i]
  end
  return KEYS[ch]
end

local function load()
  local ok, s = pcall(storage.read_file, SAVE, 2048)
  return ok and type(s) == "string" and restore(s)
end

local function main()
  math.randomseed(now())
  if not load() then deal() end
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
      if x >= 5 * K then                          -- narrow margin: the first column is at the edge
        local id = hit(x / K, y / K)
        if id then last = now() do_action(id) end
      end
    end
    local ch = gfx.getch(0)
    if ch and type(ch) ~= "number" then ch = string.byte(ch) end
    if ch and not quit then
      local id = key_action(ch)
      if id then last = now() do_action(id) end
    end
  end
  save()
end

if rawget(_G, "SOL_TEST") then
  _G.sol = { deal = deal, move = move, draw_stock = draw_stock, undo = undo, finish = finish, targets = targets,
    tap_source = tap_source, find_hint = find_hint, snapshot = snapshot, restore = restore, save = save,
    load = load, main = main, draw = draw, get = function() return G end, set_screen = function(s) screen = s end,
    clear_pick = function() pick = nil end }
  return
end

gfx.begin()
local ok, err = pcall(main)
gfx["end"]()
if not ok then error(err) end
