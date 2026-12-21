-- A strict fake of the widget layer, enough to lay out and render the Free Auction pages in plain Lua.
-- Frames keep their anchors, sizes and shown state; rectangles are computed from them, so a test can
-- check where a row really is and whether it is inside the auction house panel.
-- Any widget method that is not implemented here raises an error ("unsupported"), so an unknown call
-- fails the test instead of passing silently.

UI_SCREEN_W, UI_SCREEN_H = 1024, 768

-- WoW helpers that the libraries call (Lua 5.1 functions under their game names)
strmatch = string.match
strfind = string.find
strsub = string.sub
strlower = string.lower
strupper = string.upper
strlen = string.len
strrep = string.rep
strsplit = function(sep, s)
    local out, pos = {}, 1
    while true do
        local a, b = string.find(s, sep, pos, true)
        if not a then out[#out + 1] = s:sub(pos); break end
        out[#out + 1] = s:sub(pos, a - 1)
        pos = b + 1
    end
    return table.unpack(out)
end
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
unpack = unpack or table.unpack
floor = math.floor
GetTime = function() return 0 end
GetLocale = function() return "enUS" end
GetBuildInfo = function() return "1.60.1", "1601", "date", 16001 end
WOW_PROJECT_ID = 2
WOW_PROJECT_MAINLINE = 1
WOW_PROJECT_CAMELOT = 2
NUM_BAG_SLOTS = 0
UISpecialFrames = {}
ColorPickerFrame = {}
GameTooltip = { SetOwner = function() end, AddLine = function() end, Show = function() end, Hide = function() end }

local Widget = {}
-- Methods come from Widget.methods only. A method the fake does not implement is nil, so calling it
-- fails with "attempt to call a nil value (method 'X')": the test stops at the unsupported call.
-- Data fields (children, text, the addon's own fields) read as nil until they are set.
Widget.__index = function(obj, key) return Widget.methods[key] end

local ANCHOR = {
    TOPLEFT = { 0, 1 }, TOP = { 0.5, 1 }, TOPRIGHT = { 1, 1 },
    LEFT = { 0, 0.5 }, CENTER = { 0.5, 0.5 }, RIGHT = { 1, 0.5 },
    BOTTOMLEFT = { 0, 0 }, BOTTOM = { 0.5, 0 }, BOTTOMRIGHT = { 1, 0 },
}

-- rectangle of a frame: { l, r, t, b } in screen units (y grows upwards)
-- A point gives an edge when its anchor is on that edge: TOPLEFT gives left and top, BOTTOMRIGHT right
-- and bottom. A frame with only one edge in one direction takes its size (w or h) for the other edge.
local function Rect(f)
    if f.isUI then return { l = 0, r = UI_SCREEN_W, t = UI_SCREEN_H, b = 0 } end
    if f.cachedRect then return f.cachedRect end
    local parentRect = f.parent and Rect(f.parent) or { l = 0, r = UI_SCREEN_W, t = UI_SCREEN_H, b = 0 }
    local w, h = f.w, f.h
    local l, r, t, b
    for _, p in ipairs(f.points) do
        local rel = p.rel and Rect(p.rel) or parentRect
        local a = ANCHOR[p.relPoint or p.point]       -- point on the relative frame
        local own = ANCHOR[p.point]                   -- point on this frame
        local px = rel.l + (rel.r - rel.l) * a[1] + (p.x or 0)
        local py = rel.b + (rel.t - rel.b) * a[2] + (p.y or 0)
        if own[1] == 0 then l = px elseif own[1] == 1 then r = px end
        if own[2] == 0 then b = py elseif own[2] == 1 then t = py end
        if own[1] == 0.5 and not l then l = px - (w or 0) / 2 end
        if own[2] == 0.5 and not b then b = py - (h or 0) / 2 end
    end
    if not l and r then l = r - (w or 0) end
    if not r and l then r = l + (w or 0) end
    if not b and t then b = t - (h or 0) end
    if not t and b then t = b + (h or 0) end
    if not l then l = parentRect.l; r = l + (w or 0) end
    if not b then t = parentRect.t; b = t - (h or 0) end
    r = r or (l + (w or 0)); t = t or (b + (h or 0))
    local res = { l = l, r = r, t = t, b = b }
    f.cachedRect = res
    return res
end

local function Visible(f)
    while f do
        if f.isUI then return true end
        if not f.shown then return false end
        f = f.parent
    end
    return true
end

Widget.methods = {}
local M = Widget.methods

function M:SetPoint(point, a, b, c, d)
    local p = { point = point }
    if type(a) == "table" then
        p.rel = a
        p.relPoint = type(b) == "string" and b or point
        p.x, p.y = (type(b) == "string" and c or b) or 0, (type(b) == "string" and d or c) or 0
    elseif type(a) == "string" then
        p.relPoint = point
        p.x, p.y = a, b
    else
        p.x, p.y = a or 0, b or 0
    end
    table.insert(self.points, p)
    self.cachedRect = nil
end
function M:ClearAllPoints() self.points = {}; self.cachedRect = nil end
function M:SetAllPoints(rel)
    self:ClearAllPoints()
    self:SetPoint("TOPLEFT", rel, "TOPLEFT", 0, 0)
    self:SetPoint("BOTTOMRIGHT", rel, "BOTTOMRIGHT", 0, 0)
end
function M:GetNumPoints() return #self.points end
function M:GetPoint(i)
    local p = self.points[i or 1]
    if not p then return nil end
    return p.point, p.rel, p.relPoint, p.x, p.y
end
function M:SetSize(w, h) self.w, self.h = w, h; self.cachedRect = nil end
function M:SetWidth(w) self.w = w; self.cachedRect = nil end
function M:SetHeight(h) self.h = h; self.cachedRect = nil end
function M:GetWidth() local r = Rect(self); return r.r - r.l end
function M:GetHeight() local r = Rect(self); return r.t - r.b end
function M:GetLeft() return Rect(self).l end
function M:GetTop() return Rect(self).t end
-- Show and Hide fire OnShow / OnHide when the state changes, as the game does
function M:Show()
    if self.shown then return end
    self.shown = true
    if self.scripts and self.scripts.OnShow then self.scripts.OnShow(self) end
end
function M:Hide()
    if not self.shown then return end
    self.shown = false
    if self.scripts and self.scripts.OnHide then self.scripts.OnHide(self) end
end
function M:SetShown(v) if v then self:Show() else self:Hide() end end
function M:IsShown() return self.shown == true end
function M:IsVisible() return Visible(self) end
function M:SetAlpha(a) self.alpha = a end
function M:GetAlpha() return self.alpha or 1 end
function M:SetParent(p) self.parent = p; self.cachedRect = nil end
function M:GetParent() return self.parent end
function M:SetFrameStrata(s) self.strata = s end
function M:SetFrameLevel(l) self.level = l end
function M:GetFrameLevel() return self.level or 0 end
function M:SetClipsChildren(v) self.clips = v end
function M:EnableMouse(v) self.mouse = v end
function M:EnableMouseWheel(v) self.wheel = v end
function M:SetScript(name, fn) self.scripts = self.scripts or {}; self.scripts[name] = fn end
function M:HookScript(name, fn) self:SetScript(name, fn) end
function M:RegisterEvent(ev) self.events = self.events or {}; self.events[ev] = true end
function M:UnregisterEvent(ev) if self.events then self.events[ev] = nil end end
function M:SetText(t) self.text = t and tostring(t) or "" end
function M:GetText() return self.text or "" end
function M:SetFont(path, size, flags) self.font = { path, size, flags } end
function M:SetJustifyH(j) self.justifyH = j end
function M:SetJustifyV(j) self.justifyV = j end
function M:SetWordWrap(v) self.wordWrap = v end
function M:SetTextColor(...) self.color = { ... } end
function M:SetVertexColor(...) self.vcolor = { ... } end
function M:SetTexture(t) self.texture = t end
function M:SetColorTexture(...) self.color = { ... } end
function M:SetTexCoord(...) self.texcoord = { ... } end
function M:SetRotation(r) self.rotation = r end
function M:SetAtlas(a) self.atlas = a end
function M:SetBlendMode(b) self.blend = b end
function M:SetDrawLayer(l) self.layer = l end
function M:SetSnapToPixelGrid(v) self.snap = v end
function M:SetNonSpaceWrap(v) self.nonspace = v end
function M:SetMaxLetters(n) self.maxLetters = n end
function M:SetAutoFocus(v) self.autoFocus = v end
function M:SetMultiLine(v) self.multiLine = v end
function M:SetTextInsets(...) self.insets = { ... } end
function M:SetNumeric(v) self.numeric = v end
function M:SetCursorPosition(n) self.cursor = n end
function M:HasFocus() return self.focus == true end
function M:SetFocus() self.focus = true end
function M:ClearFocus() self.focus = false end
function M:SetEnabled(v) self.enabled = v and true or false end
function M:IsEnabled() return self.enabled ~= false end
function M:Enable() self.enabled = true end
function M:Disable() self.enabled = false end
function M:SetChecked(v) self.checked = v and true or false end
function M:GetChecked() return self.checked == true end
function M:SetValue(v) self.value = v end
function M:GetValue() return self.value or 0 end
function M:SetMinMaxValues(a, b) self.minv, self.maxv = a, b end
function M:SetValueStep(v) self.step = v end
function M:SetObeyStepOnDrag(v) self.obey = v end
function M:SetOrientation(o) self.orientation = o end
function M:SetThumbTexture(t) self.thumb = t end
function M:SetScrollChild(c) self.scrollChild = c end
function M:SetVerticalScroll(v) self.vscroll = v end
function M:GetVerticalScroll() return self.vscroll or 0 end
function M:GetVerticalScrollRange() return 0 end
function M:SetHorizontalScroll(v) self.hscroll = v end
function M:GetStringWidth() return #(self.text or "") * 7 end
function M:GetStringHeight() return 14 end
function M:SetNormalTexture(t) self.normal = t end
function M:SetHighlightTexture(t) self.highlight = t end
function M:SetPushedTexture(t) self.pushed = t end
function M:SetDisabledTexture(t) self.disabledTex = t end
function M:GetNormalTexture() return self.normal end
function M:SetFontString(fs) self.fontString = fs end
function M:GetFontString() return self.fontString end
function M:SetBackdrop(b) self.backdrop = b end
function M:SetBackdropColor(...) self.bdcolor = { ... } end
function M:SetBackdropBorderColor(...) self.bdborder = { ... } end
function M:SetNormalFontObject(f) self.fontobj = f end
function M:SetHighlightFontObject(f) self.hlfontobj = f end
function M:SetFontObject(f) self.fontobj = f end
function M:SetIgnoreParentScale(v) self.ignoreScale = v end
function M:SetScale(s) self.scale = s end
function M:GetScale() return self.scale or 1 end
function M:SetFocusable(v) self.focusable = v end
function M:SetOwner(o, a) self.owner = o end
function M:AddLine(t) self.lines = self.lines or {}; table.insert(self.lines, t) end
function M:SetCursor(c) self.cursor2 = c end
function M:SetMovable(v) self.movable = v end
function M:RegisterForDrag(...) self.drag = { ... } end
function M:RegisterForClicks(...) self.clicks = { ... } end
function M:SetHyperlinksEnabled(v) self.links = v end
function M:GetRegions() return end
function M:StartMoving() end
function M:StopMovingOrSizing() end
function M:SetToplevel(v) self.toplevel = v end
function M:SetResizable(v) self.resizable = v end
function M:SetClampedToScreen(v) self.clamped = v end
function M:SetUserPlaced(v) self.userPlaced = v end
function M:SetHitRectInsets(...) self.hit = { ... } end
function M:GetLeft() return Rect(self).l end
function M:GetRight() return Rect(self).r end
function M:GetBottom() return Rect(self).b end
function M:GetTop() return Rect(self).t end
function M:GetChildren() return unpack(self.children or {}) end
function M:GetRegions() return unpack(self.regions or {}) end
function M:GetName() return self.name end
function M:GetObjectType() return self.kind end
function M:IsObjectType(t) return self.kind == t end
function M:SetHitRectInsets(...) self.hit = { ... } end
function M:CreateTexture(name, layer)
    local t = setmetatable({ kind = "Texture", parent = self, points = {}, shown = true, layer = layer }, Widget)
    self.regions = self.regions or {}
    table.insert(self.regions, t)
    return t
end
function M:CreateFontString(name, layer, template)
    local fs = setmetatable({ kind = "FontString", parent = self, points = {}, shown = true, text = "", layer = layer }, Widget)
    self.regions = self.regions or {}
    table.insert(self.regions, fs)
    return fs
end

-- Frame factory: the names used by the addon and by LibFreeUI.
local function NewFrame(kind, name, parent)
    local f = setmetatable({ kind = kind, name = name, parent = parent, points = {}, shown = true, scripts = {}, events = {} }, Widget)
    if parent then
        parent.children = parent.children or {}
        table.insert(parent.children, f)
    end
    return f
end
CreateFrame = function(kind, name, parent, template)
    if kind ~= "Frame" and kind ~= "Button" and kind ~= "EditBox" and kind ~= "ScrollFrame" and kind ~= "Slider" and kind ~= "CheckButton" then
        error("fake UI: unsupported frame type " .. tostring(kind), 2)
    end
    local f = NewFrame(kind, name, parent)
    if name then _G[name] = f end
    -- frames also take part in the event delivery of tests/fake_client.lua (FAKE.fire)
    if FAKE and FAKE.frames then table.insert(FAKE.frames, f) end
    return f
end

UIParent = NewFrame("Frame", "UIParent", nil)
UIParent.isUI = true
UIParent.w, UIParent.h = UI_SCREEN_W, UI_SCREEN_H

-- the auction house frame: 1000 x 700, at the centre of the screen
AuctionHouseFrame = NewFrame("Frame", "AuctionHouseFrame", UIParent)
AuctionHouseFrame:SetSize(1000, 700)
AuctionHouseFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)

function M:GetFont() local f = self.font or {}; return f[1] or "Fonts\\FRIZQT__.TTF", f[2] or 12, f[3] end
function M:GetTextColor() return unpack(self.color or { 1, 1, 1, 1 }) end
function M:SetDontSavePosition(v) self.dontSave = v end
function M:GetAttribute(k) return self.attrs and self.attrs[k] end
function M:SetAttribute(k, v) self.attrs = self.attrs or {}; self.attrs[k] = v end
function M:GetCenter() local r = Rect(self); return (r.l + r.r) / 2, (r.t + r.b) / 2 end

function M:GetThumbTexture() self.thumbTex = self.thumbTex or self:CreateTexture(); return self.thumbTex end
function M:GetMinMaxValues() return self.minv or 0, self.maxv or 0 end
function M:SetStatusBarTexture(t) self.sbTex = t end
function M:SetStatusBarColor(...) self.sbColor = { ... } end
function M:GetStatusBarTexture() return self.sbTex end
function M:SetMinMaxValues_(a, b) self.minv, self.maxv = a, b end
function M:SetCheckedTexture(t) self.checkedTex = t end
function M:GetCheckedTexture() return self.checkedTex end
function M:SetDisabledFontObject(f) self.disabledFont = f end
function M:SetCenter(...) end
function M:SetFontObjectTemplate(...) end
function M:SetTextureSliceMargins(...) end
function M:SetTextureSliceMode(...) end
function M:SetGradient(...) self.gradient = { ... } end
function M:SetVertexColor_(...) end

-- helpers for tests
FAKEUI = {}
function FAKEUI.Rect(f) return Rect(f) end
function FAKEUI.Visible(f) return Visible(f) end
-- true when the frame is shown and lies inside the clip panel
function FAKEUI.InPanel(f, panel)
    if not Visible(f) then return false end
    local r, p = Rect(f), Rect(panel)
    return r.l >= p.l - 0.5 and r.r <= p.r + 0.5 and r.b >= p.b - 0.5 and r.t <= p.t + 0.5
end
