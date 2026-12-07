local solaros = require("solaros")
local ok, d = pcall(solaros.storage.read_file, "/launcher_cards.json", 65536)
if ok and type(d) == "string" and #d > 0 then solaros.storage.write_file("/launcher.json", d)
else print("missing /launcher_cards.json") end
