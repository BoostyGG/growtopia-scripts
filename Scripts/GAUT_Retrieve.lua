-- ==========================================
-- GAUT CUSTOM (modul untuk Script Hub)
-- Gaia Beacon (6946) & Unstable Tesseract (6948)
-- Perintah: /config /start /pause /stop
-- ==========================================

local ID_GAIA  = 6946
local ID_UT    = 6948
local TAKE_MAX = 200
local CFG_FILE = "gaut_custom.json"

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

-- ===== CONFIG =====
local CFG = {
    useUT     = true,   -- ambil dari Unstable Tesseract
    useGaia   = true,   -- ambil dari Gaia Beacon
    autoMode  = true,   -- true = scan & wrench otomatis, false = kamu wrench sendiri
    filter    = "",     -- ID item dipisah koma. kosong = semua
    dropWorld = "",     -- spot drop (diisi lewat tombol Set posisi)
    dropX     = 0,
    dropY     = 0,
}

local function loadCfg()
    local f = openPrefs()
    if not f then return end
    CFG.useUT     = f:get("useUT", CFG.useUT) == true or f:get("useUT", "") == "true"
    CFG.useGaia   = f:get("useGaia", CFG.useGaia) == true or f:get("useGaia", "") == "true"
    CFG.autoMode  = f:get("autoMode", CFG.autoMode) == true or f:get("autoMode", "") == "true"
    CFG.filter    = tostring(f:get("filter", CFG.filter))
    CFG.dropWorld = tostring(f:get("dropWorld", CFG.dropWorld))
    CFG.dropX     = tonumber(f:get("dropX", CFG.dropX)) or CFG.dropX
    CFG.dropY     = tonumber(f:get("dropY", CFG.dropY)) or CFG.dropY
end

local function saveCfg()
    local f = openPrefs()
    if not f then return end
    f:set("useUT", CFG.useUT)
    f:set("useGaia", CFG.useGaia)
    f:set("autoMode", CFG.autoMode)
    f:set("filter", CFG.filter)
    f:set("dropWorld", CFG.dropWorld)
    f:set("dropX", CFG.dropX)
    f:set("dropY", CFG.dropY)
    f:save()
end

loadCfg()

-- ===== STATE =====
local running, paused, busy = false, false, false
local manualBusy = false
local world = nil
local filterSet = {}
local waitingFor = nil     -- mesin yang sedang kita wrench (mode auto)
local dialogReady = false
local dialogData = nil
local dropIds = {}         -- ID item yang sudah diambil dan perlu di-drop

-- ===== HELPER =====
local function note(teks)
    growtopia.notify("[GAUT] " .. teks)
end

local function humanDelay(base, spread)
    sleep(base + math.random(0, spread or 0))
end

local function alive()
    return getLocal() ~= nil and getCurrentWorldName() == world
end

local function waitPause()
    while paused and running do sleep(200) end
end

local function setFilterSet()
    filterSet = {}
    for num in tostring(CFG.filter):gmatch("%d+") do
        filterSet[tonumber(num)] = true
    end
end

local function allowed(itemId)
    if next(filterSet) == nil then return true end
    return filterSet[itemId] == true
end

local function wanted(kind)
    if kind == "UT" then return CFG.useUT end
    if kind == "GAIA" then return CFG.useGaia end
    return false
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

-- ===== ISI TAS (verifikasi, bukan dari dialog) =====
local function jumlahTas(id)
    local ok, inv = pcall(getInventory)
    if not ok or type(inv) ~= "table" then return 0 end
    for _, it in pairs(inv) do
        if it.id == id then return it.amount or 0 end
    end
    return 0
end

local function tungguTas(id, sebelum)
    local t = 0
    while running and t < 5000 do
        sleep(250)
        t = t + 250
        local now = jumlahTas(id)
        if now > sebelum then
            sleep(300)
            return jumlahTas(id) - sebelum
        end
    end
    return 0
end

-- ===== AMBIL =====
-- wrench dulu untuk membuka dialog, lalu kirim retrieve dan jumlahnya
local function takeFrom(d, amount)
    local p = getLocal()
    if not p then return end

    sendPacketRaw(false, { type = 3, value = 32, px = d.x, py = d.y, x = p.posX, y = p.posY })
    humanDelay(400, 100)

    sendPacket(2, table.concat({
        "action|dialog_return",
        "dialog_name|" .. d.dlg,
        "tilex|" .. d.x .. "|",
        "tiley|" .. d.y .. "|",
        "buttonClicked|retrieveitem",
        "",
        "chk_enablesucking|1",
        ""
    }, "\n"))
    humanDelay(400, 100)

    sendPacket(2, table.concat({
        "action|dialog_return",
        "dialog_name|itemremovedfromsucker",
        "tilex|" .. d.x .. "|",
        "tiley|" .. d.y .. "|",
        "itemtoremove|" .. amount,
        ""
    }, "\n"))
end

-- ambil semua isi satu mesin, verifikasi tiap langkah lewat tas
local function ambilSemua(d)
    if not allowed(d.itemId) then
        note("mesin " .. d.kind .. " dilewati (filter)")
        return 0
    end
    if d.count <= 0 then
        note("mesin " .. d.kind .. " kosong")
        return 0
    end

    local sisa = d.count
    local total = 0
    while running and alive() and sisa > 0 do
        local amount = math.min(sisa, TAKE_MAX)
        local got = 0
        for coba = 1, 3 do
            if not running then break end
            local sebelum = jumlahTas(d.itemId)
            takeFrom(d, amount)
            got = tungguTas(d.itemId, sebelum)
            if got > 0 then break end
        end
        if got <= 0 then
            note("item tidak masuk tas, berhenti di mesin ini")
            break
        end
        total = total + got
        sisa = sisa - got
        dropIds[d.itemId] = true
    end
    note(d.kind .. " " .. d.x .. "," .. d.y .. " total " .. total)
    return total
end

-- ===== DROP DI SPOT =====
local function dropKe(id, n)
    if id <= 0 or n <= 0 then return end
    sendPacket(2, "action|drop\nitemID|" .. id)
    humanDelay(200, 50)
    sendPacket(2, "action|dialog_return\ndialog_name|drop_item\nitemID|" .. id .. "|\ncount|" .. n .. "\n")
    humanDelay(500, 100)
end

local function dropAtSpot()
    if CFG.dropWorld == "" then
        note("spot belum di-set, klik Set posisi di /config")
        return
    end

    local crossWorld = CFG.dropWorld ~= world
    if crossWorld then
        growtopia.warpTo(CFG.dropWorld)
        local t0 = getTime()
        while running and getCurrentWorldName() ~= CFG.dropWorld and getTime() - t0 < 10000 do
            sleep(200)
        end
        if getCurrentWorldName() ~= CFG.dropWorld then
            note("gagal masuk " .. CFG.dropWorld)
            return
        end
    end

    if moveNear(CFG.dropX, CFG.dropY) then
        for id in pairs(dropIds) do
            dropKe(id, jumlahTas(id))
        end
    else
        note("gagal jalan ke spot drop")
    end
    dropIds = {}

    if crossWorld then
        growtopia.warpTo(world)
        local t0 = getTime()
        while running and getCurrentWorldName() ~= world and getTime() - t0 < 10000 do
            sleep(200)
        end
    end
end

-- ===== MODE AUTO =====
local function collectMachines()
    local list = {}
    for _, t in pairs(getTiles()) do
        if t.fg == ID_UT and CFG.useUT then
            list[#list + 1] = { kind = "UT", x = t.x, y = t.y }
        elseif t.fg == ID_GAIA and CFG.useGaia then
            list[#list + 1] = { kind = "GAIA", x = t.x, y = t.y }
        end
    end
    table.sort(list, function(a, b)
        if a.x ~= b.x then return a.x < b.x end
        return a.y < b.y
    end)
    return list
end

local function autoMesin(m)
    if not moveNear(m.x, m.y + 1) then return end

    -- wrench untuk membuka dialog, lalu tunggu onVariant mengisi dialogData
    waitingFor = m
    dialogReady = false
    dialogData = nil
    local p = getLocal()
    if not p then waitingFor = nil; return end
    sendPacketRaw(false, { type = 3, value = 32, px = m.x, py = m.y, x = p.posX, y = p.posY })

    local t0 = getTime()
    while running and not dialogReady and getTime() - t0 < 3000 do sleep(100) end
    waitingFor = nil

    if not dialogReady or not dialogData then
        note("dialog " .. m.kind .. " tidak muncul, lewati")
        return
    end
    ambilSemua(dialogData)
end

-- ===== MAIN =====
local function run()
    busy = true
    local ok, err = pcall(function()
        world = getCurrentWorldName()
        if not world or world == "" or not getLocal() then
            note("masuk world dulu")
            return
        end

        setFilterSet()
        dropIds = {}

        if CFG.autoMode then
            local list = collectMachines()
            note("mesin ditemukan: " .. #list)
            for _, m in ipairs(list) do
                if not running or not alive() then break end
                waitPause()
                if not running or not alive() then break end

                autoMesin(m)

                if next(dropIds) ~= nil and running and alive() then
                    dropAtSpot()
                end
            end
        else
            note("MODE MANUAL: wrench mesin yang mau diambil.")
            while running and alive() do
                waitPause()
                sleep(300)
            end
        end

        note("selesai")
    end)

    busy = false
    running = false
    paused = false
    waitingFor = nil
    if not ok then note("error: " .. tostring(err)) end
end

local function startRun()
    if busy then
        note("masih berjalan")
        return
    end
    if running then
        note("sudah berjalan")
        return
    end
    running = true
    paused = false
    runThread(run)
end

local function togglePause()
    if not running then
        note("belum berjalan")
        return
    end
    paused = not paused
    note(paused and "di-pause" or "dilanjutkan")
end

local function stopRun()
    running = false
    paused = false
end

-- ===== SET POSISI =====
local function setSpot()
    local p = getLocal()
    local w = getCurrentWorldName()
    if not p or not w or w == "" then
        note("masuk world dulu")
        return
    end
    CFG.dropWorld = w
    CFG.dropX = p.posX // 32
    CFG.dropY = p.posY // 32
    saveCfg()
    note("spot disimpan: " .. w .. " (" .. CFG.dropX .. "," .. CFG.dropY .. ")")
end

-- ===== DIALOG CONFIG =====
local function onOff(v) return v and "1" or "0" end

local function spotText()
    if CFG.dropWorld == "" then return "belum di-set" end
    return CFG.dropWorld .. " (" .. CFG.dropX .. "," .. CFG.dropY .. ")"
end

local function openConfig()
    growtopia.sendDialog(table.concat({
        "set_default_color|`o",
        "add_label_with_icon|big|`wGAUT Custom``|left|18|",
        "add_spacer|small|",
        "add_checkbox|cfg_useUT|Ambil dari UT|" .. onOff(CFG.useUT),
        "add_checkbox|cfg_useGaia|Ambil dari Gaia|" .. onOff(CFG.useGaia),
        "add_checkbox|cfg_autoMode|Mode auto (scan otomatis)|" .. onOff(CFG.autoMode),
        "add_text_input|cfg_filter|Filter ID item (koma, kosong = semua)|" .. CFG.filter .. "|40|",
        "add_spacer|small|",
        "add_textbox|`wSpot drop: " .. spotText() .. "``|left|",
        "add_button|btn_setspot|`9Set posisi sekarang``|noflags|0|0|",
        "add_spacer|small|",
        "add_button|btn_start|`2Mulai``|noflags|0|0|",
        "add_button|btn_stop|`4Stop``|noflags|0|0|",
        "end_dialog|gaut_custom_cfg|Tutup|Simpan|",
    }, "\n"))
end

local function readText(pkt, key, default)
    local v = pkt:match(key .. "|([^|\n]*)")
    if v == nil then return default end
    return v
end

local function readFlag(pkt, key, default)
    local v = pkt:match(key .. "|(%d)")
    if v == nil then return default end
    return v == "1"
end

local function readConfig(pkt)
    CFG.useUT    = readFlag(pkt, "cfg_useUT", CFG.useUT)
    CFG.useGaia  = readFlag(pkt, "cfg_useGaia", CFG.useGaia)
    CFG.autoMode = readFlag(pkt, "cfg_autoMode", CFG.autoMode)
    CFG.filter   = readText(pkt, "cfg_filter", CFG.filter)
    setFilterSet()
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
    if pkt:find("dialog_name|gaut_custom_cfg", 1, true) then
        readConfig(pkt)
        if pkt:find("buttonClicked|btn_setspot", 1, true) then
            setSpot()
            openConfig()
        elseif pkt:find("buttonClicked|btn_start", 1, true) then
            startRun()
        elseif pkt:find("buttonClicked|btn_stop", 1, true) then
            stopRun()
        else
            note("config disimpan")
        end
        return true
    end
    if pkt:find("text|/config", 1, true) then openConfig(); return true end
    if pkt:find("text|/start", 1, true)  then startRun(); return true end
    if pkt:find("text|/pause", 1, true)  then togglePause(); return true end
    return false
end

-- dipanggil oleh hub. Membaca dialog mesin untuk mode auto dan manual
local function onVariant(var, pkt)
    if not (var and var.v1 == "OnDialogRequest" and type(var.v2) == "string") then
        return false
    end
    local teks = var.v2

    local dlg = nil
    if teks:find("itemsucker_block", 1, true) then
        dlg = "itemsucker_block"
    elseif teks:find("itemsucker_seed", 1, true) then
        dlg = "itemsucker_seed"
    end
    if not dlg then return false end

    local x = tonumber(teks:match("embed_data|tilex|(%d+)"))
    local y = tonumber(teks:match("embed_data|tiley|(%d+)"))
    if not x or not y then return false end

    local kind = (dlg == "itemsucker_block") and "UT" or "GAIA"
    local count = tonumber(teks:match("contains (%d+)")) or 0
    local itemId = tonumber(teks:match("add_label_with_icon|small|[^|]*|left|(%d+)|")) or 0
    local data = { dlg = dlg, kind = kind, x = x, y = y, count = count, itemId = itemId }

    -- mode auto: dialog ini hasil wrench kita sendiri
    if waitingFor then
        dialogData = data
        dialogReady = true
        return false
    end

    -- mode manual: kamu wrench sendiri, script langsung ambil
    if (not CFG.autoMode) and running and not manualBusy and wanted(kind) then
        manualBusy = true
        runThread(function()
            local ok, err = pcall(function()
                if next(filterSet) == nil then setFilterSet() end
                ambilSemua(data)
                if next(dropIds) ~= nil and running and alive() then
                    dropAtSpot()
                end
            end)
            manualBusy = false
            if not ok then note("error manual: " .. tostring(err)) end
        end)
    end
    return false
end

return {
    start = start,
    stop = stop,
    onPacket = onPacket,
    onVariant = onVariant,
    commands = {
        "/config - atur GAUT custom",
        "/start - mulai ambil",
        "/pause - pause / lanjut",
        "/stop - hentikan",
    },
}