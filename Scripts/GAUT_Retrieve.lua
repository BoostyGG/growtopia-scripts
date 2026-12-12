-- ==========================================
-- GAUT RETRIEVE (modul untuk Script Hub)
-- Gaia Beacon (6946) dan Unstable Tesseract (6948)
-- Perintah: /config /start /pause /stop
-- ==========================================

local GAIA_ID  = 6946
local UT_ID    = 6948
local CFG_FILE = "gaut_cfg.json"

-- ===== PREFERENCES =====
local function getPrefs()
    if Preferences then return Preferences end
    local ok, m = pcall(require, "Preferences")
    if ok and m then return m end
    ok, m = pcall(require, "preferences")
    if ok and m then return m end
    return nil
end

local function openPrefs()
    local P = getPrefs()
    if not P then return nil end
    local ok, f = pcall(function()
        local x = P:new(CFG_FILE)
        pcall(function() x:load() end)
        return x
    end)
    if ok then return f end
    return nil
end

-- ===== CONFIG (muncul di dialog /config) =====
local CFG = {
    useUT         = true,   -- ambil dari Unstable Tesseract
    useGaia       = true,   -- ambil dari Gaia Beacon
    blockId       = 0,      -- ID block di UT (isi sesuai item kamu)
    seedId        = 0,      -- ID seed di Gaia (isi sesuai item kamu)
    filter        = "",     -- ID dipisah koma. kosong = ambil semua
    useStorage    = false,  -- true = bawa hasil ke storage world
    storageWorld  = "",
    dropX         = 0,      -- spot drop (di world ini, atau di storage)
    dropY         = 0,
    autoReconnect = true,
}

local function loadCfg()
    local f = openPrefs()
    if not f then return end
    CFG.useUT         = f:get("useUT", CFG.useUT) == true or f:get("useUT", "") == "true"
    CFG.useGaia       = f:get("useGaia", CFG.useGaia) == true or f:get("useGaia", "") == "true"
    CFG.blockId       = tonumber(f:get("blockId", CFG.blockId)) or CFG.blockId
    CFG.seedId        = tonumber(f:get("seedId", CFG.seedId)) or CFG.seedId
    CFG.filter        = tostring(f:get("filter", CFG.filter))
    CFG.useStorage    = f:get("useStorage", false) == true or f:get("useStorage", "") == "true"
    CFG.storageWorld  = tostring(f:get("storageWorld", CFG.storageWorld))
    CFG.dropX         = tonumber(f:get("dropX", CFG.dropX)) or CFG.dropX
    CFG.dropY         = tonumber(f:get("dropY", CFG.dropY)) or CFG.dropY
    CFG.autoReconnect = f:get("autoReconnect", true) == true or f:get("autoReconnect", "") == "true"
end

local function saveCfg()
    local f = openPrefs()
    if not f then return end
    f:set("useUT", CFG.useUT)
    f:set("useGaia", CFG.useGaia)
    f:set("blockId", CFG.blockId)
    f:set("seedId", CFG.seedId)
    f:set("filter", CFG.filter)
    f:set("useStorage", CFG.useStorage)
    f:set("storageWorld", CFG.storageWorld)
    f:set("dropX", CFG.dropX)
    f:set("dropY", CFG.dropY)
    f:set("autoReconnect", CFG.autoReconnect)
    f:save()
end

loadCfg()

-- ===== STATE =====
local running, paused, busy = false, false, false
local world = nil
local waitingCount, lastCount = false, 0
local filterSet = {}

-- ===== HELPER =====
local function humanDelay(base, spread)
    sleep(base + math.random(0, spread or 0))
end

local function setFilterSet()
    filterSet = {}
    for num in tostring(CFG.filter):gmatch("%d+") do
        filterSet[tonumber(num)] = true
    end
end

local function allowed(kind)
    if next(filterSet) == nil then return true end
    local id = (kind == "UT") and CFG.blockId or CFG.seedId
    return filterSet[id] == true
end

local function waitPause()
    while paused and running do sleep(200) end
end

-- ===== JALAN =====
local function moveNear(x, y)
    FindPath(x, y)
    local t0 = getTime()
    while running and getTime() - t0 < 10000 do
        local p = getLocal()
        if not p then return false end
        if math.abs(p.posX // 32 - x) <= 1 and math.abs(p.posY // 32 - y) <= 1 then
            return true
        end
        sleep(100)
    end
    return false
end

-- ===== RECONNECT =====
-- kalau offline, tunggu sampai online. kalau world berubah, warp balik ke world awal
local function ensureOnline()
    local tries = 0
    while running do
        local p = getLocal()
        if p and getCurrentWorldName() == world then return true end

        if not p then
            if not CFG.autoReconnect then return false end
            growtopia.notify("offline, menunggu reconnect...")
            sleep(2000)
        else
            growtopia.notify("world berubah, kembali ke " .. tostring(world))
            growtopia.warpTo(world)
            sleep(2000)
        end

        tries = tries + 1
        if tries > 60 then return false end
    end
    return false
end

-- ===== HITUNG & AMBIL =====
local function collectMachines()
    local list = {}
    for _, t in pairs(getTiles()) do
        if t.fg == GAIA_ID and CFG.useGaia then
            list[#list + 1] = { kind = "GAIA", x = t.x, y = t.y }
        elseif t.fg == UT_ID and CFG.useUT then
            list[#list + 1] = { kind = "UT", x = t.x, y = t.y }
        end
    end
    table.sort(list, function(a, b)
        if a.x ~= b.x then return a.x < b.x end
        return a.y < b.y
    end)
    return list
end

-- wrench mesin untuk membaca jumlah isi (lewat onVariant)
local function getCount(m)
    waitingCount = true
    lastCount = 0
    local p = getLocal()
    if not p then waitingCount = false; return 0 end

    sendPacketRaw(false, { type = 3, value = 32, px = m.x, py = m.y, x = p.posX, y = p.posY })

    local t0 = getTime()
    while waitingCount and getTime() - t0 < 3000 do sleep(100) end
    waitingCount = false
    return lastCount
end

local function retrieve(m, count)
    local dlg = (m.kind == "UT") and "itemsucker_block" or "itemsucker_seed"
    local amount = math.min(count, 200)

    sendPacket(2,
        "action|dialog_return\n" ..
        "dialog_name|" .. dlg .. "\n" ..
        "tilex|" .. m.x .. "|\n" ..
        "tiley|" .. m.y .. "|\n" ..
        "buttonClicked|retrieveitem\n\n" ..
        "chk_enablesucking|1\n")
    humanDelay(500, 100)

    sendPacket(2,
        "action|dialog_return\n" ..
        "dialog_name|itemremovedfromsucker\n" ..
        "tilex|" .. m.x .. "|\n" ..
        "tiley|" .. m.y .. "|\n" ..
        "itemtoremove|" .. amount .. "\n")
    humanDelay(600, 100)
end

-- ===== DROP & STORAGE =====
local function dropHere()
    if CFG.dropX == 0 and CFG.dropY == 0 then
        growtopia.notify("drop spot belum diisi")
        return
    end
    if not moveNear(CFG.dropX, CFG.dropY) then
        growtopia.notify("gagal jalan ke drop spot")
        return
    end
    for _, id in ipairs({ CFG.blockId, CFG.seedId }) do
        if id and id > 0 then
            growtopia.dropItem(id)
            humanDelay(800, 200)
        end
    end
end

local function goStorage()
    growtopia.warpTo(CFG.storageWorld)
    local t0 = getTime()
    while running and getCurrentWorldName() ~= CFG.storageWorld and getTime() - t0 < 10000 do
        sleep(200)
    end
    if getCurrentWorldName() ~= CFG.storageWorld then
        growtopia.notify("gagal masuk storage world")
        return
    end

    dropHere()

    growtopia.warpTo(world)
    t0 = getTime()
    while running and getCurrentWorldName() ~= world and getTime() - t0 < 10000 do
        sleep(200)
    end
end

-- ===== MAIN =====
local function run()
    busy = true
    local ok, err = pcall(function()
        world = getCurrentWorldName()
        if not world or world == "" then
            growtopia.notify("masuk world dulu")
            return
        end

        setFilterSet()
        local list = collectMachines()
        growtopia.notify("mesin ditemukan: " .. #list)

        local got = 0
        for _, m in ipairs(list) do
            if not running then break end
            waitPause()
            if not running then break end

            if ensureOnline() and allowed(m.kind) then
                if moveNear(m.x, m.y + 1) then
                    local c = getCount(m)
                    if c > 0 then
                        retrieve(m, c)
                        got = got + c
                        growtopia.notify(m.kind .. " " .. m.x .. "," .. m.y .. " -> " .. c)
                    end
                end
            end
        end

        if got > 0 and running then
            if CFG.useStorage and CFG.storageWorld ~= "" then
                goStorage()
            else
                dropHere()
            end
        end

        growtopia.notify("selesai | total diambil: " .. got)
    end)

    busy = false
    running = false
    paused = false
    if not ok then growtopia.notify("error: " .. tostring(err)) end
end

local function startRun()
    if busy then
        growtopia.notify("masih berjalan, tunggu sebentar")
        return
    end
    if running then
        growtopia.notify("sudah berjalan")
        return
    end
    running = true
    paused = false
    runThread(run)
end

local function togglePause()
    if not running then
        growtopia.notify("belum berjalan")
        return
    end
    paused = not paused
    growtopia.notify(paused and "di-pause" or "dilanjutkan")
end

local function stopRun()
    running = false
    paused = false
end

-- ===== DIALOG CONFIG =====
local function onOff(v) return v and "1" or "0" end

local function openConfig()
    growtopia.sendDialog(table.concat({
        "set_default_color|`o",
        "add_label_with_icon|big|`wGAUT Retrieve``|left|18|",
        "add_spacer|small|",
        "add_checkbox|cfg_useUT|Ambil dari UT|" .. onOff(CFG.useUT),
        "add_checkbox|cfg_useGaia|Ambil dari Gaia|" .. onOff(CFG.useGaia),
        "add_text_input|cfg_blockId|ID block (UT)|" .. CFG.blockId .. "|8|",
        "add_text_input|cfg_seedId|ID seed (Gaia)|" .. CFG.seedId .. "|8|",
        "add_text_input|cfg_filter|Filter ID (koma, kosong = semua)|" .. CFG.filter .. "|40|",
        "add_checkbox|cfg_useStorage|Bawa ke storage world|" .. onOff(CFG.useStorage),
        "add_text_input|cfg_storageWorld|Nama storage world|" .. CFG.storageWorld .. "|20|",
        "add_text_input|cfg_dropX|Drop spot X|" .. CFG.dropX .. "|5|",
        "add_text_input|cfg_dropY|Drop spot Y|" .. CFG.dropY .. "|5|",
        "add_checkbox|cfg_autoReconnect|Auto reconnect|" .. onOff(CFG.autoReconnect),
        "add_spacer|small|",
        "add_button|btn_start|`2Mulai``|noflags|0|0|",
        "add_button|btn_stop|`4Stop``|noflags|0|0|",
        "end_dialog|gaut_cfg|Tutup|Simpan|",
    }, "\n"))
end

local function readNum(pkt, key, default)
    local v = pkt:match(key .. "|(%-?%d+)")
    return tonumber(v) or default
end

local function readText(pkt, key, default)
    local v = pkt:match(key .. "|([^|\n]*)")
    if v == nil then return default end
    return v
end

local function readConfig(pkt)
    CFG.blockId      = readNum(pkt, "cfg_blockId", CFG.blockId)
    CFG.seedId       = readNum(pkt, "cfg_seedId", CFG.seedId)
    CFG.dropX        = readNum(pkt, "cfg_dropX", CFG.dropX)
    CFG.dropY        = readNum(pkt, "cfg_dropY", CFG.dropY)
    CFG.filter       = readText(pkt, "cfg_filter", CFG.filter)
    CFG.storageWorld = readText(pkt, "cfg_storageWorld", CFG.storageWorld):upper()

    local function flag(name)
        local v = pkt:match("cfg_" .. name .. "|(%d)")
        return v and v == "1"
    end
    if pkt:match("cfg_useUT|")       then CFG.useUT       = flag("useUT") end
    if pkt:match("cfg_useGaia|")     then CFG.useGaia     = flag("useGaia") end
    if pkt:match("cfg_useStorage|")  then CFG.useStorage  = flag("useStorage") end
    if pkt:match("cfg_autoReconnect|") then CFG.autoReconnect = flag("autoReconnect") end

    saveCfg()
end

-- ===== MODUL (dipanggil oleh hub) =====
local function start()
    openConfig()
end

local function stop()
    stopRun()
end

local function onPacket(pkt)
    if pkt:find("dialog_name|gaut_cfg", 1, true) then
        readConfig(pkt)
        if pkt:find("buttonClicked|btn_start", 1, true) then
            startRun()
        elseif pkt:find("buttonClicked|btn_stop", 1, true) then
            stopRun()
        else
            growtopia.notify("config disimpan")
        end
        return true
    end
    if pkt:find("text|/config", 1, true) then openConfig(); return true end
    if pkt:find("text|/start", 1, true)  then startRun(); return true end
    if pkt:find("text|/pause", 1, true)  then togglePause(); return true end
    return false
end

-- dipanggil oleh hub untuk membaca dialog mesin (jumlah isi)
local function onVariant(var, pkt)
    if not waitingCount then return false end
    if var and var.v1 == "OnDialogRequest" and type(var.v2) == "string" then
        local dlg = var.v2
        if dlg:find("itemsucker_seed", 1, true) or dlg:find("itemsucker_block", 1, true) then
            lastCount = tonumber(dlg:match("contains (%d+)")) or 0
            waitingCount = false
        end
    end
    return false
end

return {
    start = start,
    stop = stop,
    onPacket = onPacket,
    onVariant = onVariant,
    commands = {
        "/config - atur GAUT retrieve",
        "/start - mulai retrieve",
        "/pause - pause / lanjut",
        "/stop - hentikan retrieve",
    },
}