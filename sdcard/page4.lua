-- page4.lua: show the UTIL page. Copies /launcher_util.json over /launcher.json; the launcher reloads when this exits.
local solaros = require("solaros")
local st = solaros.storage
local ok, d = pcall(st.read_file, "/launcher_util.json", 65536)
if ok and type(d) == "string" and #d > 0 then
  print("util page: " .. tostring(pcall(st.write_file, "/launcher.json", d)))
else
  print("missing /launcher_util.json")
end
