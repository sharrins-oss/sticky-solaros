-- Cribbage for SolarOS: you against the Sticky, to 121 or 61. Run:  lua /crib.lua
-- v1 (4 Dec). Mock tested only, UNTESTED on the device.
-- Touch: tap two cards then THROW, then tap a card to peg it. At each count choose to count it
-- yourself or have it counted. MENU top right. Swipe in from the left edge to save and quit.
-- Keys: 1-6 pick a card, Enter confirm, arrows change your count, a = count for me, m = menu.
local solaros = require("solaros")
local gfx, input, storage = solaros.gfx, solaros.input, solaros.storage
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }

------------------------------------------------------------------ scoring
-- card 0..51: rank = c // 4 + 1 (1 = ace .. 13 = king), suit = c % 4 (spade, heart, diamond, club)
local function rank(c) return c // 4 + 1 end
local function value(c) return math.min(10, c // 4 + 1) end
local NAME = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }

local cnt, h5, mask_sum = {}, {}, {}

-- points for a four card hand plus the cut. With lines (a table) also lists each score.
local function score_show(hand, cut, is_crib, lines)
  local total = 0
  local function add(label, pts)
    total = total + pts
    if lines then lines[#lines + 1] = { label, pts } end
  end
  for i = 1, 4 do h5[i] = hand[i] end
  h5[5] = cut
  local function names(list)
    local t = {}
    for _, c in ipairs(list) do t[#t + 1] = NAME[rank(c)] end
    return table.concat(t, " ")
  end
  -- fifteens: every subset
  mask_sum[0] = 0
  local bit = 1
  for i = 1, 5 do
    local v = value(h5[i])
    for m = 0, bit - 1 do
      local s = mask_sum[m] + v
      mask_sum[m + bit] = s
      if s == 15 then
        if lines then
          local set = {}
          for k = 1, 5 do if ((m + bit) >> (k - 1)) & 1 == 1 then set[#set + 1] = h5[k] end end
          add("15: " .. names(set), 2)
        else total = total + 2 end
      end
    end
    bit = bit * 2
  end
  -- pairs
  for r = 1, 13 do cnt[r] = 0 end
  for i = 1, 5 do cnt[rank(h5[i])] = cnt[rank(h5[i])] + 1 end
  for r = 1, 13 do
    local n = cnt[r]
    if n == 2 then add("PAIR OF " .. NAME[r] .. "s", 2)
    elseif n == 3 then add("THREE " .. NAME[r] .. "s", 6)
    elseif n == 4 then add("FOUR " .. NAME[r] .. "s", 12) end
  end
  -- runs (only one run length is possible in five cards)
  local r = 1
  while r <= 13 do
    local len, ways = 0, 1
    while r + len <= 13 and cnt[r + len] > 0 do
      ways = ways * cnt[r + len]
      len = len + 1
    end
    if len >= 3 then
      local label = "RUN " .. NAME[r] .. "-" .. NAME[r + len - 1]
      if ways > 1 then label = label .. " x" .. ways end
      add(label, len * ways)
    end
    r = r + len + 1
  end
  -- flush: four in hand counts (not in the crib), five always does
  local s = hand[1] % 4
  if hand[2] % 4 == s and hand[3] % 4 == s and hand[4] % 4 == s then
    if cut % 4 == s then add("FLUSH OF 5", 5)
    elseif not is_crib then add("FLUSH OF 4", 4) end
  end
  for i = 1, 4 do
    if rank(hand[i]) == 11 and hand[i] % 4 == cut % 4 then add("HIS NOB", 1) end
  end
  return total
end

-- points for the last card just added to the pile; returns points and what made them
local function score_peg(pile, count)
  local n, pts, why = #pile, 0, {}
  if count == 15 then pts = pts + 2 why[#why + 1] = "fifteen" end
  if count == 31 then pts = pts + 2 why[#why + 1] = "thirty one" end
  local same = 1
  while same < n and rank(pile[n - same]) == rank(pile[n]) do same = same + 1 end
  if same >= 2 then
    pts = pts + ({ 0, 2, 6, 12 })[same]
    why[#why + 1] = ({ "", "a pair", "three of a kind", "four of a kind" })[same]
  end
  for len = n, 3, -1 do
    local lo, hi, seen, ok = 14, 0, 0, true
    for i = n - len + 1, n do
      local r = rank(pile[i])
      if (seen >> r) & 1 == 1 then ok = false break end
      seen = seen | (1 << r)
      lo, hi = math.min(lo, r), math.max(hi, r)
    end
    if ok and hi - lo == len - 1 then
      pts = pts + len
      why[#why + 1] = "run of " .. len
      break
    end
  end
  return pts, table.concat(why, ", ")
end

------------------------------------------------------------------ game
local DIR, SAVE = "/crib", "/crib/save.txt"
local IDLE_SLOW, QUIT_AFTER = 45000, 300000
local NOCARD = 99
local G
local screen = "menu"                 -- "menu" or "table"
local log1, log2 = "", ""             -- the last two things that happened
local picked = {}                     -- cards chosen for the crib (positions in hand)
local quit, confirm_new = false, false

local function now() return math.floor(solaros.time.uptime_ms()) end
local function say(t) log1, log2 = log2, t end
local function who(i) return i == 1 and "You" or "Sticky" end

local function new_game(old)
  G = { target = old and old.target or 121, muggins = old and old.muggins or false,
        wins = old and old.wins or { 0, 0 }, active = false, phase = "discard", dealer = 1,
        score = { 0, 0 }, prev = { 0, 0 }, hand = { {}, {} }, kept = { {}, {} }, crib = {},
        cut = NOCARD, deck = {}, pile = {}, count = 0, reset = false, turn = 1, last = 1,
        show = 1, step = 1, claim = 0, winner = 0 }
end

-- peg points; true if that wins the game
local function peg(i, pts)
  if pts <= 0 or G.phase == "over" then return G.phase == "over" end
  G.prev[i] = G.score[i]
  G.score[i] = math.min(G.target, G.score[i] + pts)
  if G.score[i] >= G.target then
    G.phase, G.winner, G.active = "over", i, false
    G.wins[i] = G.wins[i] + 1
    return true
  end
  return false
end

local function deal()
  G.deck = {}
  for c = 0, 51 do G.deck[c + 1] = c end
  for i = 52, 2, -1 do
    local j = math.random(i)
    G.deck[i], G.deck[j] = G.deck[j], G.deck[i]
  end
  G.hand, G.kept, G.crib, G.pile = { {}, {} }, { {}, {} }, {}, {}
  for _ = 1, 6 do
    for i = 1, 2 do G.hand[i][#G.hand[i] + 1] = table.remove(G.deck) end
  end
  table.sort(G.hand[1])
  G.cut, G.count, G.reset, G.show, G.step, G.claim = NOCARD, 0, false, 1, 1, 0
  G.phase, G.active = "discard", true
  picked = {}
  log1, log2 = "", G.dealer == 1 and "Your crib." or "Sticky's crib."
end

local function start_game()
  new_game(G)
  G.dealer = math.random(2)
  deal()
end

------------------------------------------------------------------ the computer's choices
-- rough worth of two cards in a crib
local function crib_worth(a, b)
  local ra, rb, w = rank(a), rank(b), 0
  if ra == rb then w = w + 2.5 end
  if value(a) + value(b) == 15 then w = w + 2 end
  if ra == 5 then w = w + 2 end
  if rb == 5 then w = w + 2 end
  local d = math.abs(ra - rb)
  if d == 1 then w = w + 1 elseif d == 2 then w = w + 0.5 end
  if a % 4 == b % 4 then w = w + 0.2 end
  return w
end

-- positions (in the six card hand) of the two cards to throw. Uses only that hand.
local function choose_discard(six, my_crib)
  local have = {}
  for _, c in ipairs(six) do have[c] = true end
  local best, bi, bj = -1e9, 1, 2
  local keep = {}
  for i = 1, 5 do
    for j = i + 1, 6 do
      local n = 0
      for k = 1, 6 do if k ~= i and k ~= j then n = n + 1 keep[n] = six[k] end end
      local sum = 0
      for cut = 0, 51 do
        if not have[cut] then sum = sum + score_show(keep, cut, false) end
      end
      local v = sum / 46 + (my_crib and 1 or -1) * crib_worth(six[i], six[j])
      if v > best then best, bi, bj = v, i, j end
    end
  end
  return bi, bj
end

local function playable(i)
  for _, c in ipairs(G.hand[i]) do
    if value(c) + (G.reset and 0 or G.count) <= 31 then return true end
  end
  return false
end

local function choose_peg()
  local hand = G.hand[2]
  local base = G.reset and 0 or G.count
  local best, at = -1e9, nil
  local pile = {}
  if not G.reset then for i, c in ipairs(G.pile) do pile[i] = c end end
  for k, c in ipairs(hand) do
    local total = base + value(c)
    if total <= 31 then
      pile[#pile + 1] = c
      local v = score_peg(pile, total) * 3
      pile[#pile] = nil
      if total == 5 or total == 21 then v = v - 2.5 end   -- a ten card scores off these
      if total < 5 then v = v + 1 end
      if #pile == 0 and value(c) == 5 then v = v - 2 end
      v = v + value(c) * 0.05 + math.random() * 0.4
      if v > best then best, at = v, k end
    end
  end
  return at
end

------------------------------------------------------------------ play
local function throw(mine)            -- mine = two positions in your hand
  local a, b = choose_discard(G.hand[2], G.dealer == 2)
  for i, pos in ipairs({ { mine[1], mine[2] }, { a, b } }) do
    local h = G.hand[i]
    local x, y = math.max(pos[1], pos[2]), math.min(pos[1], pos[2])
    G.crib[#G.crib + 1] = table.remove(h, x)
    G.crib[#G.crib + 1] = table.remove(h, y)
    G.kept[i] = {}
    for k, c in ipairs(h) do G.kept[i][k] = c end
  end
  G.cut = table.remove(G.deck)
  G.phase, G.turn, G.count, G.pile, G.reset = "peg", 3 - G.dealer, 0, {}, false
  G.last = G.turn
  say("Cut is the " .. NAME[rank(G.cut)] .. ".")
  if rank(G.cut) == 11 then
    say(who(G.dealer) .. (G.dealer == 1 and " get" or " gets") .. " 2 for his heels.")
    peg(G.dealer, 2)
  end
end

local function end_series()
  G.reset = true
  G.count = 0
end

local function play(i, at)
  local c = G.hand[i][at]
  if not c or G.phase ~= "peg" or G.turn ~= i then return false end
  if not G.reset and G.count + value(c) > 31 then return false end
  if G.reset then G.pile, G.count, G.reset = {}, 0, false end
  table.remove(G.hand[i], at)
  G.pile[#G.pile + 1] = c
  G.count = G.count + value(c)
  G.last = i
  local count = G.count
  local pts, why = score_peg(G.pile, count)
  say(who(i) .. (i == 1 and " play " or " plays ") .. NAME[rank(c)] .. ". Count " .. count .. ".")
  if pts > 0 then
    say(who(i) .. " +" .. pts .. " " .. why)
    if peg(i, pts) then return true end
  end
  local other = 3 - i
  if count == 31 then
    end_series()
    G.turn = other
  elseif playable(other) then
    G.turn = other
  elseif playable(i) then
    if #G.hand[other] > 0 then say("Go. " .. who(i) .. (i == 1 and " play on." or " plays on.")) end
    G.turn = i
  else
    say(who(i) .. " +1 for " .. ((#G.hand[1] + #G.hand[2] == 0) and "last card" or "go"))
    if peg(i, 1) then return true end
    end_series()
    G.turn = other
  end
  if #G.hand[1] + #G.hand[2] == 0 then
    G.phase = "pegged"
  elseif #G.hand[G.turn] == 0 then
    G.turn = 3 - G.turn
  end
  return true
end

-- the three counts: pone's hand, dealer's hand, dealer's crib
local function show_info(n)
  local owner = n == 1 and 3 - G.dealer or G.dealer
  local cards = n == 3 and G.crib or G.kept[owner]
  return owner, cards, n == 3
end

local function show_total(n, lines)
  local _, cards, is_crib = show_info(n)
  return score_show(cards, G.cut, is_crib, lines)
end

local function begin_show(n)
  G.phase, G.show, G.claim = "show", n, 0
  G.step = show_info(n) == 1 and 1 or 2      -- 1 = you may count, 2 = worked answer
end

local function finish_show()
  local owner = show_info(G.show)
  local real = show_total(G.show)
  local got, miss = real, 0
  if owner == 1 and G.muggins and G.claim >= 0 and G.step == 3 and G.claim < real then
    got, miss = G.claim, real - G.claim
  end
  if peg(owner, got) then return end
  if miss > 0 and peg(2, miss) then return end
  if G.show < 3 then begin_show(G.show + 1)
  else
    G.dealer = 3 - G.dealer
    deal()
  end
end

------------------------------------------------------------------ save
local function save()
  local t = {}
  local function n(v) t[#t + 1] = v end
  local function list(l) n(#l) for _, v in ipairs(l) do n(v) end end
  local PH = { discard = 1, peg = 2, pegged = 3, show = 4, over = 5 }
  n(1) n(G.target) n(G.muggins and 1 or 0) n(G.wins[1]) n(G.wins[2]) n(G.active and 1 or 0)
  n(PH[G.phase]) n(G.dealer) n(G.score[1]) n(G.score[2]) n(G.prev[1]) n(G.prev[2])
  n(G.cut) n(G.count) n(G.reset and 1 or 0) n(G.turn) n(G.last) n(G.show) n(G.step) n(G.claim) n(G.winner)
  list(G.hand[1]) list(G.hand[2]) list(G.kept[1]) list(G.kept[2]) list(G.crib) list(G.deck) list(G.pile)
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, SAVE, table.concat(t, " "))
end

local function load()
  local ok, s = pcall(storage.read_file, SAVE, 2048)
  if not ok or type(s) ~= "string" then return false end
  local f, at = {}, 0
  for w in s:gmatch("%S+") do f[#f + 1] = math.tointeger(tonumber(w)) or -1 end
  local function n()
    at = at + 1
    local v = f[at]
    if not v or v < 0 then error("bad save") end
    return v
  end
  local function list()
    local l = {}
    for i = 1, n() do l[i] = n() assert(l[i] < 52) end
    return l
  end
  local good = pcall(function()
    assert(n() == 1)
    G.target, G.muggins, G.wins, G.active = n(), n() == 1, { n(), n() }, n() == 1
    G.phase = assert(({ "discard", "peg", "pegged", "show", "over" })[n()])
    G.dealer, G.score, G.prev = n(), { n(), n() }, { n(), n() }
    G.cut, G.count, G.reset, G.turn, G.last = n(), n(), n() == 1, n(), n()
    G.show, G.step, G.claim, G.winner = n(), n(), n(), n()
    G.hand = { list(), list() }
    G.kept = { list(), list() }
    G.crib, G.deck, G.pile = list(), list(), list()
    assert((G.target == 61 or G.target == 121) and (G.dealer == 1 or G.dealer == 2))
    assert(G.turn == 1 or G.turn == 2)
  end)
  if not good then new_game() end
  return good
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
  ["0"] = { 14, 17, 19, 21, 25, 17, 14 }, ["1"] = { 4, 12, 4, 4, 4, 4, 14 },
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
local function card_at(x, y, w, h, c)
  fill(x, y, w, h, gfx.WHITE)
  gfx.color(gfx.BLACK)
  line(x + 3, y, x + w - 4, y) line(x + w - 4, y, x + w - 1, y + 3)
  line(x + w - 1, y + 3, x + w - 1, y + h - 4) line(x + w - 1, y + h - 4, x + w - 4, y + h - 1)
  line(x + w - 4, y + h - 1, x + 3, y + h - 1) line(x + 3, y + h - 1, x, y + h - 4)
  line(x, y + h - 4, x, y + 3) line(x, y + 3, x + 3, y)
  local r, cx = rank(c), x + w // 2
  local big = w >= 44 and h >= 60
  local s = big and 3 or 2
  local size = big and 21 or 15
  local court = r > 10
  local gap = big and 4 or 2
  local top = y + math.max(3, (h - 7 * s - size - gap) // 2)
  if court and h >= 60 then                       -- a little crown and frame for J Q K
    box(x + 3, y + 3, w - 6, h - 6)
    top = y + 13
    if not big then top = y + 15 end
    for i = -1, 1 do
      for k = 0, 3 do fill(cx + i * 7 - k // 2, y + 5 + k, 1 + (k // 2) * 2, 1) end
    end
    fill(cx - 9, y + 9, 19, 2)
  end
  draw_rank(NAME[r], cx, top, s)
  draw_suit(c % 4 + 1, cx, top + 7 * s + gap, size)
end

local function board(oy)
  -- 3 rows of 40 holes, two lanes each, and one finishing hole
  local function pos(n, lane)
    if n > 120 then return 230, oy + 2 * 17 + 5 + lane * 6 end
    local k, row = (n - 1) % 40, (n - 1) // 40
    local x = 5 + k * 5 + (k // 5) * 3
    if row == 1 then x = 226 - x end
    return x, oy + row * 17 + 5 + lane * 6
  end
  for lane = 0, 1 do
    for n = 1, 120 do
      local x, y = pos(n, lane)
      fill(x - 1, y - 1, 2, 2)
    end
    local x, y = pos(121, lane)
    box(x - 3, y - 3, 6, 6)
  end
  for row = 0, 2 do fill(2, oy + row * 17 + 15, 224, 1) end
  if G.target == 61 then                           -- finish line after hole 61
    local x = pos(61, 0)
    fill(x - 3, oy + 17 + 1, 1, 13)
  end
  for i = 1, 2 do
    for _, n in ipairs({ G.prev[i], G.score[i] }) do
      local x, y = pos(math.max(1, n), i - 1)
      if n > 0 then
        if i == 1 then fill(x - 2, y - 2, 5, 5)
        else fill(x - 3, y - 3, 7, 7) fill(x - 1, y - 1, 3, 3, gfx.WHITE) end
      end
    end
  end
end

local L                                              -- layout for this orientation
local function layout()
  if P then
    L = { board = 22, scores = 86, top = 93, pile = 142, pilew = 228, bar = 196, msg = 232,
          hand = 252, side = 0, sidew = 240, cx = 120, b1 = 350, bh = 44 }
  else
    L = { board = 2, scores = 66, top = 72, pile = 118, pilew = 228, bar = 22, msg = 66,
          hand = 168, side = 242, sidew = 156, cx = 320, b1 = 190, bh = 46 }
  end
end

local function header()
  if P then
    text(4, 13, "CRIBBAGE")
    centred(138, 13, G.dealer == 1 and "YOUR CRIB" or "ITS CRIB")
    rtext(236, 13, "MENU")
    fill(0, 18, 240, 2)
    buttons[#buttons + 1] = { id = "menu", x = 185, y = 0, w = 55, h = 22 }
  else
    fill(237, 0, 2, 240)
    text(244, 13, G.dealer == 1 and "YOUR CRIB" or "ITS CRIB")
    rtext(396, 13, "MENU")
    buttons[#buttons + 1] = { id = "menu", x = 345, y = 0, w = 55, h = 22 }
  end
  board(L.board)
  text(4, L.scores, "YOU " .. G.score[1])
  centred(120, L.scores, "TO " .. G.target)
  rtext(232, L.scores, "STICKY " .. G.score[2])
end

local function side_text(y, t) centred(L.cx, y, t:sub(1, L.sidew // 8)) end

local function messages(y)
  -- long lines wrap to two on the narrow landscape panel
  local max = L.sidew // 8
  for _, t in ipairs({ log1, log2 }) do
    if #t > max then
      local cut = max
      while cut > 1 and t:sub(cut, cut) ~= " " do cut = cut - 1 end
      centred(L.cx, y, t:sub(1, cut)) y = y + 14
      centred(L.cx, y, t:sub(cut + 1, cut + max)) y = y + 14
    elseif t ~= "" then centred(L.cx, y, t) y = y + 14 end
  end
end

local function row_of(cards, y, w, h, gap, cx)
  local total = #cards * w + (#cards - 1) * gap
  local x = cx - total // 2
  local at = {}
  for k, c in ipairs(cards) do
    at[k] = x + (k - 1) * (w + gap)
    card_at(at[k], y, w, h, c)
  end
  return at
end

local function draw_hand(lift)
  local h = G.hand[1]
  local n = #h
  if n == 0 then return end
  local w, gap = 48, 8
  if n == 6 then w, gap = 36, 3 elseif n == 5 then w, gap = 42, 4 end
  local ch = P and 70 or 66
  local x = 120 - (n * w + (n - 1) * gap) // 2
  for k, c in ipairs(h) do
    local cx = x + (k - 1) * (w + gap)
    local up = 0
    if lift and (picked[1] == k or picked[2] == k) then up = 9 end
    card_at(cx, L.hand - up, w, ch, c)
    if up > 0 then fill(cx, L.hand - up + ch + 2, w, 4) end
    buttons[#buttons + 1] = { id = "c" .. k, x = cx - gap // 2, y = L.hand - 10, w = w + gap, h = ch + 14 }
  end
end

local function draw_discard()
  card_back(8, L.top + 2, 28, 40)
  text(44, L.top + 26, "STICKY HOLDS 6")
  box(4, L.pile - 2, L.pilew + 4, 52)
  centred(116, L.pile + 20, G.dealer == 1 and "PICK 2 FOR YOUR CRIB" or "PICK 2 FOR ITS CRIB")
  centred(116, L.pile + 38, #picked .. " of 2 chosen")
  draw_hand(true)
  messages(P and 232 - 20 or L.msg)
  if #picked == 2 then
    button("throw", L.side + 4, L.b1, L.sidew - 8, L.bh, "THROW TO CRIB", true)
  end
end

local function draw_peg()
  for k = 1, #G.hand[2] do card_back(6 + (k - 1) * 18, L.top + 2, 22, 36) end
  if #G.hand[2] == 0 then text(8, L.top + 24, "STICKY IS OUT") end
  text(150, L.top + 24, "CUT")
  card_at(180, L.top, 34, 44, G.cut)
  box(4, L.pile - 3, L.pilew + 4, 52)
  local n = #G.pile
  if n > 0 then
    local w = 32
    local step = math.min(35, n > 1 and (220 - w) // (n - 1) or 35)
    for k, c in ipairs(G.pile) do card_at(8 + (k - 1) * step, L.pile, w, 46, c) end
  else
    centred(116, L.pile + 26, "your lead")
  end
  local count = "COUNT " .. (G.reset and 0 or G.count)
  fill(L.side + 4, L.bar, L.sidew - 8, 20)
  text(L.side + 10, L.bar + 15, count, gfx.WHITE)
  if G.phase == "peg" and G.turn == 1 then rtext(L.side + L.sidew - 10, L.bar + 15, "YOU", gfx.WHITE) end
  messages(L.msg)
  draw_hand(false)
  if G.phase == "pegged" then
    button("next", L.side + 4, L.b1, L.sidew - 8, L.bh, "COUNT HANDS", true)
  elseif P and G.turn == 1 then
    centred(120, 366, "tap a card to play it")
  end
end

local SHOW_NAME = { "HAND", "HAND", "CRIB" }
local function show_cards(y)
  local _, cards = show_info(G.show)
  local x = P and 8 or 6
  for k, c in ipairs(cards) do card_at(x + (k - 1) * 43, y, 40, 60, c) end
  fill(x + 173, y, 3, 60)
  card_at(x + 180, y, 40, 60, G.cut)
  text(x + 184, y + 72, "CUT")
end

local function draw_show()
  local owner = show_info(G.show)
  local title = (owner == 1 and "YOUR " or "STICKY'S ") .. SHOW_NAME[G.show]
  local y = P and 95 or 82
  text(8, y + 6, title)
  show_cards(y + 11)
  local x, w, cx = L.side + 4, L.sidew - 8, L.cx
  if G.step == 1 then
    if P then centred(120, 194, "YOUR COUNT") else centred(cx, 34, "YOUR COUNT") end
    local s = tostring(G.claim)
    local ny = P and 202 or 44
    local dx = cx - (#s - 1) * 15
    for i = 1, #s do draw_rank(s:sub(i, i), dx + (i - 1) * 30, ny, 5) end
    local by = P and 246 or 88
    local bw = (w - 12) // 4
    for k, b in ipairs({ { "dn", "-1" }, { "up1", "+1" }, { "up2", "+2" }, { "up5", "+5" } }) do
      button(b[1], x + (k - 1) * (bw + 4), by, bw, P and 44 or 40, b[2])
    end
    button("check", x, P and 298 or 136, w, P and 46 or 46, "CHECK MY COUNT", true)
    button("auto", x, P and 350 or 188, w, 44, "COUNT IT FOR ME")
    return
  end
  local lines = {}
  local total = show_total(G.show, lines)
  local y0 = P and 182 or 22
  local head = (owner == 1 and "YOU PEG " or "STICKY PEGS ") .. total
  if G.step == 3 then
    if G.claim == total then head = "SPOT ON: " .. total
    else head = (P and "YOU SAID " or "SAID ") .. G.claim .. (P and ". IT IS " or ", IT IS ") .. total end
  end
  fill(x, y0, w, 20)
  centred(cx, y0 + 15, head:sub(1, w // 8), gfx.WHITE)
  local room = 9
  local shown = lines
  if #lines > room then                            -- too many to list: lump the fifteens together
    shown = {}
    local f = 0
    for _, l in ipairs(lines) do
      if l[1]:sub(1, 3) == "15:" then f = f + 1 else shown[#shown + 1] = l end
    end
    if f > 0 then table.insert(shown, 1, { f .. " x FIFTEEN", f * 2 }) end
  end
  local ly = y0 + 33
  for _, l in ipairs(shown) do
    text(x + 4, ly, l[1]:sub(1, w // 8 - 4))
    rtext(x + w - 4, ly, tostring(l[2]))
    ly = ly + 13
  end
  if #shown == 0 then side_text(ly, "nothing") ly = ly + 13 end
  fill(x, ly - 7, w, 2)
  text(x + 4, ly + 9, "TOTAL")
  rtext(x + w - 4, ly + 9, tostring(total))
  local got = total
  if G.step == 3 and G.muggins and G.claim < total then got = G.claim end
  local label = "PEG " .. got
  if got < total then label = label .. ", ITS " .. (total - got) end
  button("next", x, P and 350 or 190, w, 44, label, true)
end

local function draw_over()
  local y = P and 120 or 100
  fill(L.side + 4, y, L.sidew - 8, 34)
  centred(L.cx, y + 22, G.winner == 1 and "YOU WIN" or "STICKY WINS", gfx.WHITE)
  local loser = G.score[3 - G.winner]
  if loser <= (G.target == 121 and 90 or 45) then side_text(y + 56, "A SKUNK!") end
  side_text(y + 80, "GAMES  YOU " .. G.wins[1] .. "  IT " .. G.wins[2])
  button("again", L.side + 4, L.b1, L.sidew - 8, L.bh, "NEW GAME", true)
end

local function draw_menu()
  local x, w, cx = P and 8 or 82, P and 224 or 236, P and 120 or 200
  local y = P and 14 or 0
  centred(cx, y + 18, "CRIBBAGE")
  fill(x, y + 26, w, 3)
  local half = (w - 4) // 2
  local h = P and 40 or 28
  local gap = P and 66 or 46
  local r = y + (P and 56 or 46)
  text(x, r - 6, "GAME TO")
  button("t61", x, r, half, h, "61", G.target == 61)
  button("t121", x + half + 4, r, half, h, "121", G.target == 121)
  r = r + gap
  text(x, r - 6, "MUGGINS: IT TAKES MISSES")
  button("m0", x, r, half, h, "OFF", not G.muggins)
  button("m1", x + half + 4, r, half, h, "ON", G.muggins)
  r = r + h + 18
  centred(cx, r, "GAMES  YOU " .. G.wins[1] .. "  STICKY " .. G.wins[2])
  if P then
    centred(cx, r + 22, log2)
    button("deal", x, 296, w, 46, G.active and "RESUME" or "DEAL", true)
    button("new", x, 350, half, 44, confirm_new and "SURE?" or "NEW GAME")
    button("quit", x + half + 4, 350, half, 44, "QUIT")
  else
    button("deal", x, 168, w, 36, G.active and "RESUME" or "DEAL", true)
    button("new", x, 208, half, 30, confirm_new and "SURE?" or "NEW GAME")
    button("quit", x + half + 4, 208, half, 30, "QUIT")
  end
end

local function draw()
  W, H = gfx.size()
  P, K = H > W, math.min(W, H) / 240
  layout()
  buttons = {}
  gfx.clear(gfx.WHITE)
  if screen == "menu" then draw_menu()
  else
    header()
    if G.phase == "discard" then draw_discard()
    elseif G.phase == "show" then draw_show()
    elseif G.phase == "over" then draw_over()
    else draw_peg() end
  end
  gfx.present()
end

------------------------------------------------------------------ main loop
local function run_computer()
  local moved = false
  while screen == "table" and G.phase == "peg" and not solaros.should_exit() do
    if G.turn == 2 then
      draw()
      solaros.time.sleep_ms(700)
      local at = choose_peg()
      if not at or not play(2, at) then break end
    elseif not playable(1) then               -- should not happen: play() hands the turn back
      break
    else break end
    save()
    moved = true
  end
  if screen == "table" then draw() end
  if moved then input.clear() end
end

local function do_action(id)
  if id ~= "new" then confirm_new = false end
  if screen == "menu" then
    if id == "t61" or id == "t121" then
      if G.active then log2 = "finish or restart first" else G.target = id == "t61" and 61 or 121 end
    elseif id == "m0" or id == "m1" then G.muggins = id == "m1"
    elseif id == "quit" then quit = true return
    elseif id == "new" then
      if G.active and not confirm_new then confirm_new = true
      else
        confirm_new = false
        screen = "table"
        start_game() save() run_computer()
        return
      end
    elseif id == "deal" then
      screen = "table"
      if not G.active then start_game() end
      save() run_computer()
      return
    else return end
    save() draw()
    return
  end
  if id == "menu" then
    screen, log2 = "menu", ""
    picked = {}
  elseif G.phase == "discard" then
    local k = tonumber(id:match("^c(%d)$"))
    if k and G.hand[1][k] then
      if picked[1] == k then table.remove(picked, 1)
      elseif picked[2] == k then table.remove(picked, 2)
      else
        if #picked == 2 then table.remove(picked, 1) end
        picked[#picked + 1] = k
      end
    elseif id == "throw" and #picked == 2 then
      log2 = "Sticky is thinking..."
      draw()
      throw(picked)
      picked = {}
      save() run_computer()
      return
    else return end
  elseif G.phase == "peg" then
    local k = tonumber(id:match("^c(%d)$"))
    if not (k and G.turn == 1 and G.hand[1][k]) then return end
    if not play(1, k) then
      say("Too high: over 31.")
      draw()
      return
    end
    save() run_computer()
    return
  elseif G.phase == "pegged" then
    if id ~= "next" then return end
    begin_show(1)
    input.clear()
  elseif G.phase == "show" then
    if G.step == 1 then
      local add = ({ dn = -1, up1 = 1, up2 = 2, up5 = 5 })[id]
      if add then G.claim = math.max(0, math.min(29, G.claim + add))
      elseif id == "check" then G.step = 3
      elseif id == "auto" then G.step = 2
      else return end
    elseif id == "next" then finish_show()
    else return end
    if id ~= "dn" and id:sub(1, 2) ~= "up" then input.clear() end
  elseif G.phase == "over" then
    if id ~= "again" then return end
    start_game() save() run_computer()
    return
  end
  save()
  draw()
end

local function key_action(ch)
  if screen == "menu" then
    if ch == 10 or ch == 32 then return "deal" end
    if ch == 113 or ch == 27 then return "quit" end
    if ch == 110 then return "new" end
    if ch == 103 then return G.target == 121 and "t61" or "t121" end      -- g
    if ch == 117 then return G.muggins and "m0" or "m1" end              -- u
    return
  end
  if ch == 109 or ch == 27 then return "menu" end
  if ch >= 49 and ch <= 54 then return "c" .. (ch - 48) end
  if G.phase == "show" and G.step == 1 then
    if ch == 128 or ch == 131 then return "up1" end
    if ch == 129 or ch == 130 then return "dn" end
    if ch == 10 then return "check" end
    if ch == 97 then return "auto" end
    return
  end
  if ch == 10 or ch == 32 then
    if G.phase == "discard" then return "throw" end
    if G.phase == "over" then return "again" end
    return "next"
  end
end

local function button_at(x, y)
  for _, b in ipairs(buttons) do
    if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then return b.id end
  end
end

local function main()
  math.randomseed(now())
  new_game()
  load()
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
      if x >= 12 * K then
        local id = button_at(x / K, y / K)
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

if rawget(_G, "CRIB_TEST") then
  _G.crib = { score_show = score_show, score_peg = score_peg, new_game = new_game, start_game = start_game,
    throw = throw, play = play, choose_peg = choose_peg, choose_discard = choose_discard,
    begin_show = begin_show, finish_show = finish_show, save = save, load = load, main = main, draw = draw,
    get = function() return G end, set_screen = function(s) screen = s end }
  return
end

gfx.begin()
local ok, err = pcall(main)
gfx["end"]()
if not ok then error(err) end
