-- Adds a Scales tile to the Apps page (run once):  lua /add_scales_tile.lua
-- Uses the first free cell on /launcher_apps.json, adds a row if the grid is full (max 8). Safe to run again.
-- The live /launcher.json is only touched while it is showing the Apps page. Backs up to <file>.scalesbak.
-- Also removes a Scales tile from the Util page if an earlier version of this script put one there. UNTESTED on the device.
local solaros = require("solaros")
local storage = solaros.storage

local function has(s, name)                      -- JSON may write / as \/
  return s:gsub("\\/", "/"):find(name, 1, true) ~= nil
end

local function read(path)
  local ok, raw = pcall(storage.read_file, path, 65536)
  if ok and type(raw) == "string" and #raw > 0 then return raw end
end

local function update(path, live)
  local raw = read(path)
  if not raw then print(path .. ": cannot read") return false end
  if live and not (has(raw, '"Weather"') and has(raw, '"Games"')) then return false end
  if has(raw, "/scales.lua") then print(path .. ": already done") return true end
  local a, b = raw:find('"items"%s*:%s*%[')
  local close = raw:find("%][^%]]*$")
  local cols = tonumber(raw:match('"columns"%s*:%s*(%d+)'))
  local rows = tonumber(raw:match('"rows"%s*:%s*(%d+)'))
  if not (a and close and cols and rows) then print(path .. ": layout not recognised, not touched") return false end
  local used, spot = {}, nil
  for obj in raw:sub(b + 1, close - 1):gmatch("{[^{}]*}") do
    local c = tonumber(obj:match('"column"%s*:%s*(%d+)'))
    local r = tonumber(obj:match('"row"%s*:%s*(%d+)'))
    if c and r then used[r * 100 + c] = true end
  end
  for r = 0, rows - 1 do
    for c = 0, cols - 1 do
      if not spot and not used[r * 100 + c] then spot = { c, r } end
    end
  end
  local head = raw:sub(1, close - 1):gsub("%s+$", "")
  if not spot then
    if rows >= 8 then print(path .. ": grid is full, not touched") return false end
    spot = { 0, rows }
    head = head:gsub('("rows"%s*:%s*)%d+', "%1" .. (rows + 1), 1)
  end
  local item = string.format(
    '{"name":"Scales","icon":"play-circle","command":"lua /scales.lua","column":%d,"row":%d}', spot[1], spot[2])
  local new = head .. (head:sub(-1) == "}" and "," or "") .. "\n    " .. item .. "\n  " .. raw:sub(close)
  pcall(storage.write_file, path .. ".scalesbak", raw)
  local wok, werr = pcall(storage.write_file, path, new)
  if not wok then print(path .. ": write failed: " .. tostring(werr)) return false end
  print(string.format("%s: Scales at column %d row %d", path, spot[1], spot[2]))
  return true
end

-- take a Scales tile off the Util page (first version of this script put it there)
local function remove(path)
  local raw = read(path)
  if not raw or not has(raw, "/scales.lua") then return end
  local a, b = raw:find('"items"%s*:%s*%[')
  local close = raw:find("%][^%]]*$")
  if not (a and close) then return end
  local pos = b + 1
  while true do
    local s0, e0 = raw:find("{[^{}]*}", pos)
    if not s0 or s0 >= close then return end
    if raw:sub(s0, e0):gsub("\\/", "/"):find("/scales.lua", 1, true) then
      local before, after = raw:sub(1, s0 - 1), raw:sub(e0 + 1)
      local b2 = before:gsub("%s*,%s*$", "")
      local a2 = after
      if b2 == before then a2 = after:gsub("^%s*,", "") end   -- no comma before it, so drop the one after
      pcall(storage.write_file, path .. ".scalesbak", raw)
      local wok = pcall(storage.write_file, path, b2 .. a2)
      print(path .. (wok and ": Scales tile removed" or ": could not remove Scales tile"))
      return
    end
    pos = e0 + 1
  end
end

remove("/launcher_util.json")
local done = update("/launcher_apps.json")
if done then update("/launcher.json", true) end
