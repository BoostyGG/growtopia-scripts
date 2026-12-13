-- TES DIALOG UT: baca dialog mesin saja, tidak ambil apa-apa
local done = false

local function onVariant(var, pkt)
    if done then return false end
    if not (var and var.v1 == "OnDialogRequest" and type(var.v2) == "string") then
        return false
    end
    local teks = var.v2
    if not (teks:find("itemsucker_block", 1, true) or teks:find("itemsucker_seed", 1, true)) then
        return false
    end

    done = true
    local dlg = teks:find("itemsucker_block", 1, true) and "itemsucker_block" or "itemsucker_seed"
    local x   = teks:match("embed_data|tilex|(%d+)")
    local y   = teks:match("embed_data|tiley|(%d+)")
    local isi = teks:match("contains (%d+)")
    local idi = teks:match("add_label_with_icon|small|[^|]*|left|(%d+)|")

    log("[TES] " .. teks)   -- teks lengkap ada di console
    growtopia.notify("dialog=" .. dlg .. " x=" .. tostring(x) .. " y=" .. tostring(y))
    growtopia.notify("contains=" .. tostring(isi) .. " idItem=" .. tostring(idi))
    return false
end

addHook(onVariant, "onvariant")
applyHook()
growtopia.notify("tes dialog siap. wrench UT sekali, lalu kirim hasilnya.")