-- ==========================================
-- GAUT RETRIEVE (modul untuk Script Hub)
-- Gaia Beacon (6946) dan Unstable Tesseract (6948)
-- Perintah: /config /start /pause /stop
-- ==========================================

local GAIA_ID  = 6946
local UT_ID    = 6948
local CFG_FILE = "gaut_cfg.json"
local TAKE_MAX = 200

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
    filter    = "",     -- ID item dipisah koma. kosong = ambil semua
    dropWorld = "",     -- world spot drop (diisi lewat tombol Set posisi)
    dropX     = 0,
    dropY     = 0,
}

local function loadCfg()
    local f = openPrefs()
    if not f then return end
    CFG.useUT     = f:get("useUT", CFG.useUT) == true or f:get("useUT", "") == "true"
    CFG.useGaia   = f:get("useGaia", CFG.useGaia) == true or f:get("useGaia", "") == "true"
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
    f:set("filter", CFG.filter)
    f:set("dropWorld", CFG.dropWorld)
    f:set("dropX", CFG.dropX)
    f:set("dropY", CFG.dropY)
    f:save()
end

loadCfg()

-- ===== STATE =====
local running, paused, busy = false, false, false
local world = nil
local waitingDialog = false
local dialogInfo = nil         -- { count, itemId, name } dari dialog mesin
local dropIds = {}             -- ID item yang diambil di run ini
local pendingDropId, pendingDropCount = 0, 0
local dropConfirmed = false
local filterSet = {}

-- ===== HELPER =====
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

-- ===== MESIN =====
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

-- buka dialog mesin (wrench), baca isinya, lalu ambil kalau lolos filter
-- return: jumlah yang diminta, ID item
local function takeFrom(m)
    local p = getLocal()
    if not p then return 0, 0 end
    local dlg = (m.kind == "UT") and "itemsucker_block" or "itemsucker_seed"

    waitingDialog = true
    dialogInfo = nil
    sendPacketRaw(false, { type = 3, value = 32, px = m.x, py = m.y, x = p.posX, y = p.posY })

    local t0 = getTime()
    while waitingDialog and getTime() - t0 < 3000 do sleep(100) end
    waitingDialog = false

    if not dialogInfo then
        growtopia.notify("dialog " .. m.kind .. " tidak terbaca, dilewati")
        return 0, 0
    end

    local info = dialogInfo
    if info.count == 0 then
        growtopia.notify("kosong " .. m.kind .. " " .. m.x .. "," .. m.y)
        return 0, 0
    end

    if not allowed(info.itemId) then
        sendPacket(2,
            "action|dialog_return\n" ..
            "dialog_name|" .. dlg .. "\n" ..
            "tilex|" .. m.x .. "|\n" ..
            "tiley|" .. m.y .. "|\n" ..
            "buttonClicked|close\n")
        return 0, 0
    end

    local amount = (info.count > 0) and math.min(info.count, TAKE_MAX) or TAKE_MAX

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

    return amount, info.itemId
end

-- ===== DROP =====
local function dropOne(id, count)
    pendingDropId, pendingDropCount = id, count
    dropConfirmed = false

    growtopia.dropItem(id)

    local t0 = getTime()
    while running and not dropConfirmed and getTime() - t0 < 4000 do
        sleep(100)
    end

    if not dropConfirmed then
        growtopia.notify("drop ID " .. id .. " tidak terkonfirmasi")
    end
    pendingDropId, pendingDropCount = 0, 0
    humanDelay(400, 100)
end

local function dropAtSpot()
    if CFG.dropWorld == "" then
        growtopia.notify("spot belum di-set, klik Set posisi di /config")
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
            growtopia.notify("gagal masuk " .. CFG.dropWorld)
            return
        end
    end

    if not moveNear(CFG.dropX, CFG.dropY) then
        growtopia.notify("gagal jalan ke spot drop")
    else
        for id in pairs(dropIds) do
            local cnt = growtopia.checkInventoryCount(id)
            if cnt and cnt > 0 then
                dropOne(id, cnt)
            end
        end
    end

    if crossWorld then
        growtopia.warpTo(world)
        local t0 = getTime()
        while running and getCurrentWorldName() ~= world and getTime() - t0 < 10000 do
            sleep(200)
        end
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
        dropIds = {}

        local list = collectMachines()
        growtopia.notify("mesin ditemukan: " .. #list)

        local took = 0
        for _, m in ipairs(list) do
            if not running or not alive() then break end
            waitPause()
            if not running or not alive() then break end

            if moveNear(m.x, m.y + 1) then
                local amount, itemId = takeFrom(m)
                if amount > 0 then
                    took = took + amount
                    if itemId and itemId > 0 then dropIds[itemId] = true end
                    growtopia.notify("ambil " .. m.kind .. " " .. m.x .. "," .. m.y .. " x" .. amount)
                end
            end
        end

        if took > 0 and running and alive() then
            dropAtSpot()
        end

        growtopia.notify("selesai | total diambil: " .. took)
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

-- ===== SET POSISI =====
local function setSpot()
    local p = getLocal()
    local w = getCurrentWorldName()
    if not p or not w or w == "" then
        growtopia.notify("masuk world dulu")
        return
    end
    CFG.dropWorld = w
    CFG.dropX = p.posX // 32
    CFG.dropY = p.posY // 32
    saveCfg()
    growtopia.notify("spot disimpan: " .. w .. " (" .. CFG.dropX .. "," .. CFG.dropY .. ")")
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
        "add_label_with_icon|big|`wGAUT Retrieve``|left|18|",
        "add_spacer|small|",
        "add_checkbox|cfg_useUT|Ambil dari UT|" .. onOff(CFG.useUT),
        "add_checkbox|cfg_useGaia|Ambil dari Gaia|" .. onOff(CFG.useGaia),
        "add_text_input|cfg_filter|Filter ID item (koma, kosong = semua)|" .. CFG.filter .. "|40|",
        "add_spacer|small|",
        "add_textbox|`wSpot drop: " .. spotText() .. "``|left|",
        "add_button|btn_setspot|`9Set posisi sekarang``|noflags|0|0|",
        "add_spacer|small|",
        "add_button|btn_start|`2Mulai``|noflags|0|0|",
        "add_button|btn_stop|`4Stop``|noflags|0|0|",
        "end_dialog|gaut_cfg|Tutup|Simpan|",
    }, "\n"))
end

local function readText(pkt, key, default)
    local v = pkt:match(key .. "|([^|\n]*)")
    if v == nil then return default end
    return v
end

local function readConfig(pkt)
    if pkt:match("cfg_useUT|")   then CFG.useUT   = pkt:match("cfg_useUT|(%d)") == "1" end
    if pkt:match("cfg_useGaia|") then CFG.useGaia = pkt:match("cfg_useGaia|(%d)") == "1" end
    CFG.filter = readText(pkt, "cfg_filter", CFG.filter)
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
    if pkt:find("dialog_name|gaut_cfg", 1, true) then
        readConfig(pkt)
        if pkt:find("buttonClicked|btn_setspot", 1, true) then
            setSpot()
            openConfig()
        elseif pkt:find("buttonClicked|btn_start", 1, true) then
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

-- dipanggil oleh hub. Membaca dialog mesin dan mengonfirmasi drop_item
local function onVariant(var, pkt)
    if not (var and var.v1 == "OnDialogRequest" and type(var.v2) == "string") then
        return false
    end
    local dlg = var.v2

    if waitingDialog and (dlg:find("itemsucker_seed", 1, true) or dlg:find("itemsucker_block", 1, true)) then
        local count = tonumber(dlg:match("contains (%d+)")) or -1
        local itemId = tonumber(dlg:match("add_label_with_icon|%w+|[^|]*|%w+|(%d+)|")) or 0
        local name = dlg:match("`%d([^`]+)``")
        dialogInfo = { count = count, itemId = itemId, name = name }
        waitingDialog = false
        return false
    end

    if dlg:find("drop_item", 1, true) and pendingDropId ~= 0 and pendingDropCount > 0 then
        growtopia.confirmDropItem(pendingDropId, pendingDropCount)
        dropConfirmed = true
        return true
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