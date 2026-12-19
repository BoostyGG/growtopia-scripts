-- ==========================================
-- GAUT MANUAL (modul untuk Script Hub)
-- Kamu wrench mesin UT/Gaia -> script ambil isi -> drop di spot
-- Perintah: /config
-- ==========================================

local ID_UT, ID_GAIA = 6948, 6946
local TAKE_MAX      = 200
local CFG_FILE      = "gaut_manual.json"

local DAFTAR = {
    itemsucker_block = { kind = "UT",   nama = "Unstable Tesseract" },
    itemsucker_seed  = { kind = "GAIA", nama = "Gaia Beacon" },
}

-- smart delay: setiap jeda ditambah acak 0-15 ms
local function jitter(ms)
    sleep(ms + math.random(0, 15))
end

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
local CFG = { on = true, ut = true, gaia = true, spotWorld = "", spotX = 0, spotY = 0 }

local function loadCfg()
    local f = openPrefs()
    if not f then return end
    CFG.on        = f:get("on", CFG.on) == true or f:get("on", "") == "true"
    CFG.ut        = f:get("ut", CFG.ut) == true or f:get("ut", "") == "true"
    CFG.gaia      = f:get("gaia", CFG.gaia) == true or f:get("gaia", "") == "true"
    CFG.spotWorld = tostring(f:get("spotWorld", CFG.spotWorld))
    CFG.spotX     = tonumber(f:get("spotX", CFG.spotX)) or CFG.spotX
    CFG.spotY     = tonumber(f:get("spotY", CFG.spotY)) or CFG.spotY
end

local function saveCfg()
    local f = openPrefs()
    if not f then return end
    f:set("on", CFG.on)
    f:set("ut", CFG.ut)
    f:set("gaia", CFG.gaia)
    f:set("spotWorld", CFG.spotWorld)
    f:set("spotX", CFG.spotX)
    f:set("spotY", CFG.spotY)
    f:save()
end

loadCfg()

-- ===== STATE =====
local busy = false
local running = false
local latest = nil          -- dialog mesin terakhir yang masuk

local function note(t) growtopia.notify("[GAUT] " .. t) end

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
    while t < 5000 do
        jitter(250)
        t = t + 250
        if jumlahTas(id) > sebelum then
            jitter(300)
            return jumlahTas(id) - sebelum
        end
    end
    return 0
end

local function wrench(x, y)
    local p = getLocal()
    if not p then return end
    sendPacketRaw(false, { type = 3, value = 32, px = x, py = y, x = p.posX, y = p.posY })
end

local function bukaUlang(m)
    latest = nil
    wrench(m.x, m.y)
    local t0 = getTime()
    while not latest and getTime() - t0 < 3000 do jitter(100) end
    return latest
end

local function ambilSekali(d, amount)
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
    jitter(300)
    sendPacket(2, table.concat({
        "action|dialog_return",
        "dialog_name|itemremovedfromsucker",
        "tilex|" .. d.x .. "|",
        "tiley|" .. d.y .. "|",
        "itemtoremove|" .. amount,
        ""
    }, "\n"))
end

local function tutupMesin(d)
    sendPacket(2, table.concat({
        "action|dialog_return",
        "dialog_name|" .. d.dlg,
        "tilex|" .. d.x .. "|",
        "tiley|" .. d.y .. "|",
        "buttonClicked|close",
        ""
    }, "\n"))
end

local function moveNear(x, y)
    FindPath(x, y)
    local t0 = getTime()
    while running and getTime() - t0 < 10000 do
        local p = getLocal()
        if not p then return false end
        if math.abs(p.posX // 32 - x) <= 1 and math.abs(p.posY // 32 - y) <= 1 then
            return true
        end
        jitter(100)
    end
    return false
end

-- ===== DROP DI SPOT =====
local function dropKe(id, n)
    sendPacket(2, "action|drop\nitemID|" .. id)
    jitter(200)
    sendPacket(2, "action|dialog_return\ndialog_name|drop_item\nitemID|" .. id .. "|\ncount|" .. n .. "\n")
    jitter(500)
end

local function dropAtSpot(ids, worldAsal)
    if CFG.spotWorld == "" then
        note("spot belum di-set, klik Set posisi di /config")
        return
    end

    local pindah = CFG.spotWorld ~= worldAsal
    if pindah then
        growtopia.warpTo(CFG.spotWorld)
        local t0 = getTime()
        while running and getCurrentWorldName() ~= CFG.spotWorld and getTime() - t0 < 10000 do
            jitter(200)
        end
        if getCurrentWorldName() ~= CFG.spotWorld then
            note("gagal masuk " .. CFG.spotWorld)
            return
        end
    end

    if moveNear(CFG.spotX, CFG.spotY) then
        for id in pairs(ids) do
            local n = jumlahTas(id)
            if n > 0 then dropKe(id, n) end
        end
        note("drop selesai")
    else
        note("gagal jalan ke spot drop")
    end

    if pindah then
        growtopia.warpTo(worldAsal)
        local t0 = getTime()
        while running and getCurrentWorldName() ~= worldAsal and getTime() - t0 < 10000 do
            jitter(200)
        end
    end
end

-- ===== JOB: ambil habis satu mesin, lalu drop =====
local function job(d)
    busy = true
    running = true
    local worldAsal = getCurrentWorldName()
    local ids = {}
    local ok, err = pcall(function()
        local total = 0
        local cur = d
        while cur and cur.count > 0 do
            local amount = math.min(cur.count, TAKE_MAX)
            local sebelum = jumlahTas(cur.itemId)
            ambilSekali(cur, amount)
            local got = tungguTas(cur.itemId, sebelum)
            if got <= 0 then
                note("item tidak masuk tas, berhenti (tas penuh?)")
                break
            end
            total = total + got
            ids[cur.itemId] = true
            if got < amount then break end
            cur = bukaUlang(cur)
        end
        tutupMesin(d)
        note(d.nama .. " total ambil " .. total)
        if total > 0 then
            dropAtSpot(ids, worldAsal)
        end
    end)
    if not ok then note("error: " .. tostring(err)) end
    busy = false
    running = false
end

-- ===== DETEKSI DIALOG MESIN =====
local function onVariant(var, pkt)
    if not (var and var.v1 == "OnDialogRequest" and type(var.v2) == "string") then return false end
    local teks = var.v2

    local dlg
    if teks:find("itemsucker_block", 1, true) then dlg = "itemsucker_block"
    elseif teks:find("itemsucker_seed", 1, true) then dlg = "itemsucker_seed" end
    if not dlg then return false end

    local x = tonumber(teks:match("embed_data|tilex|(%d+)"))
    local y = tonumber(teks:match("embed_data|tiley|(%d+)"))
    if not x or not y then return false end

    local info = DAFTAR[dlg]
    local data = {
        dlg = dlg, kind = info.kind, nama = info.nama,
        x = x, y = y,
        count = tonumber(teks:match("contains (%d+)")) or 0,
        itemId = tonumber(teks:match("add_label_with_icon|small|[^|]*|left|(%d+)|")) or 0,
    }
    latest = data

    -- hanya mulai job kalau kamu sendiri yang wrench (bukan dari bukaUlang)
    if busy or not CFG.on then return false end
    if info.kind == "UT" and not CFG.ut then return false end
    if info.kind == "GAIA" and not CFG.gaia then return false end
    if data.count <= 0 or data.itemId <= 0 then return false end

    runThread(function() job(data) end)
    return false
end

-- ===== SET POSISI =====
local function setSpot()
    local p = getLocal()
    local w = getCurrentWorldName()
    if not p or not w or w == "" then
        note("masuk world dulu")
        return
    end
    CFG.spotWorld = w
    CFG.spotX = p.posX // 32
    CFG.spotY = p.posY // 32
    saveCfg()
    note("spot disimpan: " .. w .. " (" .. CFG.spotX .. "," .. CFG.spotY .. ")")
end

-- ===== DIALOG CONFIG =====
local function onOff(v) return v and "1" or "0" end

local function spotText()
    if CFG.spotWorld == "" then return "belum di-set" end
    return CFG.spotWorld .. " (" .. CFG.spotX .. "," .. CFG.spotY .. ")"
end

local function openConfig()
    growtopia.sendDialog(table.concat({
        "set_default_color|`o",
        "add_label_with_icon|big|`wGAUT Manual``|left|18|",
        "add_spacer|small|",
        "add_checkbox|cfg_on|Aktif (ambil saat wrench mesin)|" .. onOff(CFG.on),
        "add_checkbox|cfg_ut|Ambil dari UT|" .. onOff(CFG.ut),
        "add_checkbox|cfg_gaia|Ambil dari Gaia|" .. onOff(CFG.gaia),
        "add_spacer|small|",
        "add_textbox|`wSpot drop: " .. spotText() .. "``|left|",
        "add_button|btn_setspot|`9Set posisi sekarang``|noflags|0|0|",
        "end_dialog|gaut_manual_cfg|Tutup|Simpan|",
    }, "\n"))
end

local function readFlag(pkt, key, default)
    local v = pkt:match(key .. "|(%d)")
    if v == nil then return default end
    return v == "1"
end

local function readConfig(pkt)
    CFG.on   = readFlag(pkt, "cfg_on", CFG.on)
    CFG.ut   = readFlag(pkt, "cfg_ut", CFG.ut)
    CFG.gaia = readFlag(pkt, "cfg_gaia", CFG.gaia)
    saveCfg()
end

-- ===== MODUL (dipanggil oleh hub) =====
local function start()
    openConfig()
end

local function stop()
    running = false
end

local function onPacket(pkt)
    if pkt:find("dialog_name|gaut_manual_cfg", 1, true) then
        readConfig(pkt)
        if pkt:find("buttonClicked|btn_setspot", 1, true) then
            setSpot()
            openConfig()
        end
        return true
    end
    if pkt:find("text|/config", 1, true) then
        openConfig()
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
        "/config - atur GAUT manual",
    },
}