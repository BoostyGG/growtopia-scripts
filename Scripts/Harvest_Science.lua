-- ==========================================
-- AUTO SCIENCE HARVEST (modul untuk Script Hub)
-- repo: BoostyGG/growtopia-scripts/Scripts/Harvest_Science.lua
-- Dibuka lewat /menu di hub. Config lewat /config.
-- ==========================================

-- ===== CONFIG (default, bisa diubah lewat dialog /config) =====
local CFG = {
    scienceId    = 928,   -- ID science station
    blockSize    = 5,     -- lebar blok (horizontal)
    standOffset  = 2,     -- posisi berdiri di dalam blok (index 2 = wrench 3)
    punchCheck   = 100,   -- cek setelah pukul (ms, base)
    punchRecheck = 100,   -- cek ulang (ms, base)
    punchGap     = 200,   -- jeda antar pukulan (ms, base)
    punchSpread  = 15,    -- tambahan acak untuk jeda pukul
    walkStep     = 50,    -- jeda saat menunggu karakter jalan (ms, base)
    walkSpread   = 30,
    walkBase     = 5000,  -- batas waktu jalan dasar (ms)
    walkPerTile  = 400,   -- tambahan batas waktu per tile jarak
    useFly       = true,  -- nyalakan ModFly kalau belum aktif
}

local running = false
local busy = false

-- ===== HELPER =====
local function humanDelay(base, spread)
    sleep(base + math.random(0, spread))
end

local function alive(world)
    return running and getCurrentWorldName() == world and getLocal() ~= nil
end

local function isScience(x, y)
    local t = getTile(x, y)
    return t ~= nil and t.fg == CFG.scienceId
end

local function isReady(x, y)
    local t = getTile(x, y)
    return t ~= nil and t.fg == CFG.scienceId and t.readyharvest == true
end

local function blockOf(x)
    return x // CFG.blockSize
end

local function standX(k)
    return k * CFG.blockSize + CFG.standOffset
end

-- ===== PUKUL =====
local function punchOne(x, y, world)
    growtopia.tileChange(x, y, 18)
    humanDelay(CFG.punchCheck, CFG.punchSpread)
    if not alive(world) then return end

    if isScience(x, y) then
        humanDelay(CFG.punchRecheck, CFG.punchSpread)
        if isScience(x, y) then
            growtopia.tileChange(x, y, 18)
            humanDelay(CFG.punchCheck, CFG.punchSpread)
            if isScience(x, y) then
                humanDelay(CFG.punchRecheck, CFG.punchSpread)
            end
        end
    end

    humanDelay(CFG.punchGap, CFG.punchSpread)
end

-- ===== JALAN =====
local function walkTo(ax, ay)
    local p = getLocal()
    if not p then return false end

    local d = math.abs(p.posX // 32 - ax) + math.abs(p.posY // 32 - ay)
    local limit = CFG.walkBase + d * CFG.walkPerTile

    FindPath(ax, ay)
    local t0 = getTime()
    while getTime() - t0 < limit do
        local q = getLocal()
        if not q or not running then return false end
        if math.abs(q.posX // 32 - ax) <= 2 and math.abs(q.posY // 32 - ay) <= 2 then
            return true
        end
        humanDelay(CFG.walkStep, CFG.walkSpread)
    end
    return false
end

-- ===== MAIN (isi harvest) =====
local function harvestBody()
    local world = getCurrentWorldName()
    if not getLocal() or not world or world == "" then
        growtopia.notify("masuk world dulu")
        return
    end

    if CFG.useFly then
        local okFly, fly = pcall(getValue, 0, "ModFly")
        if not (okFly and fly) then
            editToggle("ModFly", true)
            humanDelay(300, 30)
        end
    end

    -- kumpulkan science siap panen: byCol[blok][y] = { x1, x2, ... }
    local byCol, count = {}, 0
    for _, t in pairs(getTiles()) do
        if t.fg == CFG.scienceId and t.readyharvest == true then
            local k = blockOf(t.x)
            byCol[k] = byCol[k] or {}
            byCol[k][t.y] = byCol[k][t.y] or {}
            table.insert(byCol[k][t.y], t.x)
            count = count + 1
        end
    end

    if count == 0 then
        growtopia.notify("tidak ada science yang siap panen")
        return
    end

    -- urutan blok: kiri ke kanan
    local ks = {}
    for k in pairs(byCol) do ks[#ks + 1] = k end
    table.sort(ks)

    local groupsOk, groupsFail, totalPunch = 0, 0, 0

    for idx, k in ipairs(ks) do
        if not alive(world) then break end

        -- blok pertama turun (atas ke bawah), blok berikutnya naik, begitu seterusnya
        local ys = {}
        for y in pairs(byCol[k]) do ys[#ys + 1] = y end
        table.sort(ys)
        if idx % 2 == 0 then
            local rev = {}
            for i = #ys, 1, -1 do rev[#rev + 1] = ys[i] end
            ys = rev
        end

        for _, y in ipairs(ys) do
            if not alive(world) then break end

            if walkTo(standX(k), y) then
                groupsOk = groupsOk + 1
                local xs = byCol[k][y]
                table.sort(xs)
                for _, x in ipairs(xs) do
                    if not alive(world) then break end
                    if isReady(x, y) then
                        punchOne(x, y, world)
                        totalPunch = totalPunch + 1
                    end
                end
            else
                groupsFail = groupsFail + 1
            end
        end

        if alive(world) then
            local from = k * CFG.blockSize + 1
            growtopia.notify("kolom " .. from .. "-" .. (from + CFG.blockSize - 1) .. " done")
        end
    end

    growtopia.notify("selesai | titik ok: " .. groupsOk
        .. " | gagal: " .. groupsFail
        .. " | total pukulan: " .. totalPunch)
end

-- ===== WRAPPER HARVEST =====
local function harvest()
    busy = true
    local ok, err = pcall(harvestBody)
    busy = false
    running = false
    if not ok then growtopia.notify("error: " .. tostring(err)) end
end

-- ===== KONTROL =====
local function startHarvest()
    if busy then
        growtopia.notify("masih berhenti, tunggu sebentar")
        return
    end
    if running then
        growtopia.notify("sudah berjalan")
        return
    end
    running = true
    runThread(harvest)
end

local function stopHarvest()
    running = false
end

-- ===== DIALOG CONFIG =====
local function openConfig()
    growtopia.sendDialog(table.concat({
        "set_default_color|`o",
        "add_label_with_icon|big|`wAuto Science Harvest``|left|18|",
        "add_spacer|small|",
        "add_text_input|cfg_scienceId|ID science|" .. CFG.scienceId .. "|6|",
        "add_text_input|cfg_blockSize|Lebar blok|" .. CFG.blockSize .. "|2|",
        "add_text_input|cfg_standOffset|Posisi berdiri (index)|" .. CFG.standOffset .. "|2|",
        "add_text_input|cfg_punchGap|Jeda antar pukul (ms)|" .. CFG.punchGap .. "|5|",
        "add_text_input|cfg_walkBase|Batas jalan dasar (ms)|" .. CFG.walkBase .. "|6|",
        "add_checkbox|cfg_useFly|Pakai fly|" .. (CFG.useFly and "1" or "0"),
        "add_spacer|small|",
        "add_button|btn_start|`2Mulai``|noflags|0|0|",
        "add_button|btn_stop|`4Stop``|noflags|0|0|",
        "end_dialog|science_cfg|Tutup|Simpan|",
    }, "\n"))
end

local function readNum(pkt, key, default)
    local v = pkt:match(key .. "|(%-?%d+)")
    return tonumber(v) or default
end

local function readConfig(pkt)
    CFG.scienceId   = readNum(pkt, "cfg_scienceId", CFG.scienceId)
    CFG.blockSize   = math.max(1, readNum(pkt, "cfg_blockSize", CFG.blockSize))
    CFG.standOffset = readNum(pkt, "cfg_standOffset", CFG.standOffset)
    CFG.punchGap    = math.max(0, readNum(pkt, "cfg_punchGap", CFG.punchGap))
    CFG.walkBase    = math.max(0, readNum(pkt, "cfg_walkBase", CFG.walkBase))
    local fly = pkt:match("cfg_useFly|(%d)")
    if fly then CFG.useFly = (fly == "1") end
end

-- ===== MODUL (dipanggil oleh hub) =====
local function start()
    openConfig()
end

local function stop()
    stopHarvest()
end

local function onPacket(pkt)
    if pkt:find("dialog_name|science_cfg", 1, true) then
        readConfig(pkt)
        if pkt:find("buttonClicked|btn_start", 1, true) then
            startHarvest()
        elseif pkt:find("buttonClicked|btn_stop", 1, true) then
            stopHarvest()
        else
            growtopia.notify("config disimpan")
        end
        return true
    end
    if pkt:find("text|/config", 1, true) then openConfig(); return true end
    if pkt:find("text|/start", 1, true)  then startHarvest(); return true end
    return false
end

return { start = start, stop = stop, onPacket = onPacket }