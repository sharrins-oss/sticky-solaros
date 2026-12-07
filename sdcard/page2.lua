-- page2.lua: show the GAMES page. Copies /launcher_games.json over /launcher.json; the launcher reloads when this exits.
local solaros = require("solaros")
local st = solaros.storage
local ok, d = pcall(st.read_file, "/launcher_games.json", 65536)
if ok and type(d) == "string" and #d > 0 then
  print("games page: " .. tostring(pcall(st.write_file, "/launcher.json", d)))
else
  print("missing /launcher_games.json")
end
