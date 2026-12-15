-- TES MANCING: catat paket dan dialog saat mancing manual (tidak mengirim apa pun)
local count = 0
local MAX = 30

local function say(t)
    if count < MAX then
        count = count + 1
        log("[TES MANCING " .. count .. "] " .. t)
    end
end

local function onRaw(pkt)
    if type(pkt) == "table" then
        say("raw type=" .. tostring(pkt.type) .. " value=" .. tostring(pkt.value)
            .. " px=" .. tostring(pkt.px) .. " py=" .. tostring(pkt.py))
    end
end

local function onVar(var, pkt)
    if var and type(var.v2) == "string" and var.v1 == "OnDialogRequest" then
        local title = var.v2:match("add_label_with_icon|%w+|([^|]*)") or "?"
        say("dialog: " .. title .. " | " .. var.v2:sub(1, 160):gsub("\n", " | "))
    end
end

local function onSend(ptype, pkt)
    if type(pkt) == "string" and (pkt:find("fish", 1, true) or pkt:find("dialog_name", 1, true)) then
        say("kirim: " .. pkt:gsub("\n", " | "):sub(1, 200))
    end
end

addHook(onRaw, "onsendpacketraw")
addHook(onVar, "onvariant")
addHook(onSend, "onsendpacket")
applyHook()
growtopia.notify("tes mancing siap, mancing manual lalu cek konsol")