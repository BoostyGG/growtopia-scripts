d-- =====================================================
--  Auto Retrieve + Drop GAUT (Gaia & UT)
--  Dibuat oleh duttside (dimodulkan untuk Script Hub)
-- =====================================================

-- ============ PILIHAN PLAYER ============
local AUTO_WRENCH = true     -- true  = MODE AUTO (Auto find gaut & auto take item + drop )
                             -- false = MODE MANUAL (Harus wrench, auto take item & drop sampai habis)
local TARGET = "GAUT"        -- default. Bisa diganti lewat dialog pilihan (klik modul / ketik /target)
-- "UT" = ut saja | "GAIA" = gaia saja | "GAUT" = keduanya

-- ============ JANGAN DIUBAH ============
local PENGATURAN = {
    PEMBUAT       = "duttside",
    MAKS_AMBIL    = 200,
    JEDA_WRENCH   = 300,
    JEDA_DIALOG   = 300,
    TUNGGU_MASUK  = 5000,
    JEDA_DROP     = 800,
    COBA_ULANG    = 3,
    LEBAR_WORLD   = 100,
    TINGGI_WORLD  = 60,
    JEDA_JALAN    = 2500,
    JEDA_CHAT     = 1500,
    TAMPIL_LOG    = true,
}

-- smart delay: tiap jeda ditambah acak 15-20 ms
local SMART_MIN = 15
local SMART_MAX = 20
local function smartSleep(ms)
    sleep(ms + math.random(SMART_MIN, SMART_MAX))
end

local ID_UT   = 6948
local ID_GAIA = 6946

local DAFTAR_GAUT = {
    itemsucker_block = { id = ID_UT,   nama = "Unstable Tesseract" },
    itemsucker_seed  = { id = ID_GAIA, nama = "Gaia Beacon" },
}

-- nama target yang tampil di chat dan dialog
local NAMA_TARGET = { UT = "UT", GAIA = "Gaia", GAUT = "Gaut" }

-- rapikan isi TARGET (salah ketik dianggap GAUT)
TARGET = string.upper(TARGET)
if not NAMA_TARGET[TARGET] then TARGET = "GAUT" end

local status = { sibuk = false, jalan = false, otomatis = false, total = 0 }

local function catat(teks)
    if PENGATURAN.TAMPIL_LOG then log("[GAUT] " .. teks) end
end

local function chat(teks)
    sendPacket(2, "action|input\n|text|" .. teks)
end

-- ===== FILTER TARGET =====
local function targetCocok(fg)
    if TARGET == "UT" then
        return fg == ID_UT
    elseif TARGET == "GAIA" then
        return fg == ID_GAIA
    else
        return fg == ID_UT or fg == ID_GAIA
    end
end

-- ===== WRENCH TILE =====
local function wrenchTile(x, y)
    local p = getLocal()
    local pkt = {}
    pkt.type  = 3
    pkt.value = 32
    pkt.px    = x
    pkt.py    = y
    pkt.x     = p.posX
    pkt.y     = p.posY
    sendPacketRaw(false, pkt)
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
    while waktu < PENGATURAN.TUNGGU_MASUK do
        smartSleep(250)
        waktu = waktu + 250
        if jumlahDiTas(id) > sebelum then
            smartSleep(300)
            return jumlahDiTas(id) - sebelum
        end
    end
    return 0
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
    status.jalan = true
    catat(nama .. " berisi " .. isi .. ". Mulai ambil & drop.")

    while status.jalan and sisa > 0 do
        local jumlah = math.min(sisa, PENGATURAN.MAKS_AMBIL)
        local dapat = 0

        for percobaan = 1, PENGATURAN.COBA_ULANG do
            if not status.jalan then break end
            catat("Ambil " .. jumlah .. " (sisa " .. sisa .. ") percobaan " .. percobaan)
            local sebelum = jumlahDiTas(idItem)
            kirimRetrieve(dialog, x, y, jumlah)
            dapat = tungguMasuk(idItem, sebelum)
            if dapat > 0 then break end
            catat("Item belum masuk, coba lagi...")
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

    if sisa <= 0 then
        catat("Selesai! " .. nama .. " sudah habis. Total: " .. status.total)
    end
    status.jalan = false
    status.sibuk = false
end

-- ===== BACA DIALOG =====
local function bacaGAUT(teks)
    for dialog, info in pairs(DAFTAR_GAUT) do
        if teks:find(dialog) and teks:find("|" .. info.id .. "|") then
            local x   = teks:match("embed_data|tilex|(%d+)")
            local y   = teks:match("embed_data|tiley|(%d+)")
            local isi = teks:match("contains (%d+)")
            local idi = teks:match("add_label_with_icon|small|[^|]*|left|(%d+)|")
            if x and y and isi and idi then
                return dialog, info.nama, tonumber(x), tonumber(y), tonumber(isi), tonumber(idi)
            end
        end
    end
end

local function saatDialog(var, pkt)
    if type(var.v1) ~= "string" or var.v1 ~= "OnDialogRequest" then return end
    if status.sibuk then return end

    local dialog, nama, x, y, isi, idItem = bacaGAUT(tostring(var.v2 or ""))
    if not dialog then return end

    -- cek apakah mesin ini sesuai TARGET
    local idMesin = DAFTAR_GAUT[dialog].id
    if not targetCocok(idMesin) then
        catat(nama .. " dilewati (TARGET: " .. TARGET .. ").")
        return
    end

    if isi <= 0 then
        catat(nama .. " kosong.")
        return
    end

    status.sibuk = true
    runThread(function()
        mulaiLoop(dialog, nama, x, y, isi, idItem)
    end)
end

-- ===== MODE AUTO WRENCH =====
local function cariSemuaGAUT()
    local p = getLocal()
    local px, py = p.posX // 32, p.posY // 32
    local hasil = {}
    for x = 0, PENGATURAN.LEBAR_WORLD - 1 do
        for y = 0, PENGATURAN.TINGGI_WORLD - 1 do
            local ok, tile = pcall(getTile, x, y)
            if ok and type(tile) == "table" and targetCocok(tile.fg) then
                table.insert(hasil, { x = x, y = y, jarak = math.abs(x - px) + math.abs(y - py) })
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
    if status.otomatis then return end
    status.otomatis = true
    runThread(function()
        local daftar = cariSemuaGAUT()
        catat("Target: " .. TARGET .. ". Ketemu " .. #daftar .. " mesin di world.")

        for i, m in ipairs(daftar) do
            if not status.otomatis then break end
            catat("Mesin " .. i .. "/" .. #daftar .. " di " .. m.x .. ", " .. m.y)

            jalanKe(m.x, m.y)
            wrenchTile(m.x, m.y)

            local tunggu = 0
            while not status.sibuk and tunggu < 3000 do
                smartSleep(200)
                tunggu = tunggu + 200
            end
            if not status.sibuk then
                catat("Dialog tidak muncul, lewati mesin ini (kosong atau terlalu jauh).")
            end

            while status.sibuk and status.otomatis do
                smartSleep(500)
            end
        end

        catat("Mode AUTO selesai. Total: " .. status.total)
        status.otomatis = false
    end)
end

local function stopRetrieve()
    status.jalan = false
    status.otomatis = false
    catat("Dihentikan. Total diambil: " .. status.total)
end

-- ===== MULAI RETRIEVE =====
local function startAll()
    if status.jalan or status.otomatis then
        catat("Masih berjalan.")
        return
    end

    catat("Aktif. Dibuat oleh " .. PENGATURAN.PEMBUAT .. ". Target: " .. NAMA_TARGET[TARGET])

    runThread(function()
        local namaMode   = AUTO_WRENCH and "auto" or "manual"
        local namaTarget = NAMA_TARGET[TARGET]

        chat("`2Fitur Retrieve aktif sir!")
        smartSleep(PENGATURAN.JEDA_CHAT)
        chat("Mode: " .. namaMode)
        smartSleep(PENGATURAN.JEDA_CHAT)
        chat("TARGET : " .. namaTarget)
        smartSleep(PENGATURAN.JEDA_CHAT)

        if AUTO_WRENCH then
            catat("MODE AUTO aktif, target: " .. TARGET)
            mulaiOtomatis()
        else
            catat("MODE MANUAL, target: " .. TARGET .. ". Wrench mesin yang sesuai, sisanya otomatis.")
        end
    end)
end

-- ===== DIALOG PILIHAN TARGET =====
local function openTarget()
    growtopia.sendDialog(table.concat({
        "set_default_color|`o",
        "add_label_with_icon|big|`wPilih Target GAUT``|left|18|",
        "add_spacer|small|",
        "add_button|tgt_UT|`wUnstable Tesseract (UT)``|noflags|0|0|",
        "add_button|tgt_GAIA|`wGaia Beacon``|noflags|0|0|",
        "add_button|tgt_GAUT|`wKeduanya (GAUT)``|noflags|0|0|",
        "end_dialog|gaut_target|Tutup||",
    }, "\n"))
end

-- ===== MODUL (dipanggil oleh hub) =====
local function start()
    openTarget()
end

local function stop()
    stopRetrieve()
end

local function onPacket(pkt)
    if pkt:find("dialog_name|gaut_target", 1, true) then
        local pilih = pkt:match("buttonClicked|tgt_(%u+)")
        if pilih and NAMA_TARGET[pilih] then
            TARGET = pilih
            startAll()
        end
        return true
    end
    if pkt:find("text|/target", 1, true) then
        openTarget()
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
        "/target - pilih UT, Gaia, atau GAUT",
        "/stop - hentikan GAUT",
    },
}