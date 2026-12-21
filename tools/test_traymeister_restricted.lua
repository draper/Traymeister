-- Stubbed Lua 5.1 test for Traymeister 0.2.1: restricted and forbidden frames are never measured.
-- A stub frame whose GetPoint, GetWidth and GetHeight throw "Can't measure restricted regions" stands in for
-- Blizzard's PingPin. No game client. Usage: lua5.1 tools/test_traymeister_restricted.lua <repo> [lua file]
-- (the optional second argument runs the test against another copy of Traymeister.lua).
-- This test is not installed with the addon.

local REPO = arg[1] or "."
local FILE = arg[2] or (REPO .. "/Traymeister/Traymeister.lua")

local passed, failed = 0, 0
local function ok(cond, name)
    if cond then
        passed = passed + 1
        io.write("PASS ", name, "\n")
    else
        failed = failed + 1
        io.write("FAIL ", name, "\n")
    end
end

local calls = {}   -- "FrameName.Method" -> count
local function bump(name, method)
    local k = name .. "." .. method
    calls[k] = (calls[k] or 0) + 1
end

local RESTRICTED = "Action[FrameMeasurement] failed because[Can't measure restricted regions]: attempted from: "

local NOOPS = {
    "SetParent", "SetPoint", "ClearAllPoints", "SetFrameStrata", "SetFrameLevel", "SetAlpha", "SetSize",
    "SetWidth", "SetHeight", "SetScale", "SetAllPoints", "EnableMouse", "SetMovable", "SetClampedToScreen",
    "SetFixedFrameLevel", "SetToplevel", "RegisterForClicks", "RegisterForDrag", "HookScript", "UnregisterEvent",
    "CreateTexture", "CreateFontString", "SetTexture", "SetTexCoord", "SetVertexColor", "SetText", "SetFont",
    "SetFontObject", "SetTextColor", "SetJustifyH", "SetBackdrop", "SetDrawLayer", "SetBlendMode", "Raise",
    "Lower", "GetAlpha", "GetRegions", "GetEffectiveScale", "SetShown", "IsVisible", "IsMouseOver",
    "GetFrameLevelFixed", "IsFrameLevelFixed", "IsFrameStrataFixed", "SetFixedFrameStrata", "GetLeft", "GetRight",
    "GetTop", "GetBottom", "GetRect", "SetPropagateKeyboardInput", "SetHitRectInsets", "SetNormalTexture",
    "SetHighlightTexture", "SetPushedTexture", "GetNormalTexture", "GetHighlightTexture", "GetPushedTexture",
    "SetResizable", "SetMouseClickEnabled", "SetMouseMotionEnabled", "SetIgnoreParentAlpha", "StopMovingOrSizing",
    "SetOwner", "AddLine", "SetUserPlaced", "SetDontSavePosition", "GetTexture", "SetAtlas", "SetRotation",
    "SetSnapToPixelGrid", "SetTexelSnappingBias", "SetMaskTexture", "AddMaskTexture", "SetColorTexture",
    "SetJustifyV", "SetWordWrap", "SetMaxLines", "SetShadowOffset", "SetShadowColor", "SetSpacing", "GetStringWidth",
    "GetStringHeight", "GetText", "SetClipsChildren", "SetID", "GetID", "SetEnabled", "Enable", "Disable",
    "IsEnabled", "SetChecked", "GetChecked", "Click", "LockHighlight", "UnlockHighlight", "SetDisabledTexture",
}

-- opts: type, w, h, forbidden (IsForbidden true), refuses (measuring throws), anchor (frame), click
local function newFrame(name, opts)
    opts = opts or {}
    local label = name or "unnamed"
    local o = { _name = name, _opts = opts, _kids = {}, _shown = true, _events = {} }
    local methods = {}
    function methods.GetName() return name end
    function methods.GetObjectType() return opts.type or "Frame" end
    function methods.IsForbidden()
        bump(label, "IsForbidden")
        return opts.forbidden == true
    end
    function methods.GetNumPoints()
        bump(label, "GetNumPoints")
        return opts.anchor and 1 or 0
    end
    function methods.GetPoint(self, i)
        bump(label, "GetPoint")
        if opts.refuses then
            error(RESTRICTED .. label .. ":GetPoint().", 2)
        end
        if opts.anchor then
            return "TOPLEFT", opts.anchor, "BOTTOMLEFT", 0, 0
        end
        return nil
    end
    function methods.GetWidth()
        bump(label, "GetWidth")
        if opts.refuses then
            error(RESTRICTED .. label .. ":GetWidth().", 2)
        end
        return opts.w or 31
    end
    function methods.GetHeight()
        bump(label, "GetHeight")
        if opts.refuses then
            error(RESTRICTED .. label .. ":GetHeight().", 2)
        end
        return opts.h or 31
    end
    function methods.GetCenter()
        bump(label, "GetCenter")
        if opts.refuses then
            error(RESTRICTED .. label .. ":GetCenter().", 2)
        end
        return 100, 100
    end
    function methods.GetScript(self, what)
        if opts.click and what == "OnClick" then
            return function() end
        end
        return nil
    end
    function methods.SetScript(self, what, fn) self["_script_" .. what] = fn end
    function methods.GetParent() return rawget(o, "_parent") or nil end
    function methods.GetChildren(self) return unpack(self._kids) end
    function methods.GetScale() return 1 end
    function methods.GetFrameLevel() return 5 end
    function methods.GetFrameStrata() return "MEDIUM" end
    function methods.IsShown() return o._shown end
    function methods.Show() o._shown = true end
    function methods.Hide() o._shown = false end
    function methods.RegisterEvent(self, e) o._events[e] = true end
    for k, fn in pairs(methods) do
        o[k] = fn
    end
    for _, m in ipairs(NOOPS) do
        if o[m] == nil then
            o[m] = function() return nil end
        end
    end
    return o
end

local function addChild(parent, f)
    f._parent = parent
    parent._kids[#parent._kids + 1] = f
    return f
end

-- Globals the addon touches at load.
UIParent = newFrame("UIParent")
Minimap = newFrame("Minimap")
MinimapBackdrop = newFrame("MinimapBackdrop")
MinimapCluster = newFrame("MinimapCluster")
local created = {}
function CreateFrame(ftype, name, parent)
    local f = newFrame(name, { type = ftype })
    created[#created + 1] = f
    return f
end
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end }
SlashCmdList = {}
function hooksecurefunc() end
function GetTime() return 0 end
function time() return 1000 end
function IsShiftKeyDown() return false end
function InCombatLockdown() return false end
function GetCursorPosition() return 0, 0 end
GameTooltip = newFrame("GameTooltip")
DEFAULT_CHAT_FRAME = nil
TraymeisterDB = nil

local chunk, err = loadfile(FILE)
assert(chunk, err)
chunk("Traymeister", {})
local BT = _G.TraymeisterAddon
assert(type(BT) == "table" and type(BT.Collect) == "function", "Traymeister did not load")

-- ADDON_LOADED sets up the saved variables.
local ev
for _, f in ipairs(created) do
    if rawget(f, "_events") and f._events.ADDON_LOADED then
        ev = f
    end
end
assert(ev and rawget(ev, "_script_OnEvent"), "event frame missing")
ev._script_OnEvent(ev, "ADDON_LOADED", "Traymeister")
assert(type(TraymeisterDB) == "table", "saved variables were not created")
BT.tray = newFrame("TraymeisterTray")
BT.Layout = function() end

-- Frames under UIParent.
local pingForbidden = addChild(UIParent, newFrame("PingPin", { type = "Frame", forbidden = true, refuses = true, anchor = Minimap }))
local pingOnly = addChild(UIParent, newFrame("PingPinFrame1", { type = "Button", refuses = true, anchor = Minimap, click = true }))
local plate = addChild(UIParent, newFrame("NamePlate1", { type = "Button", refuses = true, anchor = Minimap, click = true }))
local unnamed = addChild(UIParent, newFrame(nil, { type = "Frame", refuses = true, anchor = Minimap }))
local other = addChild(UIParent, newFrame("SomeOtherFrame", { type = "Frame", refuses = true, anchor = Minimap }))
local sneaky = addChild(UIParent, newFrame("SneakyMinimapButton", { type = "Button", refuses = true, anchor = Minimap, click = true }))
local good = addChild(UIParent, newFrame("GoodAddonMinimapButton", { type = "Button", anchor = Minimap, click = true }))
local lib = addChild(Minimap, newFrame("LibDBIcon10_Test", { type = "Button", click = true }))
-- A map note button from another addon (a name ending in Frame and a number) is a pin, never a tray button.
local notePin = addChild(Minimap, newFrame("MapNoteFrame123", { type = "Button", click = true }))
-- A frame under the Minimap that refuses measuring must not stop the others.
local mmChild = addChild(Minimap, newFrame("PingPinOnMinimap", { type = "Frame", refuses = true, forbidden = true }))

local okRun, runErr = pcall(BT.Collect)
ok(okRun, "Collect runs without an error" .. (okRun and "" or (": " .. tostring(runErr))))

local function n(name, method)
    return calls[name .. "." .. method] or 0
end

ok(n("PingPin", "GetPoint") == 0, "forbidden PingPin: GetPoint never called")
ok(n("PingPin", "GetWidth") == 0 and n("PingPin", "GetHeight") == 0, "forbidden PingPin: GetWidth and GetHeight never called")
ok(n("PingPinFrame1", "GetPoint") == 0, "Ping name that is not forbidden: GetPoint never called")
ok(n("PingPinFrame1", "GetWidth") == 0, "Ping name that is not forbidden: GetWidth never called")
ok(n("NamePlate1", "GetPoint") == 0 and n("NamePlate1", "GetWidth") == 0, "nameplate: never measured")
ok(n("unnamed", "GetPoint") == 0 and n("unnamed", "GetNumPoints") == 0, "unnamed frame: never measured")
ok(n("SomeOtherFrame", "GetPoint") == 0, "frame that is not a button and not named like one: GetPoint never called")
ok(n("PingPinOnMinimap", "GetWidth") == 0, "locked child of the Minimap: never measured")
ok(BT.seen.PingPin == nil and BT.seen.PingPinFrame1 == nil and BT.seen.NamePlate1 == nil, "locked frames are not listed as seen")
ok(BT.collected.PingPin == nil and BT.collected.PingPinFrame1 == nil and BT.collected.NamePlate1 == nil, "locked frames are not collected")

-- A frame that looks like a button but throws: asked once inside pcall, then left alone for good.
ok(n("SneakyMinimapButton", "GetPoint") == 1, "button-like frame that refuses is asked once, in pcall")
local before = n("SneakyMinimapButton", "GetPoint")
local okAgain, againErr = pcall(BT.Collect)
ok(okAgain, "a second Collect also runs without an error" .. (okAgain and "" or (": " .. tostring(againErr))))
ok(n("SneakyMinimapButton", "GetPoint") == before, "a frame that refused once is not asked again")
ok(BT.collected.SneakyMinimapButton == nil, "the refusing frame is not collected")

-- Real buttons still work.
ok(BT.seen.GoodAddonMinimapButton ~= nil, "a normal minimap button is still considered")
ok(BT.seen.LibDBIcon10_Test ~= nil, "a LibDBIcon button under the Minimap is still considered")
ok(BT.collected.GoodAddonMinimapButton ~= nil, "a normal minimap button anchored to the Minimap is still collected")
ok(BT.collected.LibDBIcon10_Test ~= nil, "a LibDBIcon button is still collected")

ok(BT.collected.MapNoteFrame123 == nil, "a map note button named like a pin is not collected")

io.write("RESULT passed=", passed, " failed=", failed, "\n")
if failed > 0 then
    os.exit(1)
end
io.write("OK traymeister-restricted\n")
