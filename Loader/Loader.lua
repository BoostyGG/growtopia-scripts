local BASE = "https://raw.githubusercontent.com/BoostyGG/growtopia-scripts/main/Scripts/"
local INDEX_URL = BASE .. "index.txt"

if _G.SCRIPT_HUB then
    _G.SCRIPT_HUB.open = true
    _G.SCRIPT_HUB.refresh()
    return
end

local hub = { active = nil, list = {}, cache = {}, open = true, drawErr = nil }
_G.SCRIPT_HUB = hub

local function prettyName(file)
    local base = file:gsub("%.lua$", "")
    return (base:gsub("_", " "))
end

local function loadIndex()
    local res, err = fetch(INDEX_URL)
    if not res then return nil, err end
    local list = {}
    for line in res:gmatch("[^\r\n]+") do
        line = line:gsub("^%s+", ""):gsub("%s+$", "")
        if line ~= "" and line:sub(1, 1) ~= "#" and line:match("%.lua$") then
            list[#list + 1] = line
        end
    end
    return list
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

function hub.refresh()
    local list, err = loadIndex()
    if list then
        hub.list = list
    else
        growtopia.notify("gagal baca daftar: " .. tostring(err))
    end
end

-- ===== WINDOW IMGUI =====
local function drawWindow()
    if not hub.open then return end

    ImGui.SetNextWindowSize(ImVec2(380, 440), ImGui.Cond.Once)
    ImGui.SetNextWindowPos(ImVec2(40, 80), ImGui.Cond.Once)
    ImGui.Begin("Script Hub")

    -- judul
    ImGui.SetWindowFontScale(1.6)
    ImGui.Text("SCRIPT HUB")
    ImGui.SetWindowFontScale(1.0)
    ImGui.Text("BY KITLY")
    ImGui.Separator()
    ImGui.Spacing()

    -- status
    if hub.active then
        ImGui.Text("Aktif: " .. prettyName(hub.active.file))
    else
        ImGui.Text("Tidak ada script aktif")
    end
    ImGui.Spacing()

    -- daftar fitur, satu tombol per fitur
    local w = ImGui.GetContentRegionAvail().x
    for i, file in ipairs(hub.list) do
        local label = prettyName(file)
        if hub.active and hub.active.file == file then
            label = label .. "  [aktif]"
        end
        if ImGui.Button(label .. "##feat" .. i, ImVec2(w, 36)) then
            hub.activate(file)
        end
    end

    ImGui.Separator()

    if ImGui.Button("Stop script aktif##stop", ImVec2(w, 30)) then
        stopActive()
        growtopia.notify("semua script dihentikan")
    end
    if ImGui.Button("Refresh daftar##ref", ImVec2(w, 30)) then
        hub.refresh()
    end
    if ImGui.Button("Tutup window##close", ImVec2(w, 30)) then
        hub.open = false
    end

    ImGui.End()
end

local function onDrawImGui(delta)
    local ok, err = pcall(drawWindow)
    if not ok and hub.drawErr ~= tostring(err) then
        -- tampilkan error sekali saja, supaya tidak spam tiap frame
        hub.drawErr = tostring(err)
        growtopia.notify("error window hub: " .. hub.drawErr)
    end
end

-- ===== CHAT & TERUSKAN KE FITUR =====
local function onSendPacket(ptype, pkt)
    if type(pkt) ~= "string" then return end

    if pkt:find("text|/menu", 1, true) then
        hub.open = true
        hub.refresh()
        return true
    end

    if pkt:find("text|/stop", 1, true) then
        stopActive()
        growtopia.notify("berhenti")
        return true
    end

    if hub.active and hub.active.mod.onPacket then
        if hub.active.mod.onPacket(pkt) then return true end
    end
end

addHook(onSendPacket, "onsendpacket")
addHook(onDrawImGui, "ondrawimgui")
applyHook()

hub.refresh()