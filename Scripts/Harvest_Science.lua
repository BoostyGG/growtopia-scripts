-- ==========================================
-- AUTO SCIENCE HARVEST (jalur vertikal ular per blok 5 tile, readyharvest only)
-- ==========================================

-- ===== CONFIG =====
local SCIENCE_ID    = 928
local BLOCK_SIZE    = 5     -- lebar blok (horizontal)
local STAND_OFFSET  = 2     -- berdiri di tengah blok (index 2 = wrench 3)

local PUNCH_CHECK   = 100   -- cek setelah pukul (base)
local PUNCH_RECHECK = 100   -- cek ulang (base)
local PUNCH_GAP     = 100   -- jeda antar pukulan (base)
local PUNCH_SPREAD  = 15

local WALK_STEP     = 50
local WALK_SPREAD   = 30
local WALK_BASE     = 5000
local WALK_PER_TILE = 400

local FLY_WAIT      = 300
local FLY_SPREAD    = 30

-- ===== HELPER JEDA =====
local function humanDelay(base, spread)
    sleep(base + math.random(0, spread))
end

-- ===== TILE =====
local function isScience(x, y)
    local t = getTile(x, y)
    return t ~= nil and t.fg == SCIENCE_ID
end

local function isReady(x, y)
    local t = getTile(x, y)
    return t ~= nil and t.fg == SCIENCE_ID and t.readyharvest == true
end

-- blok horizontal: index x 0..4 = blok 0, 5..9 = blok 1, dst
local function blockOf(x)
    return x // BLOCK_SIZE
end

local function standX(k)
    return k * BLOCK_SIZE + STAND_OFFSET
end

-- ===== PUKUL =====
local function punchOne(x, y, world)
    growtopia.tileChange(x, y, 18)
    humanDelay(PUNCH_CHECK, PUNCH_SPREAD)
    if getCurrentWorldName() ~= world or not getLocal() then return end

    if isScience(x, y) then
        humanDelay(PUNCH_RECHECK, PUNCH_SPREAD)
        if isScience(x, y) then
            growtopia.tileChange(x, y, 18)
            humanDelay(PUNCH_CHECK, PUNCH_SPREAD)
            if isScience(x, y) then
                humanDelay(PUNCH_RECHECK, PUNCH_SPREAD)
            end
        end
    end

    humanDelay(PUNCH_GAP, PUNCH_SPREAD)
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
        if not q then return false end
        if math.abs(q.posX // 32 - ax) <= 2 and math.abs(q.posY // 32 - ay) <= 2 then
            return true
        end
        humanDelay(WALK_STEP, WALK_SPREAD)
    end
    return false
end

-- ===== MAIN =====
local function harvest()
    local world = getCurrentWorldName()
    if not getLocal() or not world or world == "" then
        growtopia.notify("masuk world dulu")
        return
    end

    local okFly, fly = pcall(getValue, 0, "ModFly")
    if not (okFly and fly) then
        editToggle("ModFly", true)
        humanDelay(FLY_WAIT, FLY_SPREAD)
    end

    -- kumpulkan science siap panen: byCol[k][y] = { x1, x2, ... }
    local byCol = {}
    local count = 0
    for _, t in pairs(getTiles()) do
        if t.fg == SCIENCE_ID and t.readyharvest == true then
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
        if getCurrentWorldName() ~= world or not getLocal() then break end

        -- urutan baris di blok ini: blok ganjil turun, blok genap naik (ular vertikal)
        local ys = {}
        for y in pairs(byCol[k]) do ys[#ys + 1] = y end
        table.sort(ys)
        if idx % 2 == 0 then
            local rev = {}
            for i = #ys, 1, -1 do rev[#rev + 1] = ys[i] end
            ys = rev
        end

        for _, y in ipairs(ys) do
            if getCurrentWorldName() ~= world or not getLocal() then break end

            if walkTo(standX(k), y) then
                groupsOk = groupsOk + 1

                local xs = byCol[k][y]
                table.sort(xs)
                for _, x in ipairs(xs) do
                    if getCurrentWorldName() ~= world or not getLocal() then break end
                    if isReady(x, y) then
                        punchOne(x, y, world)
                        totalPunch = totalPunch + 1
                    end
                end
            else
                groupsFail = groupsFail + 1
            end
        end

        -- label pakai angka wrench: blok index k = wrench k*5+1 .. k*5+5
        if getCurrentWorldName() == world then
            growtopia.notify("kolom " .. (k * BLOCK_SIZE + 1) .. "-" .. (k * BLOCK_SIZE + BLOCK_SIZE) .. " done")
        end
    end

    growtopia.notify("selesai | titik ok: " .. groupsOk
        .. " | gagal: " .. groupsFail
        .. " | total pukulan: " .. totalPunch)
end

runThread(harvest)