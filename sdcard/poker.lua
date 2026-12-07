-- Stud poker for SolarOS: 5 and 7 card, 1 to 3 computer players, play chips. Run:  lua /poker.lua
-- v1 (4 Dec). Mock tested only, UNTESTED on the device.
-- Touch: three buttons at the bottom, MENU top right. Swipe in from the left edge to save and quit.
-- Keys: f fold, c check/call, r bet/raise, n or space next hand, m or Esc menu.
-- Menu keys: 5 / 7 game, 1-3 players, s stakes, Enter deal, x reset chips (twice), q quit.
local solaros = require("solaros")
local gfx, input, storage = solaros.gfx, solaros.input, solaros.storage

local DIR, SAVE = "/poker", "/poker/save.txt"
local STACK = 400
local STAKES = { { 1, 4, 8 }, { 5, 20, 40 } }   -- ante, small bet, big bet
local MAXBETS = 4                               -- a bet and three raises
local SIMS = 60                                 -- deals the computer tries per decision
local IDLE_SLOW, QUIT_AFTER = 45000, 300000
local NAMES = { "YOU", "TIGHT", "LOOSE", "BLUFFER" }
local PRESS = { down = true, press = true, pressed = true, tap = true, touch = true, click = true }

local G                      -- whole game, see new_game
local screen = "menu"        -- "menu" or "table"
local msg, result = "", nil  -- last action line; showdown lines
local quit, confirm_reset = false, false

local function now() return math.floor(solaros.time.uptime_ms()) end

------------------------------------------------------------------ hand ranking
-- card 0..51: rank = c // 4 + 2 (2..14), suit = c % 4 (spade, heart, diamond, club)
local rc, sc = {}, {}

local function straight_high(has)
  local run = 0
  for r = 14, 1, -1 do
    if has(r == 1 and 14 or r) then
      run = run + 1
      if run == 5 then return r + 4 end
    else run = 0 end
  end
end

local sflush_suit, cards_ref, n_ref
local function has_rank(r) return rc[r] > 0 end
local function has_suited(r)
  for i = 1, n_ref do
    local c = cards_ref[i]
    if c % 4 == sflush_suit and c // 4 + 2 == r then return true end
  end
  return false
end

local function pack(cat, a, b, c, d, e)
  return cat * 1048576 + (a or 0) * 65536 + (b or 0) * 4096 + (c or 0) * 256 + (d or 0) * 16 + (e or 0)
end

-- the five highest ranks held, leaving out a and b
local k1, k2, k3, k4, k5
local function kickers(a, b)
  k1, k2, k3, k4, k5 = nil, nil, nil, nil, nil
  for r = 14, 2, -1 do
    if rc[r] > 0 and r ~= a and r ~= b then
      if not k1 then k1 = r elseif not k2 then k2 = r elseif not k3 then k3 = r
      elseif not k4 then k4 = r elseif not k5 then k5 = r end
    end
  end
end

-- best five of the first n cards (n may be less than 5 for hands still being dealt)
local function evaluate(cards, n)
  n = n or #cards
  for r = 2, 14 do rc[r] = 0 end
  for s = 0, 3 do sc[s] = 0 end
  for i = 1, n do
    local c = cards[i]
    rc[c // 4 + 2] = rc[c // 4 + 2] + 1
    sc[c % 4] = sc[c % 4] + 1
  end
  cards_ref, n_ref = cards, n
  local flush
  for s = 0, 3 do if sc[s] >= 5 then flush = s end end
  if flush then
    sflush_suit = flush
    local h = straight_high(has_suited)
    if h then return pack(8, h) end
  end
  local q, t1, t2, p1, p2
  for r = 14, 2, -1 do
    local v = rc[r]
    if v == 4 then q = q or r
    elseif v == 3 then if not t1 then t1 = r else t2 = t2 or r end
    elseif v == 2 then if not p1 then p1 = r elseif not p2 then p2 = r end end
  end
  if q then kickers(q) return pack(7, q, k1) end
  if t1 and (t2 or p1) then return pack(6, t1, math.max(t2 or 0, p1 or 0)) end
  if flush then
    local a, found = {}, 0
    for r = 14, 2, -1 do
      if found < 5 and has_suited(r) then found = found + 1 a[found] = r end
    end
    return pack(5, a[1], a[2], a[3], a[4], a[5])
  end
  local h = straight_high(has_rank)
  if h then return pack(4, h) end
  if t1 then kickers(t1) return pack(3, t1, k1, k2) end
  if p1 and p2 then kickers(p1, p2) return pack(2, p1, p2, k1) end
  if p1 then kickers(p1) return pack(1, p1, k1, k2, k3) end
  kickers()
  return pack(0, k1, k2, k3, k4, k5)
end

local RANK = { "", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A" }
local function hand_name(score)
  local cat, a, b = score // 1048576, (score // 65536) % 16, (score // 4096) % 16
  a, b = RANK[a] or "", RANK[b] or ""
  if cat == 8 then return a == "A" and "ROYAL FLUSH" or "STR FLUSH " .. a end
  if cat == 7 then return "FOUR " .. a .. "s" end
  if cat == 6 then return "FULL HOUSE " .. a .. "/" .. b end
  if cat == 5 then return "FLUSH " .. a end
  if cat == 4 then return "STRAIGHT " .. a end
  if cat == 3 then return "THREE " .. a .. "s" end
  if cat == 2 then return "TWO PAIR " .. a .. " " .. b end
  if cat == 1 then return "PAIR OF " .. a .. "s" end
  return a .. " HIGH"
end

------------------------------------------------------------------ rules
local function new_game()
  G = { mode = 7, opps = 3, stake = 1, hand = false, over = false, deck = {}, p = {},
        street = 1, turn = 1, cur = 0, bets = 0 }
  for i = 1, 4 do
    G.p[i] = { chips = STACK, cards = {}, folded = true, bet = 0, total = 0, acted = false }
  end
end

local function nplayers() return G.opps + 1 end
local function final_cards() return G.mode end
local function cards_at(street) return (G.mode == 7 and 2 or 1) + street end
local function is_up(i)                          -- is the i-th card face up to everyone?
  if G.mode == 7 then return i >= 3 and i <= 6 end
  return i >= 2
end
local function bet_size()
  local s = STAKES[G.stake]
  return cards_at(G.street) >= (G.mode == 7 and 5 or 4) and s[3] or s[2]
end
local function pot()
  local t = 0
  for i = 1, nplayers() do t = t + G.p[i].total end
  return t
end
local function live()                            -- players not folded, and how many still have chips
  local n, with = 0, 0
  for i = 1, nplayers() do
    local p = G.p[i]
    if not p.folded then
      n = n + 1
      if p.chips > 0 then with = with + 1 end
    end
  end
  return n, with
end
local function needs_action(i)
  local p = G.p[i]
  if p.folded or p.chips <= 0 then return false end
  if p.bet < G.cur then return true end
  local _, with = live()
  return not p.acted and with > 1
end
local function next_needing(from)
  local n = nplayers()
  for k = 0, n - 1 do
    local i = (from - 1 + k) % n + 1
    if needs_action(i) then return i end
  end
end

local function put(i, amt)
  local p = G.p[i]
  amt = math.min(amt, p.chips)
  p.chips, p.bet, p.total = p.chips - amt, p.bet + amt, p.total + amt
  return amt
end

local function deal_card(i) G.p[i].cards[#G.p[i].cards + 1] = table.remove(G.deck) end

local up_buf = {}
local function showing_score(i)
  local p, n = G.p[i], 0
  for k = 1, #p.cards do
    if is_up(k) then n = n + 1 up_buf[n] = p.cards[k] end
  end
  return evaluate(up_buf, n)
end

local function best_showing()
  local best, who = -1, 1
  for i = 1, nplayers() do
    if not G.p[i].folded then
      local s = showing_score(i)
      if s > best then best, who = s, i end
    end
  end
  return who
end

local function settle()
  local n = nplayers()
  local alive = live()
  local score, won = {}, {}
  for i = 1, n do
    won[i] = 0
    if not G.p[i].folded then score[i] = alive > 1 and evaluate(G.p[i].cards) or 0 end
  end
  local prev, carry, last = 0, 0, nil
  while true do
    local level
    for i = 1, n do
      local t = G.p[i].total
      if t > prev and (not level or t < level) then level = t end
    end
    if not level then break end
    local slice = carry
    for i = 1, n do
      local t = G.p[i].total
      slice = slice + math.max(0, math.min(t, level) - prev)
    end
    local best, winners = -1, {}
    for i = 1, n do
      if score[i] and G.p[i].total >= level then
        if score[i] > best then best, winners = score[i], { i }
        elseif score[i] == best then winners[#winners + 1] = i end
      end
    end
    if #winners == 0 then carry = slice
    else
      carry, last = 0, winners
      for k, i in ipairs(winners) do
        won[i] = won[i] + slice // #winners + (k <= slice % #winners and 1 or 0)
      end
    end
    prev = level
  end
  if carry > 0 and last then won[last[1]] = won[last[1]] + carry end

  local top, who = -1, 1
  for i = 1, n do
    G.p[i].chips = G.p[i].chips + won[i]
    if score[i] and won[i] > 0 and score[i] > top then top, who = score[i], i end
  end
  result = {}
  local verb = who == 1 and " WIN " or " WINS "
  result[1] = NAMES[who] .. verb .. won[who]
  result[2] = alive > 1 and hand_name(score[who]) or "everyone else folded"
  for i = 1, n do
    if i ~= who and won[i] > 0 then result[3] = (result[3] and result[3] .. "  " or "ALSO: ") .. NAMES[i] .. " " .. won[i] end
  end
  G.hand, G.over = false, true
  G.shown = alive > 1
end

-- move on until somebody has a decision to make, or the hand is settled
local function advance(from)
  while true do
    local alive = live()
    if alive <= 1 then settle() return end
    local nxt = next_needing(from)
    if nxt then G.turn = nxt return end
    if cards_at(G.street) >= final_cards() then settle() return end
    G.street = G.street + 1
    for i = 1, nplayers() do
      local p = G.p[i]
      p.bet, p.acted = 0, false
      if not p.folded then deal_card(i) end
    end
    G.cur, G.bets = 0, 0
    from = best_showing()
    msg = "card " .. cards_at(G.street) .. " dealt"
  end
end

local function start_hand()
  local s = STAKES[G.stake]
  G.deck = {}
  for c = 0, 51 do G.deck[c + 1] = c end
  for i = 52, 2, -1 do
    local j = math.random(i)
    G.deck[i], G.deck[j] = G.deck[j], G.deck[i]
  end
  msg, result = "", nil
  G.hand, G.over, G.shown = true, false, false
  G.street, G.cur, G.bets = 1, 0, 0
  for i = 1, 4 do
    local p = G.p[i]
    p.cards, p.bet, p.total, p.acted = {}, 0, 0, false
    p.folded = i > nplayers()
    if not p.folded then
      if p.chips < s[1] + s[2] then
        p.chips = STACK
        msg = NAMES[i] .. (i == 1 and " get a new stack" or " buys in again")
      end
      put(i, s[1])
      p.bet = 0                                  -- the ante is not part of the first bet
    end
  end
  for _ = 1, cards_at(1) do
    for i = 1, nplayers() do deal_card(i) end
  end
  advance(best_showing())
end

local function can_raise(i)
  local p = G.p[i]
  local _, with = live()
  return G.bets < MAXBETS and p.chips > G.cur - p.bet and with > 1
end

-- what = "fold", "call" (also check) or "raise" (also bet)
local function act(i, what)
  local p = G.p[i]
  local who = NAMES[i]
  local s = i == 1 and "" or "s"
  local owe = G.cur - p.bet
  if what == "raise" and not can_raise(i) then what = "call" end
  if what == "fold" then
    p.folded = true
    msg = who .. " fold" .. s
  elseif what == "call" then
    if owe > 0 then
      local paid = put(i, owe)
      msg = who .. " call" .. s .. " " .. paid .. (p.chips == 0 and " (all in)" or "")
    else msg = who .. " check" .. s end
  else
    local word = G.cur == 0 and " bet" or " raise"
    put(i, owe + bet_size())
    G.cur = math.max(G.cur, p.bet)
    G.bets = G.bets + 1
    for j = 1, nplayers() do G.p[j].acted = false end
    msg = who .. word .. s .. " " .. G.cur .. (p.chips == 0 and " (all in)" or "")
  end
  p.acted = true
  advance(i % nplayers() + 1)
end

------------------------------------------------------------------ computer players
-- share of the pot player i expects, using only its own cards and what is face up
local function equity(i, sims)
  local seen = {}
  for j = 1, nplayers() do
    for k, c in ipairs(G.p[j].cards) do
      if j == i or is_up(k) then seen[c] = true end
    end
  end
  local pool = {}
  for c = 0, 51 do if not seen[c] then pool[#pool + 1] = c end end
  local mine, theirs = {}, {}
  local total, score = final_cards(), 0
  local others = {}
  for j = 1, nplayers() do
    if j ~= i and not G.p[j].folded then others[#others + 1] = j end
  end
  local left
  local function draw()
    local k = math.random(left)
    local c = pool[k]
    pool[k], pool[left] = pool[left], c
    left = left - 1
    return c
  end
  for _ = 1, sims do
    left = #pool
    local own = G.p[i].cards
    for k = 1, total do mine[k] = own[k] or draw() end
    local my, best, ties = evaluate(mine, total), true, 1
    for _, j in ipairs(others) do
      local c = G.p[j].cards
      for k = 1, total do theirs[k] = (c[k] and is_up(k)) and c[k] or draw() end
      local v = evaluate(theirs, total)
      if v > my then best = false break end
      if v == my then ties = ties + 1 end
    end
    if best then score = score + 1 / ties end
  end
  return score / sims
end

local function think(i)
  local p = G.p[i]
  local alive = live()
  local eq = equity(i, SIMS)
  local strength = eq * alive                    -- 1.0 = an average hand
  local owe = math.min(G.cur - p.bet, p.chips)
  local odds = owe > 0 and owe / (pot() + owe) or 0
  local r = math.random()
  local raise, call
  if i == 2 then                                 -- TIGHT
    raise = strength > 1.6 and r < 0.8
    call = eq > odds * 1.1 and (strength > 0.85 or owe == 0)
  elseif i == 3 then                             -- LOOSE
    raise = strength > 1.8 and r < 0.6
    call = eq > odds * 0.55
  else                                           -- BLUFFER
    raise = (strength > 1.45 and r < 0.8) or r < 0.15
    call = eq > odds * 0.85 or r > 0.9
  end
  if raise and can_raise(i) then return "raise" end
  if owe == 0 or call then return "call" end
  return "fold"
end

------------------------------------------------------------------ save
local function save()
  local t = { 1, G.mode, G.opps, G.stake, G.hand and 1 or 0, G.street, G.turn, G.cur, G.bets }
  for i = 1, 4 do
    local p = G.p[i]
    for _, v in ipairs({ p.chips, p.folded and 1 or 0, p.bet, p.total, p.acted and 1 or 0, #p.cards }) do t[#t + 1] = v end
    for _, c in ipairs(p.cards) do t[#t + 1] = c end
  end
  t[#t + 1] = #G.deck
  for _, c in ipairs(G.deck) do t[#t + 1] = c end
  pcall(storage.makedirs, DIR)
  pcall(storage.write_file, SAVE, table.concat(t, " "))
end

local function load()
  local ok, s = pcall(storage.read_file, SAVE, 2048)
  if not ok or type(s) ~= "string" then return false end
  local f, at = {}, 0
  for w in s:gmatch("%S+") do f[#f + 1] = math.tointeger(tonumber(w)) or -1 end
  local function nxt()
    at = at + 1
    local v = f[at]
    if not v or v < 0 then error("bad save") end
    return v
  end
  local good = pcall(function()
    assert(nxt() == 1)
    G.mode, G.opps, G.stake = nxt(), nxt(), nxt()
    assert((G.mode == 5 or G.mode == 7) and G.opps >= 1 and G.opps <= 3 and STAKES[G.stake])
    G.hand, G.street, G.turn, G.cur, G.bets = nxt() == 1, nxt(), nxt(), nxt(), nxt()
    for i = 1, 4 do
      local p = G.p[i]
      p.chips, p.folded, p.bet, p.total, p.acted = nxt(), nxt() == 1, nxt(), nxt(), nxt() == 1
      p.cards = {}
      for k = 1, nxt() do p.cards[k] = nxt() assert(p.cards[k] < 52) end
    end
    G.deck = {}
    for k = 1, nxt() do G.deck[k] = nxt() end
    assert(G.turn >= 1 and G.turn <= 4 and G.street >= 1 and cards_at(G.street) <= G.mode)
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

local function card_face(x, y, w, h, c, big, hole)
  box(x, y, w, h) box(x + 1, y + 1, w - 2, h - 2)
  local name = RANK[c // 4 + 2]
  if big then
    draw_rank(name, x + w // 2, y + 5, 3)
    draw_suit(c % 4 + 1, x + w // 2, y + 30, 21)
  else
    draw_rank(name, x + w // 2, y + 3, 2)
    draw_suit(c % 4 + 1, x + w // 2, y + 19, 15)
  end
  if hole then fill(x, y + h - 5, w, 5) end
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

local function draw_row(i, x, y, cw, ch, gap, big)
  local p = G.p[i]
  for k = 1, G.mode do
    local cx = x + (k - 1) * (cw + gap)
    local c = p.cards[k]
    if p.folded and i ~= 1 then c = nil end
    if not c then card_slot(cx, y, cw, ch)
    elseif i == 1 or is_up(k) or (G.over and G.shown) then card_face(cx, y, cw, ch, c, big, i == 1 and not is_up(k))
    else card_back(cx, y, cw, ch) end
  end
end

local function draw_table()
  local cw, gap = 30, 2
  if G.mode == 5 then cw, gap = 41, 4 end
  local left = (P and 240 or 232)
  local x0 = (left - (G.mode * cw + (G.mode - 1) * gap)) // 2
  local lw = P and 240 or 232
  local top = P and 22 or 2
  local rowh = P and 53 or 53
  local oh = P and 37 or 37
  if P then
    text(4, 13, G.mode .. " CARD STUD")
    rtext(236, 13, "MENU")
    fill(0, 18, 240, 2)
    buttons[#buttons + 1] = { id = "menu", x = 170, y = 0, w = 70, h = 26 }
  end
  for i = 2, nplayers() do
    local y = top + (i - 2) * rowh
    local p = G.p[i]
    local state = ""
    if p.folded then state = "FOLDED"
    elseif G.hand and G.turn == i then state = "< TO ACT"
    elseif G.over and G.shown then state = ""
    elseif p.chips == 0 then state = "ALL IN"
    elseif p.bet > 0 then state = "IN " .. p.bet end
    text(x0, y + 11, NAMES[i])
    centred(lw // 2 + 8, y + 11, state)
    rtext(lw - x0, y + 11, tostring(p.chips))
    if G.over and G.shown and not p.folded then
      centred(lw // 2 + 8, y + 11, hand_name(evaluate(p.cards)):sub(1, 15))
    end
    draw_row(i, x0, y + 14, cw, oh, gap, false)
  end

  local you = G.p[1]
  local yy, ch = (P and 218 or 177), (P and 56 or 56)
  local mine = #you.cards > 0 and hand_name(evaluate(you.cards)) or ""
  text(x0, yy - 4, (you.folded and "FOLDED" or mine):sub(1, 22))
  rtext(lw - x0, yy - 4, tostring(you.chips))
  draw_row(1, x0, yy, cw, ch, gap, true)

  local owe = math.max(0, math.min(G.cur - you.bet, you.chips))
  local yours = G.hand and G.turn == 1
  local raise_to = math.min(G.cur + bet_size(), you.bet + you.chips)
  if P then
    fill(0, 182, 240, 20)
    text(8, 197, "POT " .. pot(), gfx.WHITE)
    if yours and owe > 0 then rtext(232, 197, "TO CALL " .. owe, gfx.WHITE) end
    if G.over and result then
      for k, t in ipairs(result) do centred(120, 292 + (k - 1) * 15, t) end
    else
      centred(120, 300, msg)
      if yours then centred(120, 322, "YOUR TURN") end
    end
    if G.over then
      button("menu", 6, 344, 74, 50, "MENU")
      button("next", 84, 344, 150, 50, "NEXT HAND", true)
    elseif yours then
      if owe > 0 then button("fold", 6, 344, 74, 50, "FOLD") end
      button("call", 83, 344, 74, 50, owe > 0 and "CALL" or "CHECK", true, owe > 0 and tostring(owe) or nil)
      if can_raise(1) then button("raise", 160, 344, 74, 50, G.cur > 0 and "RAISE" or "BET", false, tostring(raise_to)) end
    end
  else
    fill(236, 0, 2, 240)
    rtext(396, 13, "MENU")
    buttons[#buttons + 1] = { id = "menu", x = 330, y = 0, w = 70, h = 24 }
    text(244, 13, G.mode .. " CARD")
    fill(244, 22, 152, 20)
    text(250, 37, "POT " .. pot(), gfx.WHITE)
    if G.over and result then
      for k, t in ipairs(result) do centred(318, 58 + (k - 1) * 15, t:sub(1, 20)) end
      button("next", 244, 168, 152, 66, "NEXT HAND", true)
    else
      centred(318, 60, msg:sub(1, 20))
      if yours then
        if owe > 0 then centred(318, 76, "TO CALL " .. owe) end
        button("call", 244, 86, 152, 48, (owe > 0 and "CALL " .. owe or "CHECK"), true)
        if can_raise(1) then button("raise", 244, 138, 152, 46, (G.cur > 0 and "RAISE " or "BET ") .. raise_to) end
        if owe > 0 then button("fold", 244, 190, 152, 44, "FOLD") end
      end
    end
  end
end

local function draw_menu()
  local function row(y, label, items)
    text(P and 8 or 8, y, label)
    local n = #items
    local w = (224 - (n - 1) * 4) // n
    for k, it in ipairs(items) do
      button(it[1], 8 + (k - 1) * (w + 4), y + 6, w, P and 40 or 30, it[2], it[3])
    end
  end
  local s = STAKES[G.stake]
  local deal = G.hand and "RESUME HAND" or "DEAL"
  local reset = confirm_reset and "SURE?" or "RESET CHIPS"
  local step = P and 70 or 54
  local y = P and 60 or 14
  if P then
    centred(120, 26, "STUD POKER")
    fill(8, 34, 224, 3)
  end
  row(y, "GAME", { { "g5", "5 CARD", G.mode == 5 }, { "g7", "7 CARD", G.mode == 7 } })
  row(y + step, "OPPONENTS", { { "o1", "1", G.opps == 1 }, { "o2", "2", G.opps == 2 }, { "o3", "3", G.opps == 3 } })
  row(y + 2 * step, "ANTE / SMALL / BIG", {
    { "s1", table.concat(STAKES[1], "/"), s == STAKES[1] }, { "s2", table.concat(STAKES[2], "/"), s == STAKES[2] } })
  if P then
    centred(120, 280, "YOUR CHIPS " .. G.p[1].chips)
    centred(120, 296, msg)
    button("deal", 8, 308, 224, 40, deal, true)
    button("reset", 8, 354, 110, 40, reset)
    button("quit", 122, 354, 110, 40, "QUIT")
  else
    centred(318, 30, "STUD POKER")
    centred(318, 60, "CHIPS " .. G.p[1].chips)
    centred(318, 80, msg:sub(1, 20))
    button("deal", 244, 96, 148, 50, deal, true)
    button("reset", 244, 150, 148, 40, reset)
    button("quit", 244, 194, 148, 40, "QUIT")
  end
end

local function draw()
  W, H = gfx.size()
  P, K = H > W, math.min(W, H) / 240
  buttons = {}
  gfx.clear(gfx.WHITE)
  if screen == "menu" then draw_menu() else draw_table() end
  gfx.present()
end

------------------------------------------------------------------ main loop
local function pause(ms) solaros.time.sleep_ms(ms) end

-- let the computer players move until it is your turn or the hand ends
local function run_opponents()
  local moved = false
  while screen == "table" and G.hand and not solaros.should_exit() do
    local i = G.turn
    if i == 1 then break end
    draw()
    pause(G.p[1].folded and 200 or 500)
    act(i, think(i))
    save()
    moved = true
  end
  if screen == "table" then draw() end
  if moved then input.clear() end                -- drop taps made while they were playing
end

local function do_action(id)
  if id ~= "reset" then confirm_reset = false end
  if screen == "menu" then
    msg = ""
    local locked = G.hand and id:match("^[gos]%d$")
    if locked then msg = "finish this hand first"
    elseif id == "g5" then G.mode = 5 G.over = false
    elseif id == "g7" then G.mode = 7 G.over = false
    elseif id:match("^o%d$") then G.opps = tonumber(id:sub(2)) G.over = false
    elseif id:match("^s%d$") then G.stake = tonumber(id:sub(2))
    elseif id == "quit" then quit = true return
    elseif id == "reset" then
      if confirm_reset then
        local m, o, s = G.mode, G.opps, G.stake
        new_game()
        G.mode, G.opps, G.stake = m, o, s
        confirm_reset, msg = false, "chips reset"
      else confirm_reset = true end
    elseif id == "deal" then
      screen = "table"
      if not G.hand then start_hand() end
      save()
      run_opponents()
      return
    else return end
    save()
    draw()
    return
  end
  if id == "menu" then
    screen, msg = "menu", ""
    save()
    draw()
  elseif id == "next" and G.over then
    start_hand()
    save()
    run_opponents()
  elseif (id == "fold" or id == "call" or id == "raise") and G.hand and G.turn == 1 then
    if id == "fold" and G.cur <= G.p[1].bet then return end   -- checking is free, never fold
    act(1, id)
    save()
    run_opponents()
  end
end

local TABLE_KEYS = { [102] = "fold", [99] = "call", [114] = "raise", [110] = "next", [32] = "next",
  [10] = "next", [109] = "menu", [27] = "menu" }
local MENU_KEYS = { [53] = "g5", [55] = "g7", [49] = "o1", [50] = "o2", [51] = "o3", [10] = "deal",
  [32] = "deal", [120] = "reset", [113] = "quit", [27] = "quit" }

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
    if w ~= W or h ~= H then draw() end          -- rotated
    if ev and ev.type == "gesture" then
      local g = string.lower(tostring(ev.gesture_name or ""))
      if g:find("edge", 1, true) and string.lower(tostring(ev.direction_name or "")) == "east" then quit = true end
    elseif ev and ev.type == "pointer" and ev.mode == input.MODE_ABSOLUTE
        and PRESS[string.lower(tostring(ev.action_name or ""))] then
      local x, y = ev.x, ev.y
      if x > W or y > H then x, y = x / 2, y / 2 end
      if x >= 12 * K then                        -- left edge is for the quit swipe
        local id = button_at(x / K, y / K)
        if id then last = now() do_action(id) end
      end
    end
    local ch = gfx.getch(0)
    if ch and type(ch) ~= "number" then ch = string.byte(ch) end
    if ch and not quit then
      local id
      if screen == "menu" then
        id = ch == 115 and "s" .. (G.stake % #STAKES + 1) or MENU_KEYS[ch]
      else id = TABLE_KEYS[ch] end
      if id then last = now() do_action(id) end
    end
  end
  save()
end

if rawget(_G, "POKER_TEST") then
  _G.poker = { evaluate = evaluate, hand_name = hand_name, new_game = new_game, start_hand = start_hand,
    act = act, think = think, equity = equity, save = save, load = load, get = function() return G end,
    pot = pot, can_raise = can_raise, draw = draw, main = main,
    set_screen = function(s) screen = s end, set_msg = function(m) msg = m end }
  return
end

gfx.begin()
local ok, err = pcall(main)
gfx["end"]()
if not ok then error(err) end
