-- Traymeister 0.2.1
-- Gathers addon minimap buttons (LibDBIcon and other named addon Buttons) into one
-- compact tray. One small button on the minimap edge opens and closes the tray.
-- C_Timer only (no per-frame scripts). Never opens the world map. No text at the top of the screen.
local ADDON = "Traymeister"
local VERSION = "0.2.5"

local BT = { collected = {}, order = {}, skipped = {}, seen = {}, internal = false, locked = {} }
_G.TraymeisterAddon = BT

local DEFAULTS = {
    enabled = true,
    angle = 225,      -- degrees around the minimap ring
    cols = 5,
    exclude = {},     -- name -> "default" | "user": buttons that stay on the ring
    hidden = {},      -- name -> true: collected, but left out of the everyday grid
    seed = 0,
}
local SEED_VERSION = 1

-- Blizzard minimap pieces (exact names). Never collected.
local BLIZZARD = {
    "MinimapCluster", "Minimap", "MinimapBackdrop", "MinimapBorder", "MinimapBorderTop",
    "MinimapZoomIn", "MinimapZoomOut", "MinimapZoneTextButton", "MinimapZoneText",
    "MinimapToggleButton", "MinimapNorthTag", "MinimapCompassTexture", "MinimapPing",
    "MiniMapTracking", "MiniMapTrackingButton", "MiniMapTrackingFrame", "MiniMapTrackingIcon",
    "MiniMapMailFrame", "MiniMapMailIcon", "MiniMapMailBorder",
    "MiniMapBattlefieldFrame", "MiniMapBattlefieldIcon", "MiniMapBattlefieldBorder",
    "MiniMapLFGFrame", "MiniMapLFGFrameBorder", "MiniMapLFGFrameIcon",
    "MiniMapWorldMapButton", "MiniMapVoiceChatFrame", "MiniMapRecordingButton",
    "MiniMapInstanceDifficulty", "MiniMapChallengeMode", "MiniMapMailIconTexture",
    "GameTimeFrame", "GameTimeCalendarInvitesTexture", "TimeManagerClockButton",
    "TimeManagerClockTicker", "TimeManagerFrame",
    "QueueStatusButton", "QueueStatusMinimapButton", "QueueStatusFrame",
    "GarrisonLandingPageMinimapButton", "ExpansionLandingPageMinimapButton",
    "AddonCompartmentFrame", "HybridMinimap", "MinimapPOIFrame",
    "MiniMapTrackingButtonBorder", "MinimapCompassFrame", "MinimapZoneTextFrame",
    "LFGMinimapFrame", "LFDMinimapButton", "BattlefieldMinimap",
}

-- Name patterns that mark map pins, nav dots and other non-buttons. Case-sensitive.
local PIN_PATTERNS = {
    "Pin$", "Pin[%u%d_]", "^Pin", "_Pin",
    "^%a+Frame%d+$", "^HereBeDragons", "^HBD", "^HBDPins",
    "^QuestmeisterMinimapRoute", "^QuestmeisterNav", "^QuestmeisterPop", "^QuestmeisterDot",
    "^Traymeister", "^ButtonTray",
}
local QM_BUTTON = "QuestmeisterMinimapButton"

-- Tray measurements, 1x UI units (the approved grid pane, Neon frame).
local SLOT, GAP, PAD, FOOT, MAXCOLS = 31, 4, 8, 22, 10
local CELL = SLOT + GAP
local DIM = 0.42                         -- hidden slots in hide mode
local RING_OUT, SIDE_GAP, RIM_OUT = 6, 10, 5
local MEDIA = "Interface\\AddOns\\Traymeister\\media\\"
local FONT_NARROW = "Fonts\\ARIALN.TTF"
local CREAM = { 0.949, 0.929, 0.886 }    -- #F2EDE2
local HINT = { 0.553, 0.588, 0.631 }     -- #8D96A1
local STEEL = { 0.55, 0.60, 0.66 }
local ACCENT = { 0.529, 0.800, 1.0 }     -- #87CCFF
local DOT = "\194\183"

-- 9-slice art at 2x: texture size, reference size, slice sizes and outset in 1x units.
-- These numbers match SLICES in tools/traymeister_media.py.
local SLICES = {
    fill = { file = "fill", texW = 128, texH = 256, refW = 60, refH = 80, l = 9, r = 9, t = 9, b = 31, out = 0, center = true },
    rim = { file = "neon-rim", texW = 128, texH = 128, refW = 50, refH = 50, l = 16, r = 16, t = 16, b = 16, out = 5 },
    glow = { file = "neon-glow", texW = 256, texH = 256, refW = 80, refH = 80, l = 32, r = 32, t = 32, b = 32, out = 24 },
}

local function say(msg)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cff4dd9e6Traymeister:|r " .. tostring(msg))
    end
end

local function lower(s)
    return string.lower(tostring(s or ""))
end

-- Name shown for a button: the frame name without library prefixes and minimap-button suffixes, with any
-- colour codes removed. Slots are ordered A-Z by this label, ignoring case.
local function niceName(name)
    name = tostring(name or "")
    local n = string.gsub(name, "|c%x%x%x%x%x%x%x%x", "")
    n = string.gsub(n, "|r", "")
    n = string.gsub(n, "^LibDBIcon10_", "")
    n = string.gsub(n, "_?Mini[Mm]ap_?[Bb]utton$", "")
    n = string.gsub(n, "_", " ")
    n = string.gsub(n, "^%s+", "")
    n = string.gsub(n, "%s+$", "")
    if n == "" then
        n = name
    end
    return n
end

-- Strict A-Z order on the label, ignoring case. Ties fall back to the lower-case frame name, then to the
-- exact frame name, so the order never depends on table iteration order.
local function nameLess(a, b)
    local la, lb = lower(niceName(a)), lower(niceName(b))
    if la ~= lb then
        return la < lb
    end
    local ra, rb = lower(a), lower(b)
    if ra ~= rb then
        return ra < rb
    end
    return tostring(a) < tostring(b)
end

local function sortNames(names)
    table.sort(names, nameLess)
    return names
end

local db

local function copyValue(v)
    if type(v) ~= "table" then
        return v
    end
    local out = {}
    for k, x in pairs(v) do
        out[k] = copyValue(x)
    end
    return out
end

local function initDB()
    if type(TraymeisterDB) ~= "table" then
        TraymeisterDB = {}
        -- first load: carry over settings from the earlier name, if its saved variables are present
        local old = rawget(_G, "ButtonTrayDB")
        if type(old) == "table" then
            for k, v in pairs(old) do
                TraymeisterDB[k] = copyValue(v)
            end
        end
    end
    db = TraymeisterDB
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then
            if type(v) == "table" then
                db[k] = {}
            else
                db[k] = v
            end
        end
    end
    if type(db.exclude) ~= "table" then
        db.exclude = {}
    end
    if type(db.hidden) ~= "table" then
        db.hidden = {}
    end
    if (db.seed or 0) < SEED_VERSION then
        for _, n in ipairs(BLIZZARD) do
            if db.exclude[n] == nil then
                db.exclude[n] = "default"
            end
        end
        db.seed = SEED_VERSION
    end
    db.cols = math.max(2, math.min(MAXCOLS, math.floor(tonumber(db.cols) or 5)))
end

----------------------------------------------------------------------
-- Candidate test
----------------------------------------------------------------------
local function pinName(name)
    for _, p in ipairs(PIN_PATTERNS) do
        if string.match(name, p) then
            return true
        end
    end
    if string.match(name, "^Questmeister") and name ~= QM_BUTTON then
        return true
    end
    return false
end

-- 0.2.1: Blizzard locks some frames (ping pins, nameplates). Measuring one (GetPoint, GetWidth,
-- GetCenter) throws "Can't measure restricted regions", and the error reaches the error handler even
-- though the frame was never ours. Never measure a frame before it passes these checks.
local LOCKED_NAMES = { "^Ping", "^NamePlate" }
local locked = setmetatable({}, { __mode = "k" })   -- frames that refused a measurement once

local function lockedName(name)
    for _, p in ipairs(LOCKED_NAMES) do
        if string.match(name, p) then
            return true
        end
    end
    return false
end

-- True when obj is a real frame that is safe to ask about: not forbidden, never refused a measurement.
local function touchable(obj)
    if type(obj) ~= "table" or type(obj.GetObjectType) ~= "function" or locked[obj] then
        return false
    end
    if type(obj.IsForbidden) == "function" then
        local ok, forbidden = pcall(obj.IsForbidden, obj)
        if not ok or forbidden then
            return false
        end
    end
    return true
end

-- Width and height of a frame Traymeister did not create; nil when it refuses.
local function safeSize(obj)
    local ok, w, h = pcall(function()
        return obj:GetWidth(), obj:GetHeight()
    end)
    if not ok then
        locked[obj] = true
        return nil
    end
    return w, h
end

local function isLibName(name)
    return string.match(name, "^LibDBIcon10_") ~= nil
end

-- The user's own hide setting for a LibDBIcon button (its saved minimap table says hide = true).
local function hiddenBySetting(btn)
    local d = rawget(btn, "db")
    if d == nil then
        local ok, v = pcall(function() return btn.db end)
        d = ok and v or nil
    end
    return type(d) == "table" and d.hide == true
end

-- Looks like an addon minimap button by name: ...MinimapButton, ...MiniMapButton, ...Minimap...Button
local function minimapButtonName(name)
    local l = lower(name)
    if string.match(name, "^Mini[Mm]ap") then
        return false
    end
    return string.match(l, "minimap") ~= nil and string.match(l, "button") ~= nil
end

-- Returns true, or false plus the reason it was left alone.
local function isCandidate(obj, name, mode)
    if obj == BT.toggle or obj == BT.tray then
        return false, "own frame"
    end
    if db.exclude[name] then
        return false, (db.exclude[name] == "user") and "skipped by you" or "Blizzard frame"
    end
    local okType, otype = pcall(obj.GetObjectType, obj)
    if not okType or otype ~= "Button" then
        return false, "not a Button"
    end
    if pinName(name) then
        return false, "map pin or nav dot"
    end
    if isLibName(name) then
        return true
    end
    if mode == "cluster" and string.match(name, "^Mini[Mm]ap") then
        return false, "Blizzard-style name"
    end
    if mode == "anchored" and not minimapButtonName(name) then
        return false, "not named like a minimap button"
    end
    local w, h = safeSize(obj)
    if not w or not h or w < 14 or h < 14 or w > 64 or h > 64 then
        return false, "wrong size"
    end
    local okS, click = pcall(obj.GetScript, obj, "OnClick")
    local okU, up = pcall(obj.GetScript, obj, "OnMouseUp")
    local okD, down = pcall(obj.GetScript, obj, "OnMouseDown")
    if not ((okS and click) or (okU and up) or (okD and down)) then
        return false, "no click handler"
    end
    return true
end

----------------------------------------------------------------------
-- Adopt and release
----------------------------------------------------------------------
-- A pristine Button gives the stock methods, whatever an addon did to its own copy.
local REF
local function realMethod(_, method)
    if not REF then
        REF = CreateFrame("Button", nil, UIParent)
        REF:Hide()
    end
    return REF[method]
end

local function noop() end

local function strataIsFixed(btn)
    if not (btn and type(btn.IsFrameStrataFixed) == "function") then
        return false
    end
    local ok, v = pcall(btn.IsFrameStrataFixed, btn)
    return ok and v and true or false
end

local function levelIsFixed(btn)
    if not (btn and type(btn.IsFrameLevelFixed) == "function") then
        return false
    end
    local ok, v = pcall(btn.IsFrameLevelFixed, btn)
    return ok and v and true or false
end

local function clearFixed(btn)
    if type(btn.SetFixedFrameStrata) == "function" then
        pcall(btn.SetFixedFrameStrata, btn, false)
    end
    if type(btn.SetFixedFrameLevel) == "function" then
        pcall(btn.SetFixedFrameLevel, btn, false)
    end
end

local function lockFixed(btn)
    if type(btn.SetFixedFrameStrata) == "function" then
        pcall(btn.SetFixedFrameStrata, btn, true)
    end
    if type(btn.SetFixedFrameLevel) == "function" then
        pcall(btn.SetFixedFrameLevel, btn, true)
    end
end

-- Keep a collected button at the tray's strata, a few levels above the tray itself.
-- Temporarily clear the fixed flags, apply the layer, then lock them again.
local function applyTrayLayer(rec)
    if not (rec and rec.layerOn and rec.btn and BT.tray) then
        return
    end
    rec.layerBusy = true
    clearFixed(rec.btn)
    rec.btn:SetFrameStrata(BT.tray:GetFrameStrata())
    rec.btn:SetFrameLevel(BT.tray:GetFrameLevel() + 4)
    lockFixed(rec.btn)
    rec.layerBusy = false
end

-- hooksecurefunc plus a busy flag so a later library call cannot stick.
-- The lock flag is cleared on release so the original strata and level can return.
local layerWatch = {}

local function ensureLayerWatch(rec)
    local btn = rec.btn
    local name = rec.name
    if layerWatch[btn] then
        return
    end
    layerWatch[btn] = true
    hooksecurefunc(btn, "SetFrameStrata", function(self)
        local cur = BT.collected[name]
        if not cur or cur.btn ~= self or not cur.layerOn or cur.layerBusy then
            return
        end
        local want = BT.tray and BT.tray:GetFrameStrata() or "DIALOG"
        if self:GetFrameStrata() ~= want then
            applyTrayLayer(cur)
        end
    end)
    hooksecurefunc(btn, "SetFrameLevel", function(self)
        local cur = BT.collected[name]
        if not cur or cur.btn ~= self or not cur.layerOn or cur.layerBusy then
            return
        end
        local want = BT.tray and (BT.tray:GetFrameLevel() + 4) or 5
        if self:GetFrameLevel() ~= want then
            applyTrayLayer(cur)
        end
    end)
    btn:HookScript("OnShow", function(self)
        local cur = BT.collected[name]
        if not (cur and cur.btn == self and cur.layerOn) then
            return
        end
        applyTrayLayer(cur)
        if cur.parked and not BT.internal then
            if not cur.lib then
                cur.addonShown = true
            end
            if not BT.hideMode then
                cur.realHide(self)
            end
        end
    end)
    btn:HookScript("OnEnter", function(self)
        BT.SlotEnter(self, name)
    end)
    btn:HookScript("OnLeave", function(self)
        BT.SlotLeave(self, name)
    end)
end

local function adopt(btn, name)
    if BT.collected[name] and BT.collected[name].btn == btn then
        return
    end
    if not touchable(btn) then
        error("locked frame")
    end
    local rec = { btn = btn, name = name, points = {} }
    rec.parent = btn:GetParent()
    local okN, nPoints = pcall(btn.GetNumPoints, btn)
    if not okN then
        locked[btn] = true
        error("locked frame")
    end
    for i = 1, nPoints do
        local ok, point, rel, relPoint, x, y = pcall(btn.GetPoint, btn, i)
        if not ok then
            locked[btn] = true
            error("locked frame")
        end
        rec.points[i] = { point, rel, relPoint, x, y }
    end
    rec.scale = btn:GetScale()
    rec.level = btn:GetFrameLevel()
    rec.strata = btn:GetFrameStrata()
    rec.ownSetPoint = rawget(btn, "SetPoint")
    rec.ownClear = rawget(btn, "ClearAllPoints")
    rec.ownSetParent = rawget(btn, "SetParent")
    rec.realSetPoint = realMethod(btn, "SetPoint")
    rec.realClear = realMethod(btn, "ClearAllPoints")
    rec.realSetParent = realMethod(btn, "SetParent")
    rec.lib = isLibName(name)
    rec.alpha = btn:GetAlpha()
    rec.ownSetAlpha = rawget(btn, "SetAlpha")
    rec.ownHide = rawget(btn, "Hide")
    rec.realSetAlpha = realMethod(btn, "SetAlpha")
    rec.realHide = realMethod(btn, "Hide")
    rec.dragStart = btn:GetScript("OnDragStart")
    rec.dragStop = btn:GetScript("OnDragStop")

    -- The addon can no longer move it back: its own calls are dropped while it is in the tray.
    btn.SetPoint = function(self, ...)
        if BT.internal then
            return rec.realSetPoint(self, ...)
        end
    end
    btn.ClearAllPoints = function(self, ...)
        if BT.internal then
            return rec.realClear(self, ...)
        end
    end
    btn.SetParent = function(self, ...)
        if BT.internal then
            return rec.realSetParent(self, ...)
        end
    end
    -- Fading and hiding: while in the tray a button stays opaque. Its addon's own hide setting still wins.
    btn.SetAlpha = function(self, a)
        if BT.internal then
            return rec.realSetAlpha(self, a)
        end
        rec.realSetAlpha(self, rec.wantAlpha or 1)
    end
    btn.Hide = function(self, ...)
        if rec.parked and not BT.internal and not rec.lib then
            rec.addonShown = false
        end
        if BT.internal or not rec.lib or hiddenBySetting(self) then
            return rec.realHide(self, ...)
        end
    end
    -- LibDBIcon mouse-over fade: stop the animation and take over its Play call.
    local fo = rawget(btn, "fadeOut")
    if fo == nil then
        local okF, v = pcall(function() return btn.fadeOut end)
        fo = okF and v or nil
    end
    if type(fo) == "table" and type(fo.Play) == "function" then
        rec.fade = fo
        rec.fadeOwnPlay = rawget(fo, "Play")
        pcall(fo.Stop, fo)
        fo.Play = noop
    end
    -- No dragging around the ring while it lives in the tray.
    if rec.dragStart then
        btn:SetScript("OnDragStart", noop)
    end
    if rec.dragStop then
        btn:SetScript("OnDragStop", noop)
    end
    -- Tray clicks: Alt-click hides, right-click opens the tray menu, a dimmed slot restores.
    -- Every other click goes to the addon's own handlers untouched.
    rec.ownClick = btn:GetScript("OnClick")
    rec.ownUp = btn:GetScript("OnMouseUp")
    rec.ownDown = btn:GetScript("OnMouseDown")
    btn:SetScript("OnMouseDown", function(self, button, ...)
        BT.HideMenu()
        if BT.ClickAction(rec, button) then
            return
        end
        if rec.ownDown then
            return rec.ownDown(self, button, ...)
        end
    end)
    btn:SetScript("OnMouseUp", function(self, button, ...)
        local act = BT.ClickAction(rec, button)
        if act then
            rec.swallow = true
            C_Timer.After(0, function()
                rec.swallow = false
            end)
            if self:IsMouseOver() then
                BT.SlotAction(rec, act)
            end
            return
        end
        if rec.ownUp then
            return rec.ownUp(self, button, ...)
        end
    end)
    if rec.ownClick then
        btn:SetScript("OnClick", function(self, button, ...)
            if rec.swallow then
                rec.swallow = false
                return
            end
            if BT.ClickAction(rec, button) then
                return
            end
            return rec.ownClick(self, button, ...)
        end)
    end

    BT.collected[name] = rec
    rec.fixedStrata = strataIsFixed(btn)
    rec.fixedLevel = levelIsFixed(btn)
    rec.layerOn = true
    ensureLayerWatch(rec)
    clearFixed(btn)
    BT.internal = true
    rec.realSetParent(btn, BT.tray)
    BT.internal = false
    applyTrayLayer(rec)
    local w, h = btn:GetWidth() or 31, btn:GetHeight() or 31
    local big = math.max(w, h)
    rec.fit = (big > 40) and (34 / big) or nil
    BT.skipped[name] = nil
    BT.Reassert(rec)
end

local function release(name)
    local rec = BT.collected[name]
    if not rec then
        return
    end
    local btn = rec.btn
    rec.layerOn = false
    local wasParked = rec.parked
    rec.parked = false
    rec.wantAlpha = 1
    if BT.HideSlotRing then
        BT.HideSlotRing()
    end
    btn:SetScript("OnMouseDown", rec.ownDown)
    btn:SetScript("OnMouseUp", rec.ownUp)
    if rec.ownClick then
        btn:SetScript("OnClick", rec.ownClick)
    end
    btn.SetPoint = rec.ownSetPoint
    btn.ClearAllPoints = rec.ownClear
    btn.SetParent = rec.ownSetParent
    btn.SetAlpha = rec.ownSetAlpha
    btn.Hide = rec.ownHide
    if rec.fade then
        rec.fade.Play = rec.fadeOwnPlay
    end
    if rec.dragStart then
        btn:SetScript("OnDragStart", rec.dragStart)
    end
    if rec.dragStop then
        btn:SetScript("OnDragStop", rec.dragStop)
    end
    BT.internal = true
    rec.realSetParent(btn, rec.parent)
    rec.realClear(btn)
    for _, p in ipairs(rec.points) do
        pcall(rec.realSetPoint, btn, p[1], p[2], p[3], p[4], p[5])
    end
    BT.internal = false
    btn:SetScale(rec.scale or 1)
    rec.realSetAlpha(btn, rec.alpha or 1)
    clearFixed(btn)
    btn:SetFrameStrata(rec.strata or "MEDIUM")
    btn:SetFrameLevel(rec.level or 8)
    if type(btn.SetFixedFrameStrata) == "function" then
        pcall(btn.SetFixedFrameStrata, btn, rec.fixedStrata and true or false)
    end
    if type(btn.SetFixedFrameLevel) == "function" then
        pcall(btn.SetFixedFrameLevel, btn, rec.fixedLevel and true or false)
    end
    BT.collected[name] = nil
    if wasParked and ((rec.lib and not hiddenBySetting(btn)) or (not rec.lib and rec.addonShown)) then
        btn:Show()
    end
end

----------------------------------------------------------------------
-- Layout
----------------------------------------------------------------------
local function sortedNames()
    local names = {}
    for n in pairs(BT.collected) do
        names[#names + 1] = n
    end
    return sortNames(names)
end

BT.SortedNames = sortedNames
BT.NameLess = nameLess
BT.Label = niceName

-- Hidden from tray ("parked"): still collected and off the ring, but out of the everyday grid.
local function setParked(rec, on)
    on = on and true or false
    if on and not rec.parked then
        rec.addonShown = rec.btn:IsShown()
    end
    if not on and rec.parked then
        rec.parked = false
        if not rec.lib and rec.addonShown and not rec.btn:IsShown() then
            BT.internal = true
            rec.btn:Show()
            BT.internal = false
        end
    end
    rec.parked = on
end

local function addonWantsShown(rec)
    if rec.lib then
        return not hiddenBySetting(rec.btn)
    end
    return rec.addonShown and true or false
end

-- Opaque and shown, unless the button's addon setting hides it. Non-LibDBIcon buttons are never
-- forced to show, because their own settings (often named minimapButton or hide) may keep them off.
-- Hidden slots are kept hidden, or dimmed to 42% while hide mode is on.
function BT.Reassert(rec)
    local btn = rec.btn
    rec.wantAlpha = (rec.parked and BT.hideMode) and DIM or 1
    rec.realSetAlpha(btn, rec.wantAlpha)
    -- sit above the tray panel even when the addon fixed its own strata or level
    applyTrayLayer(rec)
    if rec.fade then
        pcall(rec.fade.Stop, rec.fade)
    end
    if rec.parked then
        local want = BT.hideMode and addonWantsShown(rec)
        BT.internal = true
        if want and not btn:IsShown() then
            btn:Show()
        elseif not want and btn:IsShown() then
            rec.realHide(btn)
        end
        BT.internal = false
        return
    end
    if rec.lib and not hiddenBySetting(btn) and not btn:IsShown() then
        btn:Show()
    end
end

function BT.ReassertAll()
    for _, rec in pairs(BT.collected) do
        BT.Reassert(rec)
    end
end

-- Grid: live slots A-Z by label (ignoring case), then (in hide mode) the hidden ones. Slots keep their native 31 px size.
function BT.Layout()
    local tray = BT.tray
    if not tray then
        return
    end
    local cols = db.cols
    local live, parked = {}, {}
    local hiddenCount = 0
    for _, n in ipairs(sortedNames()) do
        local rec = BT.collected[n]
        setParked(rec, db.hidden[n])
        BT.Reassert(rec)
        if rec.parked then
            hiddenCount = hiddenCount + 1
            if BT.hideMode and rec.btn:IsShown() then
                parked[#parked + 1] = rec
            end
        elseif rec.btn:IsShown() then
            live[#live + 1] = rec
        end
    end
    local all = {}
    for _, rec in ipairs(live) do
        all[#all + 1] = rec
    end
    for _, rec in ipairs(parked) do
        all[#all + 1] = rec
    end
    local count = #all
    local usedCols = (count == 0) and 3 or math.max(1, math.min(cols, count))
    local rows = math.max(1, math.ceil(count / cols))
    local gridH = rows * SLOT + (rows - 1) * GAP
    tray:SetSize(2 * PAD + usedCols * SLOT + (usedCols - 1) * GAP, PAD + gridH + PAD + FOOT)
    tray.empty:ClearAllPoints()
    tray.empty:SetPoint("CENTER", tray, "TOP", 0, -(PAD + gridH / 2))
    tray.empty:SetShown(count == 0)
    for i, rec in ipairs(all) do
        local c = (i - 1) % cols
        local r = math.floor((i - 1) / cols)
        local x = PAD + c * CELL + SLOT / 2
        local y = -(PAD + r * CELL + SLOT / 2)
        local s = rec.fit or rec.scale or 1
        rec.btn:SetScale(s)
        BT.internal = true
        rec.realClear(rec.btn)
        rec.realSetPoint(rec.btn, "CENTER", tray, "TOPLEFT", x / s, y / s)
        BT.internal = false
    end
    BT.UpdateDashes(parked)
    BT.UpdateFooter(#live, hiddenCount)
end

-- 10 px from the minimap's outer ring, top-aligned with it, on the side away from the screen edge.
function BT.PlaceTray()
    local tray, mm = BT.tray, Minimap
    if not (tray and mm) then
        return
    end
    -- 0.2.2: a layout addon placed the tray; keep its spot.
    if BT.ext and BT.ApplyPlacement() then
        return
    end
    local cx = mm:GetCenter()
    local ms = mm:GetEffectiveScale() or 1
    local us = UIParent:GetEffectiveScale() or 1
    local screenW = (UIParent:GetWidth() or 0) * us
    local off = RING_OUT + SIDE_GAP + RIM_OUT
    tray:ClearAllPoints()
    if cx and cx * ms > screenW / 2 then
        BT.side = "left"
        tray:SetPoint("TOPRIGHT", mm, "TOPLEFT", -off, 0)
    else
        BT.side = "right"
        tray:SetPoint("TOPLEFT", mm, "TOPRIGHT", off, 0)
    end
end

----------------------------------------------------------------------
-- 0.2.2: placement from a layout addon. With no spec set,
-- nothing here runs and the tray sits beside the minimap as before.
----------------------------------------------------------------------
local STRATA_OK = { BACKGROUND = true, LOW = true, MEDIUM = true, HIGH = true, DIALOG = true,
    FULLSCREEN = true, FULLSCREEN_DIALOG = true, TOOLTIP = true }

local function relFrame(key)
    if key == nil or key == "UIParent" then
        return UIParent
    end
    if key == "Minimap" or key == "MinimapCluster" then
        return rawget(_G, key)
    end
    if key == "trayToggle" then
        return BT.toggle
    end
    local qm = rawget(_G, "Questmeister")
    if type(qm) == "table" and type(qm.Place) == "table" and qm.Place.Get then
        return qm.Place.Get(key)
    end
    return nil
end

-- Returns true when the spec placed the tray.
function BT.ApplyPlacement()
    local tray, spec = BT.tray, BT.ext
    if not (tray and spec) then
        return false
    end
    if spec.scale then
        tray:SetScale(spec.scale)
    end
    if spec.strata and STRATA_OK[spec.strata] then
        tray:SetFrameStrata(spec.strata)
    end
    if not spec.point then
        return false
    end
    local rel = relFrame(spec.relKey)
    if not rel then
        return false
    end
    tray:ClearAllPoints()
    tray:SetPoint(spec.point, rel, spec.relPoint or spec.point, tonumber(spec.x) or 0, tonumber(spec.y) or 0)
    return true
end

-- spec = { point, relKey, relPoint, x, y, scale, strata } or nil to go back to the default spot.
function BT.SetPlacement(spec)
    if spec ~= nil and type(spec) ~= "table" then
        return false
    end
    if spec and spec.scale and (type(spec.scale) ~= "number" or spec.scale < 0.4 or spec.scale > 2) then
        return false
    end
    BT.ext = spec
    if BT.tray then
        if not spec then
            BT.tray:SetScale(1)
            BT.tray:SetFrameStrata("DIALOG")
        end
        BT.PlaceTray()
    end
    return true
end

-- Angle in degrees for the minimap toggle, or nil for the saved angle. Not written to saved variables.
function BT.SetToggleAngle(deg)
    if deg ~= nil and type(deg) ~= "number" then
        return false
    end
    BT.toggleAngle = deg and (deg % 360) or nil
    if BT.UpdateTogglePosition then
        BT.UpdateTogglePosition()
    end
    return true
end

function BT.GetFrame(key)
    if key == "tray" then
        return BT.tray
    elseif key == "trayToggle" then
        return BT.toggle
    end
    return nil
end

function BT.Open()
    if not BT.tray then
        return
    end
    BT.HideMenu()
    BT.PlaceTray()
    BT.Layout()
    BT.tray:Show()
end

function BT.Close()
    if BT.tray then
        BT.tray:Hide()
    end
end

function BT.Toggle()
    if BT.tray and BT.tray:IsShown() then
        BT.Close()
    else
        BT.Open()
    end
end

----------------------------------------------------------------------
-- Slot clicks, hover and the slot menu
----------------------------------------------------------------------
function BT.ClickAction(rec, button)
    if not (rec and rec.layerOn) then
        return nil
    end
    if button == "RightButton" then
        return "menu"
    end
    if button == "LeftButton" then
        if rec.parked then
            return "restore"
        end
        if IsAltKeyDown() then
            return "hide"
        end
    end
    return nil
end

function BT.SetHidden(name, on)
    db.hidden[name] = on and true or nil
    BT.HideSlotRing()
    if GameTooltip then
        GameTooltip:Hide()
    end
    BT.Layout()
end

function BT.KeepOnMinimap(name)
    db.hidden[name] = nil
    db.exclude[name] = "user"
    release(name)
    BT.skipped[name] = "skipped by you"
    BT.Layout()
end

function BT.SlotAction(rec, act)
    if act == "hide" then
        BT.SetHidden(rec.name, true)
    elseif act == "restore" then
        BT.SetHidden(rec.name, false)
    elseif act == "menu" then
        BT.ShowMenu(rec)
    end
end

function BT.ShowSlotRing(btn)
    local ring = BT.slotRing
    if not ring then
        return
    end
    ring:ClearAllPoints()
    ring:SetPoint("CENTER", btn, "CENTER", 0, 0)
    ring:Show()
end

function BT.HideSlotRing()
    if BT.slotRing then
        BT.slotRing:Hide()
    end
end

function BT.SlotEnter(btn, name)
    local rec = BT.collected[name]
    if not (rec and rec.btn == btn and rec.layerOn and BT.tray and BT.tray:IsShown()) then
        return
    end
    BT.ShowSlotRing(btn)
    local tip = GameTooltip
    if not tip then
        return
    end
    local owned = tip:IsShown() and tip:GetOwner() == btn
    if not owned then
        tip:SetOwner(btn, BT.side == "right" and "ANCHOR_RIGHT" or "ANCHOR_LEFT")
        tip:AddLine(niceName(name), CREAM[1], CREAM[2], CREAM[3])
    end
    if rec.parked then
        tip:AddLine("Click to show " .. DOT .. " Right-click for more", HINT[1], HINT[2], HINT[3])
    else
        tip:AddLine("Alt-click to hide " .. DOT .. " Right-click for more", HINT[1], HINT[2], HINT[3])
    end
    tip:Show()
end

function BT.SlotLeave(btn, name)
    local rec = BT.collected[name]
    if not (rec and rec.btn == btn) then
        return
    end
    BT.HideSlotRing()
    if GameTooltip and GameTooltip:GetOwner() == btn then
        GameTooltip:Hide()
    end
end

function BT.UpdateDashes(list)
    local pool = BT.dashes
    if not pool then
        return
    end
    for i, rec in ipairs(list) do
        local tx = pool[i]
        if not tx then
            tx = BT.overlay:CreateTexture(nil, "OVERLAY")
            tx:SetTexture(MEDIA .. "dash-ring")
            tx:SetSize(36, 36)
            tx:SetVertexColor(STEEL[1], STEEL[2], STEEL[3], 0.9)
            pool[i] = tx
        end
        tx:ClearAllPoints()
        tx:SetPoint("CENTER", rec.btn, "CENTER", 0, 0)
        tx:Show()
    end
    for i = #list + 1, #pool do
        pool[i]:Hide()
    end
end

function BT.UpdateFooter(live, hidden)
    local tray = BT.tray
    if not (tray and tray.count) then
        return
    end
    if hidden > 0 then
        tray.count:SetText(live .. " " .. DOT .. " " .. hidden .. " hidden")
    else
        tray.count:SetText(tostring(live))
    end
    local c = BT.hideMode and ACCENT or STEEL
    if BT.eye then
        BT.eye.tex:SetVertexColor(c[1], c[2], c[3], 1)
    end
end

function BT.ShowMenu(rec)
    local m = BT.menu
    if not m then
        return
    end
    m.rec = rec
    if rec.parked then
        m.items[1].label:SetText("Show in tray")
        m.items[1].hint:SetText("Click")
    else
        m.items[1].label:SetText("Hide from tray")
        m.items[1].hint:SetText("Alt-click")
    end
    m.items[2].label:SetText("Keep on minimap")
    m.items[2].hint:SetText("")
    if GameTooltip then
        GameTooltip:Hide()
    end
    BT.HideSlotRing()
    local x, y = GetCursorPosition()
    local s = UIParent:GetEffectiveScale() or 1
    m:ClearAllPoints()
    m:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / s + 2, y / s - 2)
    m:Show()
end

function BT.HideMenu()
    if BT.menu then
        BT.menu:Hide()
    end
end

----------------------------------------------------------------------
-- Collection
----------------------------------------------------------------------
local function consider(obj, found, mode)
    if not touchable(obj) then
        return
    end
    local ok, name = pcall(obj.GetName, obj)
    if not ok or type(name) ~= "string" or name == "" then
        return
    end
    if lockedName(name) then
        BT.locked[name] = true
        return
    end
    BT.seen[name] = obj
    if BT.collected[name] and BT.collected[name].btn == obj then
        return
    end
    local good, why = isCandidate(obj, name, mode)
    if good then
        found[name] = obj
    else
        BT.skipped[name] = why or "skipped"
    end
end

local function scanParent(parent, found, mode)
    if not (parent and parent.GetChildren) then
        return
    end
    local kids = { parent:GetChildren() }
    for i = 1, #kids do
        consider(kids[i], found, mode)
    end
end

-- Children of UIParent that are anchored to the Minimap and are named like minimap buttons.
local function scanAnchored(found)
    if not (UIParent and Minimap) then
        return
    end
    local kids = { UIParent:GetChildren() }
    for i = 1, #kids do
        local obj = kids[i]
        local anchored = false
        -- 0.2.1: only a named Button that looks like a minimap button is ever measured. Ping pins,
        -- nameplates and every other frame of UIParent are left alone (GetPoint on a locked frame throws).
        local name
        if touchable(obj) then
            local okName, nm = pcall(obj.GetName, obj)
            if okName and type(nm) == "string" and nm ~= "" then
                name = nm
            end
        end
        local okType, otype = false, nil
        if name and not lockedName(name) and not db.exclude[name] then
            okType, otype = pcall(obj.GetObjectType, obj)
        end
        local worth = okType and otype == "Button" and not pinName(name) and (isLibName(name) or minimapButtonName(name))
        if name and lockedName(name) then
            BT.locked[name] = true
        end
        local okN, n = false, nil
        if worth then
            okN, n = pcall(obj.GetNumPoints, obj)
        end
        if worth and okN and n then
            for p = 1, n do
                local okP, _, rel = pcall(obj.GetPoint, obj, p)
                if not okP then
                    locked[obj] = true
                    break
                end
                if rel == Minimap or rel == MinimapBackdrop or rel == MinimapCluster then
                    anchored = true
                    break
                end
            end
        end
        if anchored then
            consider(obj, found, "anchored")
        end
    end
end

function BT.Collect()
    if not (db and db.enabled and BT.tray) then
        return
    end
    local found = {}
    scanParent(Minimap, found)
    scanParent(MinimapBackdrop, found)
    scanParent(MinimapCluster, found, "cluster")
    scanAnchored(found)
    -- LibDBIcon buttons that an addon parented somewhere else
    local LS = rawget(_G, "LibStub")
    if type(LS) == "table" and type(LS.GetLibrary) == "function" then
        local okL, lib = pcall(LS.GetLibrary, LS, "LibDBIcon-1.0", true)
        if okL and type(lib) == "table" and type(lib.GetButtonList) == "function" then
            local okB, list = pcall(lib.GetButtonList, lib)
            if okB and type(list) == "table" then
                for _, n in ipairs(list) do
                    local obj = rawget(_G, "LibDBIcon10_" .. tostring(n))
                    if type(obj) == "table" and obj.GetObjectType then
                        consider(obj, found)
                    end
                end
            end
        end
    end
    local added = 0
    for name, obj in pairs(found) do
        if not BT.collected[name] then
            local ok, err = pcall(adopt, obj, name)
            if ok then
                added = added + 1
            else
                BT.skipped[name] = "error: " .. tostring(err)
            end
        end
    end
    BT.Layout()
    return added
end

-- One pending re-check at a time, so a burst of addon loads costs one pass.
local function recheckSoon(delay)
    if BT.pending then
        return
    end
    BT.pending = true
    C_Timer.After(delay or 1.5, function()
        BT.pending = false
        BT.Collect()
    end)
end
BT.RecheckSoon = recheckSoon

local function reassertSoon()
    C_Timer.After(0, function()
        BT.ReassertAll()
        if BT.tray and BT.tray:IsShown() then
            BT.Layout()
        end
    end)
end

local function hookLib()
    if BT.libHooked then
        return
    end
    local LS = rawget(_G, "LibStub")
    if type(LS) ~= "table" or type(LS.GetLibrary) ~= "function" then
        return
    end
    local okL, lib = pcall(LS.GetLibrary, LS, "LibDBIcon-1.0", true)
    if not (okL and type(lib) == "table") then
        return
    end
    BT.libHooked = true
    if type(lib.RegisterCallback) == "function" then
        pcall(lib.RegisterCallback, BT, "LibDBIcon_IconCreated", function()
            C_Timer.After(0.6, BT.Collect)
        end)
    end
    -- After the library refreshes, shows or hides an icon, put the tray state back.
    for _, fn in ipairs({ "Refresh", "Show", "Hide", "SetButtonToPosition" }) do
        if type(lib[fn]) == "function" then
            pcall(hooksecurefunc, lib, fn, reassertSoon)
        end
    end
end

function BT.ReleaseAll()
    for _, n in ipairs(sortedNames()) do
        release(n)
    end
end

function BT.Passes()
    hookLib()
    C_Timer.After(3, function()
        hookLib()
        BT.Collect()
    end)
    C_Timer.After(9, BT.Collect)
    C_Timer.After(20, BT.Collect)
    -- Silent snapshots for later reading from SavedVariables. Each run replaces the log.
    -- The 30 s pass overwrites the 25 s one, so the stored log is the later state.
    C_Timer.After(25, function()
        BT.Debug(true)
    end)
    C_Timer.After(30, function()
        hookLib()
        BT.Collect()
        BT.Debug(true)
    end)
end

----------------------------------------------------------------------
-- Frames
----------------------------------------------------------------------
local function updateTogglePosition()
    local t = BT.toggle
    if not (t and Minimap) then
        return
    end
    local a = math.rad(BT.toggleAngle or db.angle or 225)
    local r = Minimap:GetWidth() / 2 + 4
    local x, y = math.cos(a) * r, math.sin(a) * r
    local shape = type(GetMinimapShape) == "function" and GetMinimapShape() or "ROUND"
    if shape == "SQUARE" then
        local half = Minimap:GetWidth() / 2 + 4
        local m = math.max(math.abs(math.cos(a)), math.abs(math.sin(a)))
        x, y = math.cos(a) / m * half, math.sin(a) / m * half
    end
    t:ClearAllPoints()
    t:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

BT.UpdateTogglePosition = updateTogglePosition

local function angleFromCursor()
    local cx, cy = GetCursorPosition()
    local s = Minimap:GetEffectiveScale()
    local mx, my = Minimap:GetCenter()
    if not (mx and my and s and s > 0) then
        return nil
    end
    local atan = math.atan2 or math.atan
    return math.deg(atan(cy / s - my, cx / s - mx))
end

local function followStep()
    local a = angleFromCursor()
    if a then
        db.angle = a % 360
        updateTogglePosition()
    end
end

local function startFollow(mode)
    if BT.ticker then
        BT.ticker:Cancel()
    end
    BT.following = mode
    BT.ticker = C_Timer.NewTicker(0.03, followStep)
end

local function stopFollow()
    if BT.ticker then
        BT.ticker:Cancel()
        BT.ticker = nil
    end
    BT.following = nil
end

local function edgeTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Traymeister", CREAM[1], CREAM[2], CREAM[3])
    local n = 0
    for _ in pairs(BT.collected) do
        n = n + 1
    end
    local verb = (BT.tray and BT.tray:IsShown()) and "Click to close" or "Click to open"
    GameTooltip:AddLine(verb .. " " .. DOT .. " " .. n .. " collected", HINT[1], HINT[2], HINT[3])
    GameTooltip:AddLine("Drag to move it around the ring", HINT[1], HINT[2], HINT[3])
    GameTooltip:Show()
end

-- Edge button: glow on hover, brighter glyph and a faint cyan inner ring while the tray is open.
function BT.UpdateEdge()
    local t = BT.toggle
    if not t then
        return
    end
    local open = BT.tray and BT.tray:IsShown() and true or false
    local a = (t.hover and 0.55 or 0) + (open and 0.4 or 0)
    if a > 0 then
        t.glow:SetVertexColor(1, 1, 1, math.min(a, 0.8))
        t.glow:Show()
    else
        t.glow:Hide()
    end
    t.lit:SetShown(open)
end

local function sidePoint(fromRight, fromBottom)
    return (fromBottom and "BOTTOM" or "TOP") .. (fromRight and "RIGHT" or "LEFT")
end

-- Nine textures cut from one 2x atlas. Corners keep their size; edges and centre stretch.
local function nineSlice(owner, spec, layer, sub, blend)
    local o, s = spec.out, 2
    local W, H = spec.texW, spec.texH
    local rw, rh = spec.refW * s, spec.refH * s
    local u = { 0, spec.l * s / W, (rw - spec.r * s) / W, rw / W }
    local v = { 0, spec.t * s / H, (rh - spec.b * s) / H, rh / H }
    local xe = { { false, -o }, { false, spec.l - o }, { true, o - spec.r }, { true, o } }
    local ye = { { false, o }, { false, o - spec.t }, { true, spec.b - o }, { true, -o } }
    local parts = {}
    for row = 1, 3 do
        for col = 1, 3 do
            if spec.center or row ~= 2 or col ~= 2 then
                local tx = owner:CreateTexture(nil, layer, nil, sub)
                tx:SetTexture(MEDIA .. spec.file)
                tx:SetTexCoord(u[col], u[col + 1], v[row], v[row + 1])
                if blend then
                    tx:SetBlendMode(blend)
                end
                local x0, x1, y0, y1 = xe[col], xe[col + 1], ye[row], ye[row + 1]
                tx:SetPoint("TOPLEFT", owner, sidePoint(x0[1], y0[1]), x0[2], y0[2])
                tx:SetPoint("BOTTOMRIGHT", owner, sidePoint(x1[1], y1[1]), x1[2], y1[2])
                parts[#parts + 1] = tx
            end
        end
    end
    return parts
end

local function menuItem(menu, i)
    local b = CreateFrame("Button", nil, menu)
    b:SetHeight(22)
    b:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, -4 - (i - 1) * 22)
    b:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -4, -4 - (i - 1) * 22)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints(b)
    b.hl:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.14)
    b.label = b:CreateFontString(nil, "OVERLAY")
    b.label:SetFont(FONT_NARROW, 12.5, "")
    b.label:SetPoint("LEFT", b, "LEFT", 8, 0)
    b.label:SetTextColor(CREAM[1], CREAM[2], CREAM[3])
    b.hint = b:CreateFontString(nil, "OVERLAY")
    b.hint:SetFont(FONT_NARROW, 11, "")
    b.hint:SetPoint("RIGHT", b, "RIGHT", -8, 0)
    b.hint:SetTextColor(HINT[1], HINT[2], HINT[3])
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    return b
end

-- Small dark-glass menu (no UIDropDownMenu).
local function buildMenu()
    local m = CreateFrame("Frame", "TraymeisterMenu", UIParent)
    m:SetFrameStrata("FULLSCREEN_DIALOG")
    m:SetSize(176, 8 + 2 * 22)
    m:SetClampedToScreen(true)
    m:EnableMouse(true)
    m.ink = m:CreateTexture(nil, "BACKGROUND", nil, 0)
    m.ink:SetAllPoints(m)
    m.ink:SetColorTexture(0.02, 0.03, 0.04, 1)
    m.body = m:CreateTexture(nil, "BACKGROUND", nil, 1)
    m.body:SetPoint("TOPLEFT", m, "TOPLEFT", 1, -1)
    m.body:SetPoint("BOTTOMRIGHT", m, "BOTTOMRIGHT", -1, 1)
    m.body:SetColorTexture(0.082, 0.098, 0.122, 0.98)
    m.hair = m:CreateTexture(nil, "BORDER")
    m.hair:SetPoint("TOPLEFT", m, "TOPLEFT", 1, -1)
    m.hair:SetPoint("TOPRIGHT", m, "TOPRIGHT", -1, -1)
    m.hair:SetHeight(1)
    m.hair:SetColorTexture(1, 1, 1, 0.07)
    m.items = { menuItem(m, 1), menuItem(m, 2) }
    m.items[1]:SetScript("OnClick", function()
        local rec = m.rec
        m:Hide()
        if rec and BT.collected[rec.name] == rec then
            BT.SetHidden(rec.name, not rec.parked)
        end
    end)
    m.items[2]:SetScript("OnClick", function()
        local rec = m.rec
        m:Hide()
        if rec and BT.collected[rec.name] == rec then
            BT.KeepOnMinimap(rec.name)
        end
    end)
    m:SetScript("OnHide", function()
        m.rec = nil
    end)
    m:Hide()
    BT.menu = m
end

local function buildFrames()
    if BT.tray then
        return
    end
    -- Full-screen mouse catcher under the tray: a click outside the tray closes it.
    local catcher = CreateFrame("Frame", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("DIALOG")
    catcher:SetFrameLevel(0)
    catcher:EnableMouse(true)
    catcher:SetScript("OnMouseDown", function()
        BT.Close()
    end)
    catcher:Hide()
    BT.catcher = catcher

    local tray = CreateFrame("Frame", "TraymeisterFrame", UIParent)
    tray:SetSize(2 * PAD + 3 * SLOT + 2 * GAP, PAD + SLOT + PAD + FOOT)
    tray:SetFrameStrata("DIALOG")
    tray:SetFrameLevel(1)
    tray:SetClampedToScreen(true)
    tray:EnableMouse(true)
    -- Neon frame: additive glow, then the pre-punched dark-glass fill, then the rim. Texture alpha only.
    tray.glow = nineSlice(tray, SLICES.glow, "BACKGROUND", -8, "ADD")
    tray.fill = nineSlice(tray, SLICES.fill, "BACKGROUND", 0, "BLEND")
    tray.rim = nineSlice(tray, SLICES.rim, "BORDER", 0, "BLEND")
    tray.empty = tray:CreateFontString(nil, "OVERLAY")
    tray.empty:SetFont(FONT_NARROW, 11, "")
    tray.empty:SetTextColor(HINT[1], HINT[2], HINT[3])
    tray.empty:SetText("No addon buttons")
    tray.count = tray:CreateFontString(nil, "OVERLAY")
    tray.count:SetFont(FONT_NARROW, 11, "")
    tray.count:SetTextColor(HINT[1], HINT[2], HINT[3])
    tray.count:SetPoint("LEFT", tray, "BOTTOMLEFT", 14, FOOT / 2)
    tray.count:SetText("0")
    tray:SetScript("OnMouseDown", function()
        BT.HideMenu()
    end)
    tray:Hide()
    tray:SetScript("OnHide", function()
        if BT.holdTicker then
            BT.holdTicker:Cancel()
            BT.holdTicker = nil
        end
        BT.catcher:Hide()
        BT.HideMenu()
        BT.HideSlotRing()
        BT.UpdateEdge()
    end)
    tray:SetScript("OnShow", function()
        BT.catcher:Show()
        -- while open, put back anything an addon changes (alpha, hide, strata) twice a second
        if not BT.holdTicker then
            BT.holdTicker = C_Timer.NewTicker(0.5, function()
                BT.ReassertAll()
            end)
        end
        BT.UpdateEdge()
    end)
    BT.tray = tray

    -- Overlay above the buttons for the hover ring and the dashed rings; it never takes the mouse.
    local overlay = CreateFrame("Frame", nil, tray)
    overlay:SetAllPoints(tray)
    overlay:SetFrameLevel(tray:GetFrameLevel() + 8)
    overlay:EnableMouse(false)
    BT.overlay = overlay
    BT.slotRing = overlay:CreateTexture(nil, "OVERLAY")
    BT.slotRing:SetTexture(MEDIA .. "slot-ring")
    BT.slotRing:SetSize(36, 36)
    BT.slotRing:SetVertexColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    BT.slotRing:Hide()
    BT.dashes = {}

    -- Eye: hide mode toggle, steel when off, cyan when on.
    local eye = CreateFrame("Button", nil, tray)
    eye:SetSize(20, 20)
    eye:SetPoint("CENTER", tray, "BOTTOMRIGHT", -22, FOOT / 2)
    eye:SetFrameLevel(tray:GetFrameLevel() + 2)
    eye.tex = eye:CreateTexture(nil, "ARTWORK")
    eye.tex:SetTexture(MEDIA .. "eye")
    eye.tex:SetSize(16, 16)
    eye.tex:SetPoint("CENTER", eye, "CENTER", 0, 0)
    eye.tex:SetVertexColor(STEEL[1], STEEL[2], STEEL[3], 1)
    eye:SetScript("OnClick", function(self)
        BT.hideMode = not BT.hideMode
        BT.HideMenu()
        BT.Layout()
        if GameTooltip:GetOwner() == self then
            GameTooltip:Hide()
        end
    end)
    eye:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(BT.hideMode and "Leave hide mode" or "Show hidden slots", CREAM[1], CREAM[2], CREAM[3])
        GameTooltip:Show()
    end)
    eye:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    BT.eye = eye

    buildMenu()
    -- Escape closes the tray and the menu
    local special = rawget(_G, "UISpecialFrames")
    if type(special) == "table" then
        table.insert(special, "TraymeisterFrame")
        table.insert(special, "TraymeisterMenu")
    end

    -- Edge button: steel ring with the Peeking Rings glyph.
    local t = CreateFrame("Button", "TraymeisterToggle", Minimap)
    t:SetSize(31, 31)
    t:SetFrameStrata("MEDIUM")
    t:SetFrameLevel(8)
    t:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    t:RegisterForDrag("LeftButton")
    t.glow = t:CreateTexture(nil, "BACKGROUND", nil, -8)
    t.glow:SetTexture(MEDIA .. "edge-glow")
    t.glow:SetSize(44, 44)
    t.glow:SetPoint("CENTER", t, "CENTER", 0, 0)
    t.glow:SetBlendMode("ADD")
    t.glow:Hide()
    t.face = t:CreateTexture(nil, "ARTWORK", nil, 0)
    t.face:SetTexture(MEDIA .. "edge")
    t.face:SetAllPoints(t)
    t.glyph = t:CreateTexture(nil, "ARTWORK", nil, 1)
    t.glyph:SetTexture(MEDIA .. "glyph")
    t.glyph:SetSize(16, 16)
    t.glyph:SetPoint("TOPLEFT", t, "TOPLEFT", 7, -7)
    t.lit = t:CreateTexture(nil, "OVERLAY")
    t.lit:SetTexture(MEDIA .. "edge-lit")
    t.lit:SetAllPoints(t)
    t.lit:SetBlendMode("ADD")
    t.lit:Hide()
    t:SetScript("OnClick", function(_, button)
        if BT.following then
            stopFollow()
            return
        end
        if button == "RightButton" then
            startFollow("click")
        else
            BT.Toggle()
        end
    end)
    t:SetScript("OnDragStart", function()
        GameTooltip:Hide()
        startFollow("drag")
    end)
    t:SetScript("OnDragStop", stopFollow)
    t:SetScript("OnEnter", function(self)
        self.hover = true
        BT.UpdateEdge()
        edgeTooltip(self)
    end)
    t:SetScript("OnLeave", function(self)
        self.hover = false
        BT.UpdateEdge()
        GameTooltip:Hide()
    end)
    t:SetScript("OnHide", stopFollow)
    BT.toggle = t
    updateTogglePosition()
end

----------------------------------------------------------------------
-- Enable and disable
----------------------------------------------------------------------
function BT.SetEnabled(on)
    db.enabled = on and true or false
    if on then
        BT.toggle:Show()
        BT.Collect()
        BT.Passes()
    else
        BT.Close()
        BT.ReleaseAll()
        BT.toggle:Hide()
    end
end

----------------------------------------------------------------------
-- Slash command
----------------------------------------------------------------------
local function resolve(arg)
    arg = lower(arg)
    if arg == "" then
        return nil
    end
    local pool = {}
    for n in pairs(BT.collected) do
        pool[n] = true
    end
    for n in pairs(BT.skipped) do
        pool[n] = true
    end
    for n in pairs(db.exclude) do
        pool[n] = true
    end
    local esc = string.gsub(arg, "%W", "%%%0")
    local partial
    local count = 0
    for n in pairs(pool) do
        if lower(n) == arg then
            return n
        end
        if string.match(lower(n), esc) then
            partial = n
            count = count + 1
        end
    end
    if count == 1 then
        return partial
    end
    return nil, count
end

local function joined(t)
    return #t > 0 and table.concat(t, ", ") or "none"
end

local function objName(o)
    if not o then
        return "none"
    end
    local ok, n = pcall(o.GetName, o)
    if ok and type(n) == "string" and n ~= "" then
        return n
    end
    return "unnamed"
end

-- Icon file on a button: the normal texture, or a region named icon (LibDBIcon uses that).
local function pathOf(tex)
    if not tex then
        return "no region", false
    end
    if type(tex.GetTexture) ~= "function" then
        return "region, no GetTexture", false
    end
    local ok, t = pcall(tex.GetTexture, tex)
    if not ok or t == nil or t == "" then
        return "region, no file", false
    end
    return tostring(t), true
end

local function textureNote(btn)
    local nt
    if type(btn.GetNormalTexture) == "function" then
        local ok, v = pcall(btn.GetNormalTexture, btn)
        if ok then
            nt = v
        end
    end
    local icon
    local okI, v = pcall(function()
        return btn.icon
    end)
    if okI then
        icon = v
    end
    local npath, nfile = pathOf(nt)
    local ipath, ifile = pathOf(icon)
    return "normal=" .. npath .. " icon=" .. ipath, (nfile or ifile)
end

local LOG_CAP = 200

-- Build one debug snapshot. quiet = true writes only to TraymeisterDB.debugLog (no chat).
-- Each run assigns a brand-new table to debugLog (overwrite, never append). Cap is 200 lines.
-- Collected buttons come first. Map pins and nav dots are omitted, with one count line.
function BT.Debug(quiet)
    local listed = {}
    for n in pairs(BT.seen) do
        listed[n] = true
    end
    for n in pairs(BT.collected) do
        listed[n] = true
    end
    local other = {}
    local pins = 0
    for n in pairs(listed) do
        if BT.collected[n] then
            -- collected rows use sortedNames() so they stay A-Z
        elseif BT.skipped[n] == "map pin or nav dot" then
            pins = pins + 1
        else
            other[#other + 1] = n
        end
    end
    local got = sortedNames()
    sortNames(other)

    -- Slot numbers match the tray layout: shown collected buttons, A-Z by label, starting at 1.
    local slots, slot = {}, 0
    for _, n in ipairs(got) do
        local rec = BT.collected[n]
        if rec and rec.btn:IsShown() then
            slot = slot + 1
            slots[n] = slot
        end
    end

    local trayNote = "tray not built"
    if BT.tray then
        trayNote = string.format("tray shown %s, %dx%d, strata %s level %d",
            tostring(BT.tray:IsShown()), BT.tray:GetWidth() or 0, BT.tray:GetHeight() or 0,
            tostring(BT.tray:GetFrameStrata()), BT.tray:GetFrameLevel() or 0)
    end
    local stamp = 0
    if type(time) == "function" then
        stamp = time()
    end
    local header = string.format("Traymeister %s debug at %s, %s, %d candidates",
        VERSION, tostring(stamp), trayNote, #got + #other)

    local lines = { header }
    lines[#lines + 1] = pins .. " map pins or nav dots left out of this report"
    local bare = {}
    local function addRow(n)
        local rec = BT.collected[n]
        local obj = rec and rec.btn or BT.seen[n]
        local result
        if rec then
            result = "collected"
            if rec.lib and hiddenBySetting(obj) then
                result = "collected, hidden by its addon setting"
            elseif db.hidden[n] then
                result = "collected, hidden from tray"
            elseif not obj:IsShown() then
                result = "collected, not shown (its addon hid it)"
            end
        else
            result = BT.skipped[n] or "not collected"
            if isLibName(n) and hiddenBySetting(obj) then
                result = result .. "; hidden by its addon setting"
            end
        end
        local w, h = obj:GetWidth() or 0, obj:GetHeight() or 0
        local tex, hasFile = textureNote(obj)
        local slotBit = "-"
        local fixBit = "-"
        if rec then
            slotBit = slots[n] and ("slot " .. slots[n]) or "no slot"
            local sFix = strataIsFixed(obj) and "yes" or "no"
            local lFix = levelIsFixed(obj) and "yes" or "no"
            fixBit = "fixed=S/L " .. sFix .. "/" .. lFix
        end
        lines[#lines + 1] = string.format("%s | %s | %s | %.2f (eff %.2f) | %dx%d | %s/%d | %s | %s | %s | %s",
            n, objName(obj:GetParent()), tostring(obj:IsShown()), obj:GetAlpha() or 0,
            obj:GetEffectiveAlpha() or 0, w, h, tostring(obj:GetFrameStrata()),
            obj:GetFrameLevel() or 0, fixBit, result, slotBit, tex)
        if rec and (w == 0 or h == 0 or not hasFile) then
            bare[#bare + 1] = n .. " (" .. w .. "x" .. h .. ", " .. tex .. ")"
        end
    end
    for _, n in ipairs(got) do
        addRow(n)
    end
    if #bare > 0 then
        lines[#lines + 1] = "collected with no texture or zero size: " .. table.concat(bare, "; ")
    else
        lines[#lines + 1] = "collected with no texture or zero size: none"
    end
    for _, n in ipairs(other) do
        addRow(n)
    end

    local total = #lines
    if total > LOG_CAP then
        local dropped = total - (LOG_CAP - 1)
        local capped = {}
        for i = 1, LOG_CAP - 1 do
            capped[i] = lines[i]
        end
        capped[LOG_CAP] = dropped .. " more lines dropped (cap " .. LOG_CAP .. ")"
        lines = capped
    end

    if db then
        db.debugLog = lines
    end
    if not quiet then
        for i = 1, #lines do
            say(lines[i])
        end
    end
    return lines
end

local function slash(msg)
    msg = tostring(msg or "")
    local cmd, rest = string.match(msg, "^%s*(%S*)%s*(.-)%s*$")
    cmd = lower(cmd)
    if cmd == "on" then
        BT.SetEnabled(true)
        say("on")
    elseif cmd == "off" then
        BT.SetEnabled(false)
        say("off. Buttons are back on the minimap ring.")
    elseif cmd == "list" then
        local got, leftNames, left = {}, {}, {}
        for n in pairs(BT.collected) do
            got[#got + 1] = n
        end
        for n in pairs(BT.skipped) do
            leftNames[#leftNames + 1] = n
        end
        sortNames(got)
        sortNames(leftNames)
        for _, n in ipairs(leftNames) do
            left[#left + 1] = n .. " (" .. BT.skipped[n] .. ")"
        end
        say("collected (" .. #got .. "): " .. joined(got))
        say("left on the ring (" .. #left .. "): " .. joined(left))
    elseif cmd == "skip" or cmd == "keep" then
        local name, many = resolve(rest)
        if not name then
            say(rest == "" and ("usage: /traymeister " .. cmd .. " <button name>") or
                (many and many > 1) and ("more than one match for '" .. rest .. "'; type more of the name.") or
                ("no button named '" .. rest .. "'. Try /traymeister list."))
            return
        end
        db.exclude[name] = "user"
        db.hidden[name] = nil
        release(name)
        BT.skipped[name] = "skipped by you"
        BT.Layout()
        say(name .. " stays on the ring.")
    elseif cmd == "take" then
        local name = resolve(rest)
        if not name then
            say("usage: /traymeister take <button name>")
            return
        end
        db.exclude[name] = nil
        BT.skipped[name] = nil
        BT.Collect()
        say(name .. " goes back in the tray.")
    elseif cmd == "debug" then
        BT.Debug()
    elseif cmd == "rescan" then
        BT.Collect()
        say("scanned.")
    elseif cmd == "cols" then
        local n = tonumber(rest)
        if n then
            db.cols = math.max(2, math.min(MAXCOLS, math.floor(n)))
            BT.Layout()
        end
        say("tray columns: " .. db.cols)
    elseif cmd == "reset" then
        db.angle = 225
        updateTogglePosition()
        say("tray button moved back to the lower left of the ring.")
    else
        say("/traymeister on | off | list | skip <name> | keep <name> | take <name> | cols <2-10> | rescan | debug | reset")
        say("skip and keep leave a button on the ring; take puts it back in the tray.")
    end
end

----------------------------------------------------------------------
-- Events
----------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 ~= ADDON then
        if BT.tray and db and db.enabled then
            recheckSoon(1.5)
        end
    elseif event == "ADDON_LOADED" and arg1 == ADDON then
        initDB()
        SLASH_TRAYMEISTER1 = "/traymeister"
        SLASH_TRAYMEISTER2 = "/buttontray"      -- quiet alias for older notes
        SlashCmdList["TRAYMEISTER"] = slash
    elseif event == "PLAYER_ENTERING_WORLD" then
        if not db then
            return
        end
        buildFrames()
        if db.enabled then
            BT.toggle:Show()
            BT.Passes()
        else
            BT.toggle:Hide()
        end
    end
end)
