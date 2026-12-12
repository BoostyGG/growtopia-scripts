-- ==========================================
-- WORLD LIST (modul selalu aktif: /add dan /list)
-- Default kategori: FARM dan SHOP
-- ==========================================
local function getPrefs()
    if Preferences then return Preferences end
    local ok, m = pcall(require, "Preferences")
    if ok and m then return m end
    ok, m = pcall(require, "preferences")
    if ok and m then return m end
    return nil
end

local P = getPrefs()
if not P then
    growtopia.notify("World List: Preferences tidak ditemukan")
end
local FILE = "world_list.json"
local DEFAULT_CATS = { "FARM", "SHOP" }

local lastCats, lastWorlds = {}, {}

local function store()
    if not P then return nil end
    local f = P:new(FILE)
    pcall(function() f:load() end)
    return f
end

local function split(s)
    local out = {}
    if not s or s == "" then return out end
    for item in s:gmatch("[^,]+") do out[#out + 1] = item end
    return out
end

local function uniqSorted(list)
    local seen, out = {}, {}
    for _, v in ipairs(list) do
        if v ~= "" and not seen[v] then
            seen[v] = true
            out[#out + 1] = v
        end
    end
    table.sort(out)
    return out
end

local function has(list, v)
    for _, x in ipairs(list) do
        if x == v then return true end
    end
    return false
end

local function getCats(f)
    local cats = split(f:get("cats", ""))
    if #cats == 0 then
        for _, c in ipairs(DEFAULT_CATS) do cats[#cats + 1] = c end
        f:set("cats", table.concat(cats, ","))
        f:save()
    end
    return uniqSorted(cats)
end

local function setCats(f, cats)
    f:set("cats", table.concat(uniqSorted(cats), ","))
    f:save()
end

local function getWorlds(f, kat)
    return uniqSorted(split(f:get("w_" .. kat, "")))
end

local function setWorlds(f, kat, worlds)
    f:set("w_" .. kat, table.concat(uniqSorted(worlds), ","))
    f:save()
end

-- kategori: huruf besar, spasi jadi _, selain A-Z 0-9 _ dibuang
local function normKat(raw)
    local s = tostring(raw or ""):upper():gsub("%s+", "_")
    s = s:gsub("[^A-Z0-9_]", "")
    return s
end

-- ===== /add =====
local function cmdAdd(arg)
    local world = getCurrentWorldName()
    if not world or world == "" then
        growtopia.notify("masuk world dulu")
        return
    end

    local kat = normKat(arg)
    if kat == "" then
        growtopia.notify("pakai: /add [kategori], contoh /add farm")
        return
    end

    local f = store()
    local cats = getCats(f)
    if not has(cats, kat) then
        cats[#cats + 1] = kat
        setCats(f, cats)
    end

    world = world:upper()
    local worlds = getWorlds(f, kat)
    if has(worlds, world) then
        growtopia.notify(world .. " sudah ada di " .. kat)
        return
    end

    worlds[#worlds + 1] = world
    setWorlds(f, kat, worlds)
    growtopia.notify("ditambah: " .. world .. " ke " .. kat)
end

-- ===== DIALOG /list =====
local function showCats()
    local f = store()
    lastCats = getCats(f)

    local lines = {
        "set_default_color|`o",
        "add_label_with_icon|big|`wDaftar Kategori``|left|18|",
        "add_spacer|small|",
    }
    if #lastCats == 0 then
        lines[#lines + 1] = "add_textbox|`4(belum ada kategori)``|left|"
    end
    for i, k in ipairs(lastCats) do
        lines[#lines + 1] = "add_button|cat_" .. i .. "|" .. k .. "``|noflags|0|0|"
    end
    lines[#lines + 1] = "end_dialog|wl_cats|Tutup||"
    growtopia.sendDialog(table.concat(lines, "\n"))
end

local function showWorlds(kat)
    local f = store()
    lastWorlds = getWorlds(f, kat)

    local lines = {
        "set_default_color|`o",
        "add_label_with_icon|big|`w" .. kat .. "``|left|18|",
        "add_spacer|small|",
    }
    if #lastWorlds == 0 then
        lines[#lines + 1] = "add_textbox|`4(kosong)``|left|"
    end
    for i, w in ipairs(lastWorlds) do
        lines[#lines + 1] = "add_button|wld_" .. i .. "|" .. w .. "``|noflags|0|0|"
    end
    lines[#lines + 1] = "add_spacer|small|"
    lines[#lines + 1] = "add_button|back|`wKembali``|noflags|0|0|"
    lines[#lines + 1] = "end_dialog|wl_worlds|Tutup||"
    growtopia.sendDialog(table.concat(lines, "\n"))
end

-- ===== PENANGANAN PAKET =====
local function onPacket(pkt)
    local cmd, arg = pkt:match("text|(/%S+)%s*([^\r\n]*)")
    if cmd == "/add" then
        cmdAdd(arg)
        return true
    end
    if cmd == "/list" then
        showCats()
        return true
    end

    if pkt:find("dialog_name|wl_cats", 1, true) then
        local btn = pkt:match("buttonClicked|([%w_]+)")
        local i = btn and btn:match("^cat_(%d+)$")
        if i and lastCats[tonumber(i)] then
            showWorlds(lastCats[tonumber(i)])
        end
        return true
    end

    if pkt:find("dialog_name|wl_worlds", 1, true) then
        local btn = pkt:match("buttonClicked|([%w_]+)")
        if btn == "back" then
            showCats()
        else
            local i = btn and btn:match("^wld_(%d+)$")
            if i and lastWorlds[tonumber(i)] then
                growtopia.warpTo(lastWorlds[tonumber(i)])
            end
        end
        return true
    end

    return false
end

local function start() end
local function stop() end

return {
    start = start,
    stop = stop,
    onPacket = onPacket,
    commands = {
        "/add [kategori] - simpan world ini",
        "/list - daftar kategori dan world",
    },
}