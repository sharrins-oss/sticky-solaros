-- page1.lua: show the APPS page. Copies /launcher_apps.json over /launcher.json; the launcher reloads when this exits.
local solaros = require("solaros")
local st = solaros.storage
local ok, d = pcall(st.read_file, "/launcher_apps.json", 65536)
if ok and type(d) == "string" and #d > 0 then
  print("apps page: " .. tostring(pcall(st.write_file, "/launcher.json", d)))
else
  print("missing /launcher_apps.json")
end
