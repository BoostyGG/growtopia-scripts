-- LOADER: pasang sekali di Growlauncher.
local URL = "https://raw.githubusercontent.com/BoostyGG/growtopia-scripts/main/Scripts/Harvest_Science.lua"

local res, err = fetch(URL)
if not res then
    LogToConsole("`4[Loader] gagal ambil script: " .. tostring(err))
    return
end

local fn, lerr = load(res)
if not fn then
    LogToConsole("`4[Loader] error di script: " .. tostring(lerr))
    return
end

fn()