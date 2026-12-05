-- Traymeister 0.1.5
-- Gathers addon minimap buttons (LibDBIcon and other named addon Buttons) into one
-- compact tray. One small button on the minimap edge opens and closes the tray.
-- C_Timer only (no per-frame scripts). Never opens the world map. Writes only to chat.
local ADDON = "Traymeister"
local VERSION = "0.1.5"

local BT = { collected = {}, order = {}, skipped = {}, seen = {}, internal = false }
_G.TraymeisterAddon = BT

local DEFAULTS = {
    enabled = true,
    angle = 225,      -- degrees around the minimap ring
    cols = 5,
    exclude = {},     -- name -> "default" | "user": buttons that stay on the ring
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
    "^QuestieFrame", "^HereBeDragons", "^HBD", "^HBDPins",
    "^QuestmeisterMinimapRoute", "^QuestmeisterNav", "^QuestmeisterPop", "^QuestmeisterDot",
    "^Traymeister", "^ButtonTray",
}
local QM_BUTTON = "QuestmeisterMinimapButton"

-- Palette copied from Questmeister's dark panels.
local BACK = { 0.043, 0.059, 0.078, 0.97 }
local EDGE = { 0.17, 0.24, 0.29, 1 }
local TEAL = { 0.30, 0.85, 0.90, 1 }
local GOLD = { 0.90, 0.76, 0.36 }

local CELL, PAD, MAXCOLS = 36, 8, 10

local function say(msg)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cff4dd9e6Traymeister:|r " .. tostring(msg))
    end
end

local function lower(s)
    return string.lower(tostring(s or ""))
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
    local w, h = obj:GetWidth(), obj:GetHeight()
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
        if cur and cur.btn == self and cur.layerOn then
            applyTrayLayer(cur)
        end
    end)
end

local function adopt(btn, name)
    if BT.collected[name] and BT.collected[name].btn == btn then
        return
    end
    local rec = { btn = btn, name = name, points = {} }
    rec.parent = btn:GetParent()
    for i = 1, btn:GetNumPoints() do
        local point, rel, relPoint, x, y = btn:GetPoint(i)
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
        rec.realSetAlpha(self, 1)
    end
    btn.Hide = function(self, ...)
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
end

----------------------------------------------------------------------
-- Layout
----------------------------------------------------------------------
local function sortedNames()
    local names = {}
    for n in pairs(BT.collected) do
        names[#names + 1] = n
    end
    table.sort(names, function(a, b)
        return lower(a) < lower(b)
    end)
    return names
end

-- Opaque and shown, unless the button's addon setting hides it. Non-LibDBIcon buttons are never
-- forced to show, because their own settings (often named minimapButton or hide) may keep them off.
function BT.Reassert(rec)
    local btn = rec.btn
    rec.realSetAlpha(btn, 1)
    -- sit above the tray panel even when the addon fixed its own strata or level
    applyTrayLayer(rec)
    if rec.fade then
        pcall(rec.fade.Stop, rec.fade)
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

function BT.Layout()
    local tray = BT.tray
    if not tray then
        return
    end
    local cols = db.cols
    local shown = {}
    for _, n in ipairs(sortedNames()) do
        local rec = BT.collected[n]
        BT.Reassert(rec)
        if rec.btn:IsShown() then
            shown[#shown + 1] = rec
        end
    end
    local count = #shown
    local usedCols = math.max(1, math.min(cols, count))
    local rows = math.max(1, math.ceil(count / cols))
    tray:SetSize(PAD * 2 + usedCols * CELL, PAD * 2 + rows * CELL)
    if count == 0 then
        tray:SetSize(PAD * 2 + 3 * CELL, PAD * 2 + CELL)
    end
    tray.empty:SetShown(count == 0)
    for i, rec in ipairs(shown) do
        local c = (i - 1) % cols
        local r = math.floor((i - 1) / cols)
        local x = PAD + c * CELL + CELL / 2
        local y = -(PAD + r * CELL + CELL / 2)
        local s = rec.fit or 1
        rec.btn:SetScale(rec.fit or rec.scale or 1)
        BT.internal = true
        rec.realClear(rec.btn)
        rec.realSetPoint(rec.btn, "CENTER", tray, "TOPLEFT", x / s, y / s)
        BT.internal = false
    end
end

function BT.PlaceTray()
    local tray, mm = BT.tray, Minimap
    if not (tray and mm) then
        return
    end
    local cx = mm:GetCenter()
    local screenW = UIParent:GetWidth()
    tray:ClearAllPoints()
    if cx and cx > screenW / 2 then
        tray:SetPoint("TOPRIGHT", mm, "TOPLEFT", -10, 0)
    else
        tray:SetPoint("TOPLEFT", mm, "TOPRIGHT", 10, 0)
    end
end

function BT.Open()
    if not BT.tray then
        return
    end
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
-- Collection
----------------------------------------------------------------------
local function consider(obj, found, mode)
    local ok, name = pcall(obj.GetName, obj)
    if not ok or type(name) ~= "string" or name == "" then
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
        local okN, n = pcall(obj.GetNumPoints, obj)
        if okN and n then
            for p = 1, n do
                local _, rel = obj:GetPoint(p)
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
    local a = math.rad(db.angle or 225)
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

local function tooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Traymeister", TEAL[1], TEAL[2], TEAL[3])
    local n = 0
    for _ in pairs(BT.collected) do
        n = n + 1
    end
    GameTooltip:AddLine(n .. " addon button" .. (n == 1 and "" or "s") .. " collected", 1, 1, 1)
    GameTooltip:AddLine("Click: open or close the tray", 0.7, 0.75, 0.8)
    GameTooltip:AddLine("Right-click, then click again: move it around the ring", 0.7, 0.75, 0.8)
    GameTooltip:AddLine("Drag: move it around the ring", 0.7, 0.75, 0.8)
    GameTooltip:Show()
end

-- Backdrop textures stay on BACKGROUND and BORDER so they sit under collected buttons.
local function setBackdrop(f)
    f.edge = f:CreateTexture(nil, "BACKGROUND", nil, 0)
    f.edge:SetAllPoints(f)
    f.edge:SetColorTexture(EDGE[1], EDGE[2], EDGE[3], EDGE[4])
    f.back = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.back:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    f.back:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    f.back:SetColorTexture(BACK[1], BACK[2], BACK[3], BACK[4])
    f.accent = f:CreateTexture(nil, "BORDER")
    f.accent:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    f.accent:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
    f.accent:SetWidth(2)
    f.accent:SetColorTexture(TEAL[1], TEAL[2], TEAL[3], 1)
end

local function buildFrames()
    if BT.tray then
        return
    end
    local tray = CreateFrame("Frame", "TraymeisterFrame", UIParent)
    tray:SetSize(PAD * 2 + 3 * CELL, PAD * 2 + CELL)
    tray:SetFrameStrata("DIALOG")
    tray:SetFrameLevel(1)
    tray:SetClampedToScreen(true)
    tray:EnableMouse(true)
    setBackdrop(tray)
    tray.empty = tray:CreateFontString(nil, "OVERLAY")
    tray.empty:SetFont("Fonts\\FRIZQT__.TTF", 11, "")
    tray.empty:SetPoint("CENTER", tray, "CENTER", 0, 0)
    tray.empty:SetTextColor(0.6, 0.66, 0.72)
    tray.empty:SetText("No addon buttons")
    tray:Hide()
    tray:SetScript("OnHide", function()
        if BT.holdTicker then
            BT.holdTicker:Cancel()
            BT.holdTicker = nil
        end
        if BT.toggle then
            BT.toggle.glyphOpen:SetShown(false)
        end
    end)
    tray:SetScript("OnShow", function()
        -- while open, put back anything an addon changes (alpha, hide, strata) twice a second
        if not BT.holdTicker then
            BT.holdTicker = C_Timer.NewTicker(0.5, function()
                BT.ReassertAll()
            end)
        end
        if BT.toggle then
            BT.toggle.glyphOpen:SetShown(true)
        end
    end)
    BT.tray = tray
    -- Escape closes it
    local special = rawget(_G, "UISpecialFrames")
    if type(special) == "table" then
        table.insert(special, "TraymeisterFrame")
    end

    local t = CreateFrame("Button", "TraymeisterToggle", Minimap)
    t:SetSize(31, 31)
    t:SetFrameStrata("MEDIUM")
    t:SetFrameLevel(8)
    t:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    t:RegisterForDrag("LeftButton")
    t.disc = t:CreateTexture(nil, "BACKGROUND")
    t.disc:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    t.disc:SetSize(21, 21)
    t.disc:SetPoint("TOPLEFT", t, "TOPLEFT", 7, -5)
    t.disc:SetVertexColor(BACK[1] * 2, BACK[2] * 2, BACK[3] * 2, 1)
    t.ring = t:CreateTexture(nil, "OVERLAY")
    t.ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    t.ring:SetSize(53, 53)
    t.ring:SetPoint("TOPLEFT", t, "TOPLEFT", 0, 0)
    t.ring:SetVertexColor(0.55, 0.75, 0.8)
    -- four-dot grid glyph
    t.dots = {}
    for i = 0, 3 do
        local d = t:CreateTexture(nil, "ARTWORK")
        d:SetSize(5, 5)
        d:SetPoint("CENTER", t, "CENTER", -5.5 + (i % 2) * 7 + 0.5, 5.5 - math.floor(i / 2) * 7 - 0.5)
        d:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
        t.dots[#t.dots + 1] = d
    end
    t.glyphOpen = t:CreateTexture(nil, "ARTWORK", nil, 2)
    t.glyphOpen:SetSize(21, 21)
    t.glyphOpen:SetPoint("TOPLEFT", t, "TOPLEFT", 7, -5)
    t.glyphOpen:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    t.glyphOpen:SetVertexColor(TEAL[1], TEAL[2], TEAL[3], 0.18)
    t.glyphOpen:Hide()
    t.hl = t:CreateTexture(nil, "HIGHLIGHT")
    t.hl:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    t.hl:SetBlendMode("ADD")
    t.hl:SetAllPoints(t)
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
    t:SetScript("OnEnter", tooltip)
    t:SetScript("OnLeave", function()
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
    table.sort(t, function(a, b)
        return lower(a) < lower(b)
    end)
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
    table.sort(other, function(a, b)
        return lower(a) < lower(b)
    end)

    -- Slot numbers match the tray layout: shown collected buttons, A-Z by name, starting at 1.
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
        local got, left = {}, {}
        for n in pairs(BT.collected) do
            got[#got + 1] = n
        end
        for n, why in pairs(BT.skipped) do
            left[#left + 1] = n .. " (" .. why .. ")"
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
