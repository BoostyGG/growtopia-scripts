-- =====================================================
--  Auto Retrieve + Drop GAUT (Gaia & UT)
--  Dibuat oleh duttside (dimodulkan untuk Script Hub)
-- =====================================================

local ID_UT    = 6948
local ID_GAIA  = 6946
local CFG_FILE = "gaut_custom.json"

local PENGATURAN = {
    MAKS_AMBIL    = 200,
    JEDA_WRENCH   = 300,
    JEDA_DIALOG   = 300,
    TUNGGU_MASUK  = 5000,
    JEDA_DROP     = 800,
    COBA_ULANG    = 3,
    LEBAR_WORLD   = 100,
    TINGGI_WORLD  = 60,
    JEDA_JALAN    = 2500,
    TAMPIL_LOG    = true,
}

-- smart delay: tiap jeda ditambah acak 15-20 ms
local function smartSleep(ms)
    sleep(ms + math.random(15, 20))
end

local DAFTAR_GAUT = {
    itemsucker_block = { nama = "Unstable Tesseract", kind = "UT" },
    itemsucker_seed  = { nama = "Gaia Beacon",        kind = "GAIA" },
}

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
local CFG = { ut = true, gaia = true, auto = true }

local function loadCfg()
    local f = openPrefs()
    if not f then return end
    CFG.ut   = f:get("ut", CFG.ut) == true or f:get("ut", "") == "true"
    CFG.gaia = f:get("gaia", CFG.gaia) == true or f:get("gaia", "") == "true"
    CFG.auto = f:get("auto", CFG.auto) == true or f:get("auto", "") == "true"
end

local function saveCfg()
    local f = openPrefs()
    if not f then return end
    f:set("ut", CFG.ut)
    f:set("gaia", CFG.gaia)
    f:set("auto", CFG.auto)
    f:save()
end

loadCfg()

-- ===== STATE =====
local armed = false        -- true hanya setelah klik Mulai di config
local running = false
local status = { sibuk = false, total = 0 }

local function catat(teks)
    if PENGATURAN.TAMPIL_LOG then log("[GAUT] " .. teks) end
end

local function kindWanted(kind)
    if kind == "UT" then return CFG.ut end
    if kind == "GAIA" then return CFG.gaia end
    return false
end

-- ===== WRENCH & TUTUP DIALOG =====
local function wrenchTile(x, y)
    local p = getLocal()
    if not p then return end
    sendPacketRaw(false, { type = 3, value = 32, px = x, py = y, x = p.posX, y = p.posY })
end

local function tutupDialog(dialog, x, y)
    sendPacket(2, table.concat({
        "action|dialog_return",
        "dialog_name|" .. dialog,
        "tilex|" .. x .. "|",
        "tiley|" .. y .. "|",
        "buttonClicked|close",
        ""
    }, "\n"))
end

-- ===== TAS =====
local function jumlahDiTas(id)
    local ok, inv = pcall(getInventory)
    if not ok or type(inv) ~= "table" then return 0 end
    for _, it in pairs(inv) do
        if it.id == id then return it.amount or 0 end
    end
    return 0
end

local function tungguMasuk(id, sebelum)
    local waktu = 0
    while waktu < PENGATURAN.TUNGGU_MASUK and running do
        smartSleep(250)
        waktu = waktu + 250
        if jumlahDiTas(id) > sebelum then
            smartSleep(300)
            return jumlahDiTas(id) - sebelum
        end
    end
    return 0
end

-- ===== AMBIL =====
local function kirimRetrieve(dialog, x, y, jumlah)
    wrenchTile(x, y)
    smartSleep(PENGATURAN.JEDA_WRENCH)

    sendPacket(2, table.concat({
        "action|dialog_return",
        "dialog_name|" .. dialog,
        "tilex|" .. x .. "|",
        "tiley|" .. y .. "|",
        "buttonClicked|retrieveitem",
        "",
        "chk_enablesucking|1",
        ""
    }, "\n"))

    smartSleep(PENGATURAN.JEDA_DIALOG)

    sendPacket(2, table.concat({
        "action|dialog_return",
        "dialog_name|itemremovedfromsucker",
        "tilex|" .. x .. "|",
        "tiley|" .. y .. "|",
        "itemtoremove|" .. jumlah,
        ""
    }, "\n"))
end

-- ===== DROP =====
local function dropItem(id, jumlah)
    sendPacket(2, "action|drop\nitemID|" .. id)
    smartSleep(200)
    sendPacket(2, "action|dialog_return\ndialog_name|drop_item\nitemID|" .. id .. "|\ncount|" .. jumlah .. "\n")
    catat("Drop " .. jumlah .. " item")
end

-- ===== LOOP AMBIL & DROP (satu mesin) =====
local function mulaiLoop(dialog, nama, x, y, isi, idItem)
    local sisa = isi
    catat(nama .. " berisi " .. isi .. ". Mulai ambil & drop.")

    while running and sisa > 0 do
        local jumlah = math.min(sisa, PENGATURAN.MAKS_AMBIL)
        local dapat = 0

        for percobaan = 1, PENGATURAN.COBA_ULANG do
            if not running then break end
            catat("Ambil " .. jumlah .. " (sisa " .. sisa .. ") percobaan " .. percobaan)
            local sebelum = jumlahDiTas(idItem)
            kirimRetrieve(dialog, x, y, jumlah)
            dapat = tungguMasuk(idItem, sebelum)
            if dapat > 0 then break end
        end

        if dapat <= 0 then
            catat("Berhenti: item tidak masuk ke tas (tas penuh?).")
            break
        end

        dropItem(idItem, dapat)
        sisa = sisa - dapat
        status.total = status.total + dapat
        smartSleep(PENGATURAN.JEDA_DROP)
    end

    -- selesai (habis atau gagal): tutup dialog mesin
    tutupDialog(dialog, x, y)
    if sisa <= 0 then
        catat("Selesai! " .. nama .. " sudah habis. Total: " .. status.total)
    end
    status.sibuk = false
end

-- ===== BACA DIALOG MESIN =====
-- mesin dikenali dari nama dialog saja, bukan dari ID di dalam teks
local function bacaMesin(teks)
    for dialog, info in pairs(DAFTAR_GAUT) do
        if teks:find(dialog, 1, true) then
            local x   = tonumber(teks:match("embed_data|tilex|(%d+)"))
            local y   = tonumber(teks:match("embed_data|tiley|(%d+)"))
            local isi = tonumber(teks:match("contains (%d+)")) or 0
            local idi = tonumber(teks:match("add_label_with_icon|small|[^|]*|left|(%d+)|")) or 0
            if x and y then
                return dialog, info.nama, info.kind, x, y, isi, idi
            end
        end
    end
end

local function saatDialog(var, pkt)
    if type(var.v1) ~= "string" or var.v1 ~= "OnDialogRequest" then return end
    if not armed or not running or status.sibuk then return end

    local dialog, nama, kind, x, y, isi, idItem = bacaMesin(tostring(var.v2 or ""))
    if not dialog then return end

    if not kindWanted(kind) then
        catat(nama .. " dilewati (tidak dipilih di config).")
        tutupDialog(dialog, x, y)
        return
    end
    if isi <= 0 then
        catat(nama .. " kosong.")
        tutupDialog(dialog, x, y)
        return
    end

    status.sibuk = true
    runThread(function()
        mulaiLoop(dialog, nama, x, y, isi, idItem)
    end)
end

-- ===== MODE AUTO: SCAN MESIN =====
local function cariMesin()
    local p = getLocal()
    if not p then return {} end
    local px, py = p.posX // 32, p.posY // 32
    local hasil = {}
    for x = 0, PENGATURAN.LEBAR_WORLD - 1 do
        for y = 0, PENGATURAN.TINGGI_WORLD - 1 do
            local ok, tile = pcall(getTile, x, y)
            if ok and type(tile) == "table" then
                if (tile.fg == ID_UT and CFG.ut) or (tile.fg == ID_GAIA and CFG.gaia) then
                    table.insert(hasil, { x = x, y = y, jarak = math.abs(x - px) + math.abs(y - py) })
                end
            end
        end
    end
    table.sort(hasil, function(a, b) return a.jarak < b.jarak end)
    return hasil
end

local function jalanKe(x, y)
    local ok, err = pcall(function() findPath(x, y - 1) end)
    if not ok then
        catat("findPath gagal: " .. tostring(err))
        return false
    end
    smartSleep(PENGATURAN.JEDA_JALAN)
    return true
end

local function mulaiOtomatis()
    local daftar = cariMesin()
    catat("Ketemu " .. #daftar .. " mesin.")

    for i, m in ipairs(daftar) do
        if not running then break end
        catat("Mesin " .. i .. "/" .. #daftar .. " di " .. m.x .. ", " .. m.y)

        jalanKe(m.x, m.y)
        wrenchTile(m.x, m.y)

        local tunggu = 0
        while not status.sibuk and running and tunggu < 3000 do
            smartSleep(200)
            tunggu = tunggu + 200
        end
        if not status.sibuk then
            catat("Dialog tidak muncul, lewati mesin ini.")
        end
        while status.sibuk and running do
            smartSleep(500)
        end
    end
    catat("Mode AUTO selesai. Total: " .. status.total)
end

-- ===== MULAI / STOP =====
local function startAll()
    if running then
        catat("Sudah berjalan.")
        return
    end
    armed = true
    running = true
    status.total = 0
    runThread(function()
        if CFG.auto then
            mulaiOtomatis()
        else
            catat("Mode manual: wrench mesin yang mau diambil.")
        end
        running = false
        armed = false
    end)
end

local function stopAll()
    running = false
    armed = false
    catat("Dihentikan. Total diambil: " .. status.total)
end

-- ===== DIALOG CONFIG =====
local function onOff(v) return v and "1" or "0" end

local function openConfig()
    growtopia.sendDialog(table.concat({
        "set_default_color|`o",
        "add_label_with_icon|big|`wGAUT Custom``|left|18|",
        "add_spacer|small|",
        "add_checkbox|cfg_ut|Ambil dari UT|" .. onOff(CFG.ut),
        "add_checkbox|cfg_gaia|Ambil dari Gaia|" .. onOff(CFG.gaia),
        "add_checkbox|cfg_auto|Mode auto (scan otomatis)|" .. onOff(CFG.auto),
        "add_spacer|small|",
        "add_button|btn_mulai|`2Mulai``|noflags|0|0|",
        "end_dialog|gaut_cfg|Tutup|Simpan|",
    }, "\n"))
end

local function readFlag(pkt, key, default)
    local v = pkt:match(key .. "|(%d)")
    if v == nil then return default end
    return v == "1"
end

local function readConfig(pkt)
    CFG.ut   = readFlag(pkt, "cfg_ut", CFG.ut)
    CFG.gaia = readFlag(pkt, "cfg_gaia", CFG.gaia)
    CFG.auto = readFlag(pkt, "cfg_auto", CFG.auto)
    saveCfg()
end

-- ===== MODUL (dipanggil oleh hub) =====
local function start()
    openConfig()
end

local function stop()
    stopAll()
end

local function onPacket(pkt)
    if pkt:find("dialog_name|gaut_cfg", 1, true) then
        readConfig(pkt)
        if pkt:find("buttonClicked|btn_mulai", 1, true) then
            startAll()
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
    onVariant = saatDialog,
    commands = {
        "/config - atur GAUT custom",
        "/stop - hentikan",
    },
}