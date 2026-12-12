-- ==========================================
-- AUTO SCIENCE HARVEST (modul untuk Script Hub)
-- Config lewat /config. Perintah: /config /start /stop
-- ==========================================

-- ===== CONFIG (muncul di dialog /config) =====
local function getPrefs()
    if Preferences then return Preferences end
    local ok, m = pcall(require, "Preferences")
    if ok and m then return m end
    ok, m = pcall(require, "preferences")
    if ok and m then return m end
    return nil
end

local CFG_FILE = "science_cfg.json"
local CFG = {
    scienceId  = 928,   -- ID science station
    punchCheck = 100,   -- jeda setelah pukul sebelum cek tile (ms)
    punchGap   = 200,   -- jeda antar pukulan (ms)
    useRetry   = true,  -- pukul ulang sekali kalau tile belum berubah
    retryDelay = 100,   -- jeda sebelum pukul ulang (ms)
    useFly     = true,  -- nyalakan ModFly kalau belum aktif
}
local function loadCfg()
    local P = getPrefs()
    if not P then return end
    local ok, f = pcall(function()
        local x = P:new(CFG_FILE)
        pcall(function() x:load() end)
        return x
    end)
    if not ok or not f then return end
    CFG.scienceId  = tonumber(f:get("scienceId", CFG.scienceId)) or CFG.scienceId
    CFG.punchCheck = tonumber(f:get("punchCheck", CFG.punchCheck)) or CFG.punchCheck
    CFG.punchGap   = tonumber(f:get("punchGap", CFG.punchGap)) or CFG.punchGap
    CFG.retryDelay = tonumber(f:get("retryDelay", CFG.retryDelay)) or CFG.retryDelay
    local retry = f:get("useRetry", nil)
    if retry ~= nil then CFG.useRetry = (retry == true or retry == "true") end
    local fly = f:get("useFly", nil)
    if fly ~= nil then CFG.useFly = (fly == true or fly == "true") end
end
loadCfg()

-- ===== KONSTANTA (tidak di dialog) =====
local BLOCK_SIZE    = 5     -- lebar blok, pola 5 tile
local STAND_OFFSET  = 2     -- berdiri di tengah blok (index 2 = wrench 3)
local WALK_BASE     = 5000  -- batas waktu jalan dasar (ms)
local WALK_PER_TILE = 400   -- tambahan batas waktu per tile jarak (ms)
local PUNCH_SPREAD  = 15    -- acak tambahan untuk jeda pukul (ms)
local WALK_STEP     = 50    -- jeda saat menunggu karakter jalan (ms)
local WALK_SPREAD   = 30    -- acak tambahan untuk jeda jalan (ms)

local running = false
local flyByUs = false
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
    return x // BLOCK_SIZE
end

local function standX(k)
    return k * BLOCK_SIZE + STAND_OFFSET
end

-- ===== PUKUL =====
local function punchOne(x, y, world)
    growtopia.tileChange(x, y, 18)
    humanDelay(CFG.punchCheck, PUNCH_SPREAD)
    if not alive(world) then return end

    if CFG.useRetry and isScience(x, y) then
        humanDelay(CFG.retryDelay, PUNCH_SPREAD)
        if isScience(x, y) then
            growtopia.tileChange(x, y, 18)
            humanDelay(CFG.punchCheck, PUNCH_SPREAD)
        end
    end

    humanDelay(CFG.punchGap, PUNCH_SPREAD)
end

-- ===== JALAN =====
local function walkTo(ax, ay)
    local p = getLocal()
    if not p then return false end

    local d = math.abs(p.posX // 32 - ax) + math.abs(p.posY // 32 - ay)
    local limit = WALK_BASE + d * WALK_PER_TILE

    FindPath(ax, ay)
    local t0 = getTime()
    while getTime() - t0 < limit do
        local q = getLocal()
        if not q or not running then return false end
        if math.abs(q.posX // 32 - ax) <= 2 and math.abs(q.posY // 32 - ay) <= 2 then
            return true
        end
        humanDelay(WALK_STEP, WALK_SPREAD)
    end
    return false
end

-- ===== MAIN (isi harvest) =====
local function harvestBody()
    if CFG.useFly then
    local okFly, fly = pcall(getValue, 0, "ModFly")
    if not (okFly and fly) then
        editToggle("ModFly", true)
        flyByUs = true
        humanDelay(300, 30)
    end
end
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

    local ks = {}
    for k in pairs(byCol) do ks[#ks + 1] = k end
    table.sort(ks)

    local groupsOk, groupsFail, totalPunch = 0, 0, 0

    for idx, k in ipairs(ks) do
        if not alive(world) then break end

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
            local from = k * BLOCK_SIZE + 1
            growtopia.notify("kolom " .. from .. "-" .. (from + BLOCK_SIZE - 1) .. " done")
        end
    end

    growtopia.notify("selesai | titik ok: " .. groupsOk
        .. " | gagal: " .. groupsFail
        .. " | total pukulan: " .. totalPunch)
end

-- ===== WRAPPER & KONTROL =====
local function harvest()
    busy = true
    local ok, err = pcall(harvestBody)
    busy = false
    running = false
    if flyByUs then
        pcall(editToggle, "ModFly", false)
        flyByUs = false
    end
    if not ok then growtopia.notify("error: " .. tostring(err)) end
end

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
local function onOff(v) return v and "1" or "0" end

local function openConfig()
    growtopia.sendDialog(table.concat({
        "set_default_color|`o",
        "add_label_with_icon|big|`wAuto Science Harvest``|left|18|",
        "add_spacer|small|",
        "add_text_input|cfg_scienceId|ID science|" .. CFG.scienceId .. "|6|",
        "add_text_input|cfg_punchCheck|Cek setelah pukul (ms)|" .. CFG.punchCheck .. "|5|",
        "add_text_input|cfg_punchGap|Jeda antar pukul (ms)|" .. CFG.punchGap .. "|5|",
        "add_checkbox|cfg_useRetry|Pukul ulang kalau belum berubah|" .. onOff(CFG.useRetry),
        "add_text_input|cfg_retryDelay|Jeda sebelum pukul ulang (ms)|" .. CFG.retryDelay .. "|5|",
        "add_checkbox|cfg_useFly|Pakai fly|" .. onOff(CFG.useFly),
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
    CFG.scienceId  = readNum(pkt, "cfg_scienceId", CFG.scienceId)
    CFG.punchCheck = math.max(0, readNum(pkt, "cfg_punchCheck", CFG.punchCheck))
    CFG.punchGap   = math.max(0, readNum(pkt, "cfg_punchGap", CFG.punchGap))
    CFG.retryDelay = math.max(0, readNum(pkt, "cfg_retryDelay", CFG.retryDelay))
    local retry = pkt:match("cfg_useRetry|(%d)")
    if retry then CFG.useRetry = (retry == "1") end
    local fly = pkt:match("cfg_useFly|(%d)")
    if fly then CFG.useFly = (fly == "1") end
    local function readConfig(pkt)
    saveCfg()
end
end
local function saveCfg()
    local P = getPrefs()
    if not P then return end
    local ok, f = pcall(function()
        local x = P:new(CFG_FILE)
        pcall(function() x:load() end)
        return x
    end)
    if not ok or not f then return end
    f:set("scienceId", CFG.scienceId)
    f:set("punchCheck", CFG.punchCheck)
    f:set("punchGap", CFG.punchGap)
    f:set("retryDelay", CFG.retryDelay)
    f:set("useRetry", CFG.useRetry)
    f:set("useFly", CFG.useFly)
    f:save()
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
return {
    start = start,
    stop = stop,
    onPacket = onPacket,
    commands = {
        "/config - atur pengaturan harvest",
        "/start - mulai harvest",
        "/stop - hentikan harvest",
    },
}