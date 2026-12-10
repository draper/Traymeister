-- Stubbed Lua 5.1 test for Traymeister 0.2.2 placement hooks (SetPlacement, SetToggleAngle).
-- Usage: lua5.1 tools/test_traymeister_placement.lua <repo>. Not installed with the addon.
local REPO = arg[1] or "."
local S = dofile(REPO .. "/tools/place_stubs.lua")
S.install()
local ok = S.ok
-- Extra stubs Traymeister reads.
GetMinimapShape = function() return "ROUND" end
GetCursorPosition = function() return 0, 0 end
IsAltKeyDown = function() return false end
IsShiftKeyDown = function() return false end
GameTooltip = S.newObj("GameTooltip", "GameTooltip")
GameTooltip.SetOwner = function() end
GameTooltip.AddLine = function() end
GameTooltip.SetText = function() end
MinimapBackdrop = S.newObj("Frame", "MinimapBackdrop")
hooksecurefunc = function() end
C_AddOns = { GetAddOnMetadata = function() return "0.2.2" end }
GetAddOnMetadata = C_AddOns.GetAddOnMetadata

local chunk = assert(loadfile(REPO .. "/Traymeister/Traymeister.lua"))
chunk("Traymeister", {})
S.fire("ADDON_LOADED", "Traymeister")
local okPEW, err = pcall(S.fire, "PLAYER_ENTERING_WORLD")
ok(okPEW, "loads and builds frames" .. (okPEW and "" or (": " .. tostring(err))))
local BT = TraymeisterAddon
local tray = BT.tray
ok(tray ~= nil and BT.toggle ~= nil, "tray and toggle exist")

-- Default: beside the minimap (Minimap center is right of screen middle, so the tray goes left).
BT.Open()
local p, rel, rp = tray:GetPoint(1)
ok(p == "TOPRIGHT" and rel == Minimap and rp == "TOPLEFT", "default spot beside the minimap")
ok(tray:GetScale() == 1, "default scale 1")

-- Placed from outside
ok(BT.SetPlacement({ point = "TOPRIGHT", relKey = "UIParent", relPoint = "TOPRIGHT", x = -40, y = -500, scale = 0.75 }), "SetPlacement accepts a spec")
BT.Close()
BT.Open()
p, rel, rp = tray:GetPoint(1)
ok(p == "TOPRIGHT" and rel == UIParent and select(4, tray:GetPoint(1)) == -40 and select(5, tray:GetPoint(1)) == -500, "open keeps the outside spot")
ok(tray:GetScale() == 0.75, "outside scale")
ok(not BT.SetPlacement({ point = "CENTER", scale = 5 }), "scale out of range refused")
ok(not BT.SetPlacement("x"), "non-table refused")

-- Toggle angle override
local tg = BT.toggle
BT.SetToggleAngle(90)
local _, _, _, tx, ty = tg:GetPoint(1)
ok(math.abs(tx) < 0.01 and ty > 0, "toggle at 90 degrees sits on top of the ring")
BT.SetToggleAngle(nil)
_, _, _, tx, ty = tg:GetPoint(1)
ok(tx < 0 and ty < 0, "toggle back to the saved 225 degrees")

-- Back to default
BT.SetPlacement(nil)
BT.Close()
BT.Open()
p, rel = tray:GetPoint(1)
ok(rel == Minimap and tray:GetScale() == 1, "SetPlacement(nil) restores the default spot and scale")
ok(BT.GetFrame("tray") == tray and BT.GetFrame("trayToggle") == tg, "GetFrame")
S.finish("traymeister-placement")
