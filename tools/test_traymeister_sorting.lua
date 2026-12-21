-- Stubbed Lua 5.1 test for Traymeister 0.2.4: tray buttons are ordered A-Z by shown name, ignoring case.
-- Usage: lua5.1 tools/test_traymeister_sorting.lua <repo>. Not installed with the addon.
local REPO = arg[1] or "."
local S = dofile(REPO .. "/tools/place_stubs.lua")
S.install()
local ok = S.ok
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

-- Debug reads GetEffectiveAlpha, which the shared stubs lack: add it to every frame made here.
local makeFrame = CreateFrame
CreateFrame = function(...)
    local f = makeFrame(...)
    f.GetEffectiveAlpha = function() return 1 end
    return f
end
Minimap.GetEffectiveAlpha = function() return 1 end
MinimapBackdrop.GetEffectiveAlpha = function() return 1 end

local chunk = assert(loadfile(REPO .. "/Traymeister/Traymeister.lua"))
chunk("Traymeister", {})
S.fire("ADDON_LOADED", "Traymeister")
local okPEW, err = pcall(S.fire, "PLAYER_ENTERING_WORLD")
ok(okPEW, "loads and builds frames" .. (okPEW and "" or (": " .. tostring(err))))
local BT = TraymeisterAddon

local function list(t)
    return table.concat(t, ",")
end

----------------------------------------------------------------------
-- Labels
----------------------------------------------------------------------
ok(BT.Label("LibDBIcon10_BugSack") == "BugSack", "label drops the LibDBIcon10_ prefix")
ok(BT.Label("QuestmeisterMinimapButton") == "Questmeister", "label drops the MinimapButton suffix")
ok(BT.Label("Foo_Minimap_Button") == "Foo", "label drops a Minimap_Button suffix")
ok(BT.Label("Two_Words_Here") == "Two Words Here", "label turns underscores into spaces")
ok(BT.Label("|cff00ff00Green|rAddon") == "GreenAddon", "label strips colour codes")
ok(BT.Label("|cFFAABBCCLibDBIcon10_Tint|r") == "LibDBIcon10_Tint" or BT.Label("|cFFAABBCCLibDBIcon10_Tint|r") == "Tint",
    "label strips colour codes around a library name")
ok(BT.Label("|cff112233|r") == "|cff112233|r", "a name that is only colour codes falls back to the raw name")
ok(BT.Label("") == "", "an empty name stays empty")
ok(BT.Label(nil) == "", "nil name does not error")

----------------------------------------------------------------------
-- Comparator
----------------------------------------------------------------------
ok(BT.NameLess("atlas", "BugSack"), "atlas sorts before BugSack")
ok(not BT.NameLess("BugSack", "atlas"), "BugSack does not sort before atlas")
ok(not BT.NameLess("atlas", "atlas"), "a name is never less than itself")
ok(BT.NameLess("LibDBIcon10_BugSack", "LibDBIcon10_WeakAuras"), "same prefix, label decides")
ok(BT.NameLess("LibDBIcon10_BugSack", "Atlas_MinimapButton") == false, "prefix is ignored: BugSack after Atlas")
ok(BT.NameLess("Zeta", "alpha") == false and BT.NameLess("alpha", "Zeta"), "case is ignored: alpha before Zeta")

-- Same label ignoring case: the lower-case frame name decides, then the exact name.
ok(BT.NameLess("LibDBIcon10_Dup", "DupMinimapButton") == false and BT.NameLess("DupMinimapButton", "LibDBIcon10_Dup"),
    "same label: lower-case frame name breaks the tie")
ok(BT.NameLess("Dup", "dup") and not BT.NameLess("dup", "Dup"), "names that differ only in case order by exact name")

-- The comparator must be a strict weak order, or table.sort can error on Lua 5.1.
local sample = { "atlas", "BugSack", "questmeister", "WeakAuras", "LibDBIcon10_Alpha", "LibDBIcon10_alpha", "Alpha",
    "alpha", "Beta_MinimapButton", "beta", "|cff00ff00Gamma|r", "Gamma", "Delta Delta", "Delta_Delta", "x", "X" }
local strict = true
for _, a in ipairs(sample) do
    if BT.NameLess(a, a) then strict = false end
    for _, b in ipairs(sample) do
        if a ~= b and BT.NameLess(a, b) == BT.NameLess(b, a) then strict = false end
    end
end
ok(strict, "for any two different names exactly one is less")

----------------------------------------------------------------------
-- Collected buttons: build real minimap buttons and let Traymeister collect them.
----------------------------------------------------------------------
local made = {}
local function button(name)
    local b = CreateFrame("Button", name, Minimap)
    b._w, b._h = 31, 31
    b:SetScript("OnClick", function() end)
    made[#made + 1] = b
    return b
end

local names = { "LibDBIcon10_WeakAuras", "LibDBIcon10_BugSack", "QuestmeisterMinimapButton", "LibDBIcon10_Atlas",
    "ZuluMinimapButton", "LibDBIcon10_deadlybell", "LibDBIcon10_Dup", "DupMinimapButton", "LibDBIcon10_Beta" }
for _, n in ipairs(names) do
    button(n)
end
local okC, errC = pcall(BT.Collect)
ok(okC, "Collect runs" .. (okC and "" or (": " .. tostring(errC))))
local got = 0
for _, n in ipairs(names) do
    if BT.collected[n] then got = got + 1 end
end
ok(got == #names, "all " .. #names .. " test buttons are collected (got " .. got .. ")")

local expected = { "LibDBIcon10_Atlas", "LibDBIcon10_Beta", "LibDBIcon10_BugSack", "LibDBIcon10_deadlybell",
    "DupMinimapButton", "LibDBIcon10_Dup", "QuestmeisterMinimapButton", "LibDBIcon10_WeakAuras", "ZuluMinimapButton" }
local order = BT.SortedNames()
ok(list(order) == list(expected), "tray order is A-Z by label: " .. list(order))

-- Order does not depend on insertion order: rebuild the collected table in reverse and sort again.
local saved = BT.collected
local rev = {}
for i = #names, 1, -1 do rev[names[i]] = saved[names[i]] end
BT.collected = rev
ok(list(BT.SortedNames()) == list(expected), "same order after rebuilding the table in another order")
BT.collected = saved

-- Tray layout: slot positions follow that order (left to right, then down).
BT.Open()
BT.Layout()
local cols = TraymeisterDB.cols
local function slotOf(n)
    local b = BT.collected[n].btn
    local _, _, _, x, y = b:GetPoint(1)
    local s = b:GetScale() or 1
    return x * s, y * s
end
local laid = true
local prevR, prevC = -1, -1
for i, n in ipairs(expected) do
    local x, y = slotOf(n)
    local c = math.floor((x - 8) / 35 + 0.001)
    local r = math.floor((-y - 8) / 35 + 0.001)
    if r ~= math.floor((i - 1) / cols) or c ~= (i - 1) % cols then
        laid = false
        io.write("  slot mismatch for ", n, ": col ", c, " row ", r, "\n")
    end
end
ok(laid, "grid slots follow the A-Z order across " .. cols .. " columns")

-- No manual order or pin: nothing in the saved settings can reorder slots.
ok(TraymeisterDB.order == nil and TraymeisterDB.pinned == nil and TraymeisterDB.pins == nil,
    "there is no saved manual order or pin list")

-- Hidden slots follow the live ones, each group A-Z (hide mode).
TraymeisterDB.hidden["LibDBIcon10_Atlas"] = true
TraymeisterDB.hidden["LibDBIcon10_BugSack"] = true
BT.hideMode = true
BT.Layout()
local liveThenHidden = { "LibDBIcon10_Beta", "LibDBIcon10_deadlybell", "DupMinimapButton", "LibDBIcon10_Dup",
    "QuestmeisterMinimapButton", "LibDBIcon10_WeakAuras", "ZuluMinimapButton", "LibDBIcon10_Atlas", "LibDBIcon10_BugSack" }
local laid2 = true
for i, n in ipairs(liveThenHidden) do
    local x, y = slotOf(n)
    local c = math.floor((x - 8) / 35 + 0.001)
    local r = math.floor((-y - 8) / 35 + 0.001)
    if r ~= math.floor((i - 1) / cols) or c ~= (i - 1) % cols then
        laid2 = false
        io.write("  slot mismatch for ", n, ": col ", c, " row ", r, "\n")
    end
end
ok(laid2, "hide mode: shown slots A-Z first, then hidden slots A-Z")
TraymeisterDB.hidden = {}
BT.hideMode = false
BT.Layout()

----------------------------------------------------------------------
-- Slash list and debug use the same order
----------------------------------------------------------------------
local function chatLine(prefix)
    for i = #S.chat, 1, -1 do
        if string.find(S.chat[i], prefix, 1, true) then return S.chat[i] end
    end
end
S.chat = {}
SlashCmdList["TRAYMEISTER"]("list")
local line = chatLine("collected (")
local pos, listed = 1, true
for _, n in ipairs(expected) do
    local a, b = string.find(line or "", n, pos, true)
    if not a then listed = false break end
    pos = b + 1
end
ok(listed, "/traymeister list prints collected names in tray order")

S.chat = {}
local lines = BT.Debug(true)
local rowPos = {}
for i, l in ipairs(lines) do
    local n = string.match(l, "^(%S+) | ")
    if n then rowPos[n] = i end
end
local dbgOk = true
for i = 2, #expected do
    if not (rowPos[expected[i - 1]] and rowPos[expected[i]] and rowPos[expected[i - 1]] < rowPos[expected[i]]) then
        dbgOk = false
    end
end
ok(dbgOk, "/traymeister debug rows follow the tray order")
local slotNum = {}
for _, l in ipairs(lines) do
    local n, sl = string.match(l, "^(%S+) | .- | slot (%d+) | ")
    if n then slotNum[n] = tonumber(sl) end
end
local slotsOk = true
for i, n in ipairs(expected) do
    if slotNum[n] ~= i then slotsOk = false io.write("  debug slot ", n, " = ", tostring(slotNum[n]), "\n") end
end
ok(slotsOk, "debug slot numbers match tray positions 1 to " .. #expected)

-- Skipped buttons are listed A-Z by label too, with their reasons attached.
BT.skipped["LibDBIcon10_Zed"] = "skipped by you"
BT.skipped["LibDBIcon10_alpha2"] = "skipped by you"
BT.skipped["BetaFrame"] = "not a button"
S.chat = {}
SlashCmdList["TRAYMEISTER"]("list")
local left = chatLine("left on the ring")
local pa, pb, pc = string.find(left or "", "LibDBIcon10_alpha2", 1, true), string.find(left or "", "BetaFrame", 1, true),
    string.find(left or "", "LibDBIcon10_Zed", 1, true)
ok(pa and pb and pc and pa < pb and pb < pc, "left-on-ring names are A-Z by label")
ok(string.find(left or "", "LibDBIcon10_Zed (skipped by you)", 1, true) ~= nil, "each left-out name keeps its reason")

S.finish("traymeister-sorting")

