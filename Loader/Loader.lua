local BASE = "https://raw.githubusercontent.com/BoostyGG/growtopia-scripts/main/Scripts/"
local INDEX_URL = BASE .. "index.txt"

if _G.SCRIPT_HUB then
    _G.SCRIPT_HUB.refresh()
    return
end

local HUB_CMDS = {
    "/menu - buka menu script",
    "/stop - hentikan script aktif",
    "/info - daftar semua perintah",
}

local hub = { active = nil, list = {}, always = {}, cache = {}, started = {} }
_G.SCRIPT_HUB = hub

local function prettyName(file)
    local base = file:gsub("%.lua$", "")
    return (base:gsub("_", " "))
end

local function loadIndex()
    local res, err = fetch(INDEX_URL)
    if not res then return nil, nil, err end
    local normal, always = {}, {}
    for line in res:gmatch("[^\r\n]+") do
        line = line:gsub("^%s+", ""):gsub("%s+$", "")
        local isAlways = line:sub(1, 1) == "*"
        if isAlways then line = line:sub(2) end
        if line ~= "" and line:sub(1, 1) ~= "#" and line:match("%.lua$") then
            if isAlways then
                always[#always + 1] = line
            else
                normal[#normal + 1] = line
            end
        end
    end
    return normal, always
end

local function loadModule(file)
    if hub.cache[file] then return hub.cache[file] end

    local res, err = fetch(BASE .. file)
    if not res then return nil, "fetch: " .. tostring(err) end
    local fn, lerr = load(res)
    if not fn then return nil, "load: " .. tostring(lerr) end
    local ok, mod = pcall(fn)
    if not ok then return nil, "jalan: " .. tostring(mod) end
    if type(mod) ~= "table" or type(mod.start) ~= "function" or type(mod.stop) ~= "function" then
        return nil, "fitur harus return { start = ..., stop = ... }"
    end

    hub.cache[file] = mod
    return mod
end

local function stopActive()
    if hub.active then
        local mod = hub.active.mod
        hub.active = nil
        pcall(mod.stop)
    end
end

function hub.activate(file)
    if hub.active and hub.active.file == file then
        growtopia.notify(prettyName(file) .. " sudah aktif")
        return
    end
    stopActive()
    local mod, err = loadModule(file)
    if not mod then
        growtopia.notify("gagal: " .. prettyName(file) .. " (" .. tostring(err) .. ")")
        return
    end
    hub.active = { file = file, mod = mod }
    local ok, e = pcall(mod.start)
    if not ok then
        growtopia.notify("error saat aktif: " .. tostring(e))
        stopActive()
        return
    end
    growtopia.notify("aktif: " .. prettyName(file))
end

function hub.showMenu()
    local lines = {
        "set_default_color|`o",
        "add_label_with_icon|big|`9==== `wScript by KITLY `9====``|left|18|",
        "add_spacer|small|",
    }
    if hub.active then
        lines[#lines + 1] = "add_textbox|`2Aktif: " .. prettyName(hub.active.file) .. "``|left|"
        lines[#lines + 1] = "add_spacer|small|"
    end
    for i, file in ipairs(hub.list) do
        local mark = (hub.active and hub.active.file == file) and "`2[aktif] " or ""
        lines[#lines + 1] = "add_button|btn_" .. i .. "|" .. mark .. prettyName(file) .. "``|noflags|0|0|"
    end
    lines[#lines + 1] = "add_spacer|small|"
    lines[#lines + 1] = "add_button|btn_stopall|`4Stop script aktif``|noflags|0|0|"
    lines[#lines + 1] = "end_dialog|hub_menu|Tutup||"
    growtopia.sendDialog(table.concat(lines, "\n"))
end

function hub.showInfo()
    local lines = {
        "set_default_color|`o",
        "add_label_with_icon|big|`wInfo Perintah``|left|18|",
        "add_spacer|small|",
        "add_textbox|`9== Hub ==``|left|",
    }
    for _, c in ipairs(HUB_CMDS) do
        lines[#lines + 1] = "add_textbox|" .. c .. "|left|"
    end

    local all = {}
    for _, a in ipairs(hub.always) do all[#all + 1] = a.file end
    for _, file in ipairs(hub.list) do all[#all + 1] = file end

    for _, file in ipairs(all) do
        local mod = loadModule(file)
        if mod and mod.commands then
            lines[#lines + 1] = "add_spacer|small|"
            lines[#lines + 1] = "add_textbox|`9== " .. prettyName(file) .. " ==``|left|"
            for _, c in ipairs(mod.commands) do
                lines[#lines + 1] = "add_textbox|" .. c .. "|left|"
            end
        end
    end

    lines[#lines + 1] = "end_dialog|hub_info|Tutup||"
    growtopia.sendDialog(table.concat(lines, "\n"))
end

function hub.refresh()
    local normal, always, err = loadIndex()
    if not normal then
        growtopia.notify("gagal baca daftar: " .. tostring(err))
        hub.showMenu()
        return
    end

    hub.list = normal
    hub.always = {}
    for _, file in ipairs(always) do
        local mod, e = loadModule(file)
        if mod then
            hub.always[#hub.always + 1] = { file = file, mod = mod }
            if not hub.started[file] then
                hub.started[file] = true
                pcall(mod.start)
            end
        else
            growtopia.notify("gagal muat " .. file .. ": " .. tostring(e))
        end
    end

    hub.showMenu()
end

local function onSendPacket(ptype, pkt)
    if type(pkt) ~= "string" then return end

    -- modul selalu aktif dulu, supaya /add dan /list jalan walau fitur lain aktif
    for _, a in ipairs(hub.always) do
        if a.mod.onPacket and a.mod.onPacket(pkt) then return true end
    end

    if pkt:find("dialog_name|hub_menu", 1, true) then
        local btn = pkt:match("buttonClicked|([%w_]+)")
        if btn == "btn_stopall" then
            stopActive()
            growtopia.notify("semua script dihentikan")
        elseif btn and btn:match("^btn_%d+$") then
            local i = tonumber(btn:match("%d+"))
            if hub.list[i] then hub.activate(hub.list[i]) end
        end
        return true
    end

    if pkt:find("text|/menu", 1, true) then hub.refresh(); return true end
    if pkt:find("text|/info", 1, true) then hub.showInfo(); return true end

    if pkt:find("text|/stop", 1, true) then
        stopActive()
        growtopia.notify("berhenti")
        return true
    end

    if hub.active and hub.active.mod.onPacket then
        if hub.active.mod.onPacket(pkt) then return true end
    end
end
local function onVariant(var, pkt)
    for _, a in ipairs(hub.always) do
        if a.mod.onVariant and a.mod.onVariant(var, pkt) then return true end
    end
    if hub.active and hub.active.mod.onVariant then
        if hub.active.mod.onVariant(var, pkt) then return true end
    end
end

addHook(onVariant, "onvariant")
addHook(onSendPacket, "onsendpacket")
applyHook()

hub.refresh()