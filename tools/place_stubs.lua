-- Shared stub world for the Layoutmeister and Questmeister placement tests (Lua 5.1, no game client).
local S = { timers = {}, tickers = {}, chat = {}, frames = {}, combat = false, now = 1000 }

S.NOOPS = {
    "SetTexCoord", "SetDrawLayer", "SetBlendMode", "Raise", "Lower", "SetFixedFrameLevel", "SetFixedFrameStrata",
    "SetPropagateKeyboardInput", "SetHitRectInsets", "SetNormalTexture", "SetHighlightTexture", "SetPushedTexture",
    "GetNormalTexture", "GetHighlightTexture", "GetPushedTexture", "SetResizable", "SetMouseClickEnabled",
    "SetMouseMotionEnabled", "SetIgnoreParentAlpha", "SetOwner", "AddLine", "GetTexture", "SetAtlas", "SetRotation",
    "SetSnapToPixelGrid", "SetTexelSnappingBias", "SetMaskTexture", "AddMaskTexture", "SetJustifyV", "SetWordWrap",
    "SetMaxLines", "SetShadowOffset", "SetShadowColor", "SetSpacing", "GetStringWidth", "GetStringHeight",
    "SetClipsChildren", "SetID", "GetID", "SetEnabled", "Enable", "Disable", "IsEnabled", "SetChecked", "GetChecked",
    "Click", "LockHighlight", "UnlockHighlight", "SetDisabledTexture", "GetRegions", "GetNumRegions", "IsForbidden",
    "SetMinResize", "SetMaxResize", "SetNormalFontObject", "SetHighlightFontObject", "EnableKeyboard",
    "IsFrameLevelFixed", "IsFrameStrataFixed", "GetFrameLevelFixed", "SetGradient", "SetDesaturated", "SetHorizTile",
    "SetVertTile", "SetScrollChild", "SetVerticalScroll", "GetVerticalScroll", "GetVerticalScrollRange",
}

local function newObj(objType, name, parent)
    local o = { _type = objType, _name = name, _parent = parent, _scripts = {}, _hooks = {}, _events = {},
        _shown = true, _alpha = 1, _scale = 1, _points = {}, _w = 200, _h = 100, _strata = "MEDIUM",
        _mouse = false, _kids = {}, _over = false, _protected = false }
    function o:GetName() return self._name end
    function o:GetObjectType() return self._type end
    function o:SetPoint(p, rel, rp, x, y)
        if type(rel) == "number" then rel, rp, x, y = nil, p, rel, rp end
        self._points[#self._points + 1] = { p, rel, rp or p, x or 0, y or 0 }
    end
    function o:ClearAllPoints() self._points = {} end
    function o:GetNumPoints() return #self._points end
    function o:GetPoint(i) local p = self._points[i or 1]; if p then return p[1], p[2], p[3], p[4], p[5] end end
    function o:SetAllPoints(rel) self._points = { { "TOPLEFT", rel, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", rel, "BOTTOMRIGHT", 0, 0 } } end
    function o:SetScale(s) self._scale = s end
    function o:GetScale() return self._scale end
    function o:GetEffectiveScale() return self._scale end
    function o:SetAlpha(a) self._alpha = a end
    function o:GetAlpha() return self._alpha end
    function o:SetFrameStrata(s) self._strata = s end
    function o:GetFrameStrata() return self._strata end
    function o:SetFrameLevel() end
    function o:GetFrameLevel() return 5 end
    function o:SetSize(w, h) self._w, self._h = w, h end
    function o:SetWidth(w) self._w = w end
    function o:SetHeight(h) self._h = h end
    function o:GetWidth() return self._w end
    function o:GetHeight() return self._h end
    function o:GetSize() return self._w, self._h end
    function o:GetLeft() return self._left or 100 end
    function o:GetRight() return (self._left or 100) + self._w end
    function o:GetTop() return self._top or 500 end
    function o:GetBottom() return (self._top or 500) - self._h end
    function o:GetCenter() return (self._left or 100) + self._w / 2, (self._top or 500) - self._h / 2 end
    function o:Show()
        local was = self._shown
        self._shown = true
        if not was then self:_run("OnShow") end
    end
    function o:Hide()
        local was = self._shown
        self._shown = false
        if was then self:_run("OnHide") end
    end
    function o:SetShown(v) if v then self:Show() else self:Hide() end end
    function o:IsShown() return self._shown end
    function o:IsVisible() return self._shown end
    function o:EnableMouse(v) self._mouse = v and true or false end
    function o:IsMouseEnabled() return self._mouse end
    function o:EnableMouseWheel() end
    function o:IsMouseOver() return self._over end
    function o:IsProtected() return self._protected end
    function o:SetMovable() end
    function o:IsMovable() return true end
    function o:StartMoving() self._moving = true end
    function o:StopMovingOrSizing() self._moving = false end
    function o:SetClampedToScreen() end
    function o:RegisterForDrag() end
    function o:RegisterForClicks() end
    function o:SetScript(w, fn) self._scripts[w] = fn end
    function o:GetScript(w) return self._scripts[w] end
    function o:HookScript(w, fn) self._hooks[w] = self._hooks[w] or {}; table.insert(self._hooks[w], fn) end
    function o:_run(w, ...)
        if self._scripts[w] then self._scripts[w](self, ...) end
        for _, fn in ipairs(self._hooks[w] or {}) do fn(self, ...) end
    end
    function o:RegisterEvent(e) self._events[e] = true end
    function o:UnregisterEvent(e) self._events[e] = nil end
    function o:GetChildren() return unpack(self._kids) end
    function o:GetParent() return self._parent end
    function o:SetParent(p) self._parent = p end
    function o:CreateTexture() return newObj("Texture") end
    function o:CreateFontString() return newObj("FontString") end
    function o:SetText(t) self._text = t end
    function o:GetText() return self._text end
    function o:SetFont() end
    function o:SetTextColor() end
    function o:SetColorTexture() end
    function o:SetTexture() end
    function o:SetVertexColor() end
    function o:SetJustifyH() end
    function o:SetMultiLine() end
    function o:SetAutoFocus() end
    function o:SetFontObject() end
    function o:SetMaxLetters() end
    function o:HighlightText() end
    function o:SetFocus() end
    function o:ClearFocus() end
    function o:SetTextInsets() end
    function o:SetToplevel() end
    function o:SetBackdrop() end
    function o:SetBackdropColor() end
    function o:SetBackdropBorderColor() end
    function o:SetUserPlaced() end
    function o:SetDontSavePosition() end
    if parent and parent._kids then table.insert(parent._kids, o) end
    -- Other methods the addons call: no-ops returning nil.
    for _, m in ipairs(S.NOOPS) do
        if o[m] == nil then o[m] = function() return nil end end
    end
    return o
end
S.newObj = newObj

function S.install()
    _G.CreateFrame = function(t, name, parent)
        local f = newObj(t, name, parent)
        if t ~= "Texture" and t ~= "FontString" then f._shown = true end
        S.frames[#S.frames + 1] = f
        if name then _G[name] = f end
        return f
    end
    _G.UIParent = newObj("Frame", "UIParent")
    UIParent._w, UIParent._h, UIParent._left, UIParent._top = 2560, 1440, 0, 1440
    _G.Minimap = newObj("Frame", "Minimap")
    Minimap._w, Minimap._h, Minimap._left, Minimap._top = 200, 200, 2340, 1420
    _G.MinimapCluster = newObj("Frame", "MinimapCluster")
    _G.C_Timer = {
        After = function(_, fn) table.insert(S.timers, fn) end,
        NewTicker = function(_, fn)
            local tk = { fn = fn }
            table.insert(S.tickers, tk)
            return { Cancel = function() tk.dead = true end }
        end,
    }
    _G.InCombatLockdown = function() return S.combat end
    _G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) table.insert(S.chat, m) end }
    _G.print = function(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end table.insert(S.chat, table.concat(t, " ")) end
    _G.SlashCmdList = _G.SlashCmdList or {}
    _G.strtrim = function(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
    _G.time = os.time
    _G.GetTime = function() return S.now end
    _G.UISpecialFrames = {}
    _G.GameFontNormal, _G.GameFontHighlight, _G.ChatFontNormal = {}, {}, {}
end

function S.runTimers()
    for _ = 1, 10 do
        local due = S.timers
        S.timers = {}
        if #due == 0 then break end
        for _, fn in ipairs(due) do fn() end
    end
end

function S.tick()
    local keep = {}
    for _, tk in ipairs(S.tickers) do
        if not tk.dead then tk.fn(); if not tk.dead then keep[#keep + 1] = tk end end
    end
    S.tickers = keep
end

function S.fire(event, ...)
    for _, f in ipairs(S.frames) do
        if f._events[event] and f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
    end
end

S.passed, S.failed = 0, 0
function S.ok(cond, name)
    if cond then S.passed = S.passed + 1; io.write("PASS ", name, "\n")
    else S.failed = S.failed + 1; io.write("FAIL ", name, "\n") end
end
function S.finish(tag)
    io.write(string.format("RESULT passed=%d failed=%d\n", S.passed, S.failed))
    if S.failed > 0 then os.exit(1) end
    io.write("OK ", tag, "\n")
end
return S
