--[[ LibSummaryPanel-1.0
     Small shared helper for Matt's addons. Four things:

       lib.SavePosition(frame, tbl)                         persist frame anchor into tbl
       lib.RestorePosition(frame, tbl, point, x, y)         re-apply it (or the default)
       lib.ResetPosition(frame, tbl, point, x, y)           forget it and go back to the default
       lib.MakeMovable(frame, tbl, point, x, y, canMove)    drag-to-move + auto save/restore

       lib:NewPanel(opts)          compact movable summary / settings window driven by a builder
       lib:NewHub(opts)            one window holding every panel, a tab each (see below)
       lib:NewMinimapButton(...)   LibDataBroker launcher + LibDBIcon minimap button

     `tbl` may be a table or a function returning one, so a frame can be built
     before its SavedVariables table exists.

     Panel entries (returned by opts.build each refresh):
       { header = "Roster", value = "12 units" }               section heading in the accent colour
       { label = "Enabled", value = "on" }                     key / value row
       { text = "grey free text" }                             muted single line
       { gap = 6 }                                              vertical spacer
       { label = "Enabled", toggle = bool, onToggle = fn(v) }  switch; click the row or the switch
       { label = "Lines", number = n, min=, max=, step=, format = fn(n),
         onChange = fn(v) }                                     - n + stepper (shift = 5x step)
       { label = "Method", choice = "macro", options = {"macro","spell"},
         onChange = fn(v) }                                     box with a menu (right-click steps back)
       { label = "Add item", input = "", width = 110, onEnter = fn(text) }
                                                                edit box; Enter commits; shift-click
                                                                item links insert into it
     Any row may carry onClick = fn(entry, panel, mouseButton), tip = "tooltip text", and
     confirm = true (the first click arms a 5s "click again to confirm" state).
     tipItem = itemID shows that item's game tooltip on hover instead (with tip's lines under it).

     Tables (MINOR 7): a grid spec shared by a heading row and its data rows.
       grid = { cols = { { title = "Item", flex = true },
                         { title = "Sold/day", w = 60, align = "RIGHT", key = "sold", tip = "..." }, ... },
                sort = "sold", desc = true, onSort = fn(key, grid) }
       { grid = grid, heading = true }        column titles; a title with a key is a button that
                                              calls onSort(key, grid) (the caller sorts, flips desc);
                                              the sorted column is in the accent colour, with an arrow
       { grid = grid, cells = { "a", "b" } }  a row, one string per column (a column's w is pixels,
                                              flex columns share what's left); stripe = true shades it
     A panel holding a table never splits into newspaper columns: tables take the full width.
     opts.buttons entries take the same text / onClick / tip / confirm fields.
     opts.color is the panel's accent; opts.icon and opts.notes override the icon and the
     one-line description, which otherwise come from the calling addon's TOC.

     The look: flat dark surfaces drawn from plain textures with 1px borders, a switch for
     toggles, a slim scrollbar, a short fade on open. Text uses Expressway when another
     addon has registered it with LibSharedMedia (EllesmereUI and FojjiCore do), else the
     game's Arial Narrow; other alphabets keep the game's own fonts.

     Columns: when a panel is wide enough (in the combined window), its sections flow into
     newspaper columns, top to bottom then the next column. How many depends on how wide
     its rows need to be (measured from their text), so short settings rows get two or
     three columns while long list rows only split when they still fit. A section stays in
     one column when that balances well; a very long one carries on into the next.
     opts.columns caps the count (1 = never split). Scrolling is by pixel, clipped.

     The combined window (lib:NewHub; Satchel makes the one there is):
       opts.name    global frame name          opts.title / opts.color / opts.icon   its brand
       opts.subtitle  a line under the title   opts.section   label over the tabs
       opts.reload  true for a Reload UI button in the sidebar
       opts.db      table (or function returning one); keeps .pos, .tab (last panel), .scale
                    and .size ({ w, h }: drag the bottom-right corner to resize it)
       opts.route   bool or function: true makes panel:Show() / :Toggle() open that panel
                    here, on its tab, rather than on its own (default true)
       opts.first   panel names to list first; the rest follow alphabetically by title
     Every panel with a name has a tab, unless its opts say hub = false. The tab shows
     the panel's own frame, docked: its rows, buttons, refresh and scripts run as they
     do on their own. Closing the window (or the panel) puts the frame back as it was.
     Without a combined window, panels behave as they always have.
]]
local MAJOR, MINOR = "LibSummaryPanel-1.0", 7
assert(LibStub, MAJOR .. " requires LibStub")
local lib = LibStub:NewLibrary(MAJOR, MINOR)
if not lib then return end

local BD_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
local PAD = 12
local TITLE_H, DOCK_H, FOOT_H = 34, 62, 44
local ROW_H, CTRL_H, INPUT_H, HEADER_H = 19, 23, 25, 30
local SIDE_W, NAV_H, NAV_TOP, SIDE_FOOT = 184, 28, 92, 74
local HUB_W, HUB_H, HUB_MIN_W = 1060, 640, 560      -- the combined window's default and smallest size
local GUT, MIN_COL, MAX_COLS = 26, 250, 3            -- columns: gutter, narrowest, most
local CONFIRM_SECS = 5
local FONT_FALLBACK = "Fonts\\ARIALN.TTF"

-- warm charcoal surfaces, three text tiers
local C = {
	bg = { 0.071, 0.067, 0.063, 0.97 },
	side = { 0.050, 0.047, 0.045, 1 },
	foot = { 0.056, 0.053, 0.050, 1 },
	field = { 0.032, 0.030, 0.028, 0.92 },
	raise = { 1, 1, 1, 0.045 },
	hover = { 1, 1, 1, 0.085 },
	line = { 1, 1, 1, 0.075 },
	edge = { 1, 1, 1, 0.12 },
	text = { 0.90, 0.90, 0.91 },
	text2 = { 0.63, 0.63, 0.66 },
	text3 = { 0.43, 0.43, 0.46 },
	white = { 1, 1, 1 },
	danger = { 0.95, 0.36, 0.33 },
	gold = "d8a05a",
}
lib.colors = C

-- every panel NewPanel has made, and every 1px border (kept across library upgrades)
lib.panels = lib.panels or {}
lib.borders = lib.borders or setmetatable({}, { __mode = "k" })
lib.fonts = lib.fonts or {}

local function Resolve(t)
	if type(t) == "function" then return t() end
	return t
end

local function Plain(s)
	return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function RGB(hex)
	if type(hex) ~= "string" or not hex:match("^%x%x%x%x%x%x$") then hex = C.gold end
	return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
end

-- ---------------------------------------------------------------------------
-- Position persistence
-- ---------------------------------------------------------------------------
function lib.SavePosition(frame, tbl)
	tbl = Resolve(tbl)
	if not tbl then return end
	local point, _, relPoint, x, y = frame:GetPoint(1)
	if not point then return end
	tbl.point, tbl.relPoint, tbl.x, tbl.y = point, relPoint, x, y
end

function lib.RestorePosition(frame, tbl, defPoint, defX, defY)
	tbl = Resolve(tbl)
	frame:ClearAllPoints()
	if tbl and tbl.point then
		frame:SetPoint(tbl.point, UIParent, tbl.relPoint or tbl.point, tbl.x or 0, tbl.y or 0)
	else
		defPoint = defPoint or "CENTER"
		frame:SetPoint(defPoint, UIParent, defPoint, defX or 0, defY or 0)
	end
end

function lib.ResetPosition(frame, tbl, defPoint, defX, defY)
	tbl = Resolve(tbl)
	if tbl then tbl.point, tbl.relPoint, tbl.x, tbl.y = nil, nil, nil, nil end
	lib.RestorePosition(frame, nil, defPoint, defX, defY)
end

function lib.MakeMovable(frame, tbl, defPoint, defX, defY, canMove)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self)
		if canMove == nil or canMove() then self:StartMoving() end
	end)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		lib.SavePosition(self, tbl)
	end)
	lib.RestorePosition(frame, tbl, defPoint, defX, defY)
end

-- Shift-clicking an item link normally only feeds chat edit boxes. Route it to
-- a focused panel input as well (only when no chat edit box is active, so the
-- link is never inserted twice).
if not lib.insertHooked and type(ChatEdit_InsertLink) == "function" then
	lib.insertHooked = true
	hooksecurefunc("ChatEdit_InsertLink", function(text)
		if not text or text == "" then return end
		if ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow() then return end
		local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
		if focus and focus.__lspInput and focus.Insert then focus:Insert(text) end
	end)
end

-- ---------------------------------------------------------------------------
-- Drawing kit: fonts, flat fills, 1px borders, gradients, lines, fades
-- ---------------------------------------------------------------------------
local SIZES = { Title = 14, Big = 20, Row = 12, Small = 10.5, Button = 11.5, Nav = 12.5 }
local TEMPLATE = { Title = "GameFontNormal", Big = "GameFontNormalLarge", Row = "GameFontHighlightSmall",
	Small = "GameFontHighlightSmall", Button = "GameFontHighlightSmall", Nav = "GameFontHighlight" }
local ALPHABETS = { "roman", "korean", "simplifiedchinese", "traditionalchinese", "russian" }

local function FaceFile()
	local LSM = LibStub("LibSharedMedia-3.0", true)
	local path = LSM and LSM.Fetch and LSM:Fetch("font", "Expressway", true)
	return type(path) == "string" and path or FONT_FALLBACK
end

-- One font object per style, made on first use (after every addon has registered its
-- media): a family with our face for Latin text and the game's fonts for the rest.
local function Font(style)
	local fo = lib.fonts[style]
	if fo ~= nil then return fo or nil end
	local size, name = SIZES[style], "LibSummaryPanel" .. style .. "Font"
	fo = _G[name]
	if not fo then
		local face = FaceFile()
		local base = GameFontHighlightSmall
		if CreateFontFamily and base and base.GetFontObjectForAlphabet then
			local members = {}
			for _, a in ipairs(ALPHABETS) do
				local file = face
				if a ~= "roman" then
					local ok, obj = pcall(base.GetFontObjectForAlphabet, base, a)
					file = ok and obj and obj.GetFont and obj:GetFont() or nil
				end
				if file then members[#members + 1] = { alphabet = a, file = file, height = size, flags = "" } end
			end
			local ok, fam = pcall(CreateFontFamily, name, members)
			if ok and fam then fo = fam end
		end
		if not fo and CreateFont then
			fo = CreateFont(name)
			if fo:SetFont(face, size, "") == false then fo:SetFont(FONT_FALLBACK, size, "") end
		end
		if fo then
			fo:SetShadowColor(0, 0, 0, 0.75)
			fo:SetShadowOffset(1, -1)
		end
	end
	lib.fonts[style] = fo or false
	return fo
end

local function Text(parent, style, color, layer)
	local fo = Font(style)
	local fs = parent:CreateFontString(nil, layer or "OVERLAY", (not fo) and TEMPLATE[style] or nil)
	if fo then fs:SetFontObject(fo) end
	color = color or C.text
	fs:SetTextColor(color[1], color[2], color[3], color[4] or 1)
	fs.style = style
	return fs
end

local function SetStyle(fs, style)
	if fs.style == style then return end
	local fo = Font(style)
	if fo then fs:SetFontObject(fo) end
	fs.style = style
end

local function NoSnap(t)
	if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) end
	if t.SetTexelSnappingBias then t:SetTexelSnappingBias(0) end
end

local function Fill(parent, c, layer, sub)
	local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
	t:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
	return t
end

local function Paint(t, c, a)
	t:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1)
end

-- one real pixel, whatever the UI scale
local function PixelSize(region)
	if PixelUtil and PixelUtil.GetNearestPixelSize and region.GetEffectiveScale then
		local ok, px = pcall(PixelUtil.GetNearestPixelSize, 1, region:GetEffectiveScale(), 1)
		if ok and type(px) == "number" and px > 0 then return px end
	end
	return 1
end

-- A 1px border: four edge textures. `out` > 0 draws it that far outside the frame.
local Edge = {}
Edge.__index = Edge
function Edge:Snap()
	local px = PixelSize(self.owner)
	self[1]:SetHeight(px); self[2]:SetHeight(px); self[3]:SetWidth(px); self[4]:SetWidth(px)
end
function Edge:SetColor(r, g, b, a) for i = 1, 4 do self[i]:SetColorTexture(r, g, b, a or 1) end end
function Edge:SetShown(v) for i = 1, 4 do if v then self[i]:Show() else self[i]:Hide() end end end

local function Border(f, c, layer, out)
	out = out or 0
	local e = setmetatable({ owner = f }, Edge)
	local spots = {
		{ "TOPLEFT", -out, out, "TOPRIGHT", out, out },
		{ "BOTTOMLEFT", -out, -out, "BOTTOMRIGHT", out, -out },
		{ "TOPLEFT", -out, out, "BOTTOMLEFT", -out, -out },
		{ "TOPRIGHT", out, out, "BOTTOMRIGHT", out, -out },
	}
	for i, s in ipairs(spots) do
		local t = f:CreateTexture(nil, layer or "BORDER", nil, 7)
		t:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
		NoSnap(t)
		t:SetPoint(s[1], s[2], s[3])
		t:SetPoint(s[4], s[5], s[6])
		e[i] = t
	end
	e:Snap()
	lib.borders[e] = true
	return e
end

local function SnapAll()
	for e in pairs(lib.borders) do if e.Snap then e:Snap() end end
end
if not lib.scaleWatch and CreateFrame then
	lib.scaleWatch = CreateFrame("Frame")
	for _, ev in ipairs({ "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" }) do pcall(lib.scaleWatch.RegisterEvent, lib.scaleWatch, ev) end
end
if lib.scaleWatch then
	lib.scaleWatch:SetScript("OnEvent", function()
		if C_Timer and C_Timer.After then C_Timer.After(0.1, SnapAll) else SnapAll() end
	end)
end

-- r,g,b fading from alpha a1 to a2 (left to right, or bottom to top)
local function Gradient(t, orient, r, g, b, a1, a2)
	t:SetColorTexture(1, 1, 1, 1)
	if CreateColor and t.SetGradient
		and pcall(t.SetGradient, t, orient, CreateColor(r, g, b, a1), CreateColor(r, g, b, a2)) then
		return
	end
	if t.SetGradientAlpha and pcall(t.SetGradientAlpha, t, orient, r, g, b, a1, r, g, b, a2) then return end
	t:SetColorTexture(r, g, b, (a1 + a2) / 2)
end

-- a straight line between two points measured from the centre of `parent`
local function Line(parent, c, thick, x1, y1, x2, y2)
	if not parent.CreateLine then return nil end
	local l = parent:CreateLine(nil, "OVERLAY")
	l:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
	if l.SetThickness then l:SetThickness(thick or 1.5) end
	l:SetStartPoint("CENTER", parent, x1, y1)
	l:SetEndPoint("CENTER", parent, x2, y2)
	return l
end

local function Fader(f, secs)
	if not f.CreateAnimationGroup then return end
	local ag = f:CreateAnimationGroup()
	local a = ag:CreateAnimation("Alpha")
	a:SetFromAlpha(0)
	a:SetToAlpha(1)
	a:SetDuration(secs or 0.12)
	if a.SetSmoothing then a:SetSmoothing("OUT") end
	f.fadeIn = ag
end

local function FadeIn(f)
	if f.fadeIn then f.fadeIn:Stop(); f.fadeIn:Play() end
end

local function TrimIcon(t)
	t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
end

-- move a Border so it frames `region` (a texture inside the border's frame)
local function FrameRegion(e, region)
	for i = 1, 4 do e[i]:ClearAllPoints() end
	e[1]:SetPoint("TOPLEFT", region, "TOPLEFT", -1, 1); e[1]:SetPoint("TOPRIGHT", region, "TOPRIGHT", 1, 1)
	e[2]:SetPoint("BOTTOMLEFT", region, "BOTTOMLEFT", -1, -1); e[2]:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", 1, -1)
	e[3]:SetPoint("TOPLEFT", region, "TOPLEFT", -1, 1); e[3]:SetPoint("BOTTOMLEFT", region, "BOTTOMLEFT", -1, -1)
	e[4]:SetPoint("TOPRIGHT", region, "TOPRIGHT", 1, 1); e[4]:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", 1, -1)
end

-- the flat X used to close panels and the combined window
local function CloseButton(parent, onClick)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(22, 22)
	b.bg = Fill(b, C.danger, "BACKGROUND")
	b.bg:SetAllPoints()
	b.bg:SetAlpha(0)
	b.edge = Border(b, C.danger)
	b.edge:SetColor(C.danger[1], C.danger[2], C.danger[3], 0)
	b.x1 = Line(b, C.text2, 1.5, -4.5, -4.5, 4.5, 4.5)
	b.x2 = Line(b, C.text2, 1.5, -4.5, 4.5, 4.5, -4.5)
	if not b.x1 then
		b.txt = Text(b, "Row", C.text2)
		b.txt:SetPoint("CENTER", 0, 0)
		b.txt:SetText("x")
	end
	local function paint(on)
		b.bg:SetAlpha(on and 0.2 or 0)
		b.edge:SetColor(C.danger[1], C.danger[2], C.danger[3], on and 0.6 or 0)
		local c = on and { 1, 0.62, 0.58 } or C.text2
		if b.x1 then
			b.x1:SetColorTexture(c[1], c[2], c[3], 1)
			b.x2:SetColorTexture(c[1], c[2], c[3], 1)
		elseif b.txt then
			b.txt:SetTextColor(c[1], c[2], c[3])
		end
	end
	b:SetScript("OnEnter", function() paint(true) end)
	b:SetScript("OnLeave", function() paint(false) end)
	b:SetScript("OnClick", onClick)
	return b
end

-- a flat button: faint fill, 1px edge that takes the accent on hover
local function FlatButton(parent, w, h, accent, style)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b.bg = Fill(b, C.raise, "BACKGROUND")
	b.bg:SetAllPoints()
	b.edge = Border(b, C.edge)
	b.label = Text(b, style or "Button", C.text)
	b.label:SetPoint("CENTER", 0, 0)
	if b.SetFontString then b:SetFontString(b.label) end
	b.accent = accent
	function b:Paint()
		Paint(self.bg, self.over and C.hover or C.raise)
		if self.over then
			local r, g, bb = self.accent()
			self.edge:SetColor(r, g, bb, 0.9)
		else
			self.edge:SetColor(C.edge[1], C.edge[2], C.edge[3], C.edge[4])
		end
		local c = self.over and C.white or C.text
		self.label:SetTextColor(c[1], c[2], c[3])
	end
	b:SetScript("OnMouseDown", function(self) self.label:SetPoint("CENTER", 0, -1) end)
	b:SetScript("OnMouseUp", function(self) self.label:SetPoint("CENTER", 0, 0) end)
	b:Paint()
	return b
end

local function Hover(b, on)
	b.over = on
	if b.Paint then b:Paint() end
end

-- ---------------------------------------------------------------------------
-- Which addon made a panel (for its icon and one-line notes): the first
-- AddOns\<name>\ in the call stack that isn't this library.
-- ---------------------------------------------------------------------------
local function CallerAddon()
	if not debugstack then return nil end
	local ok, stack = pcall(debugstack, 2, 12, 0)
	if not ok or type(stack) ~= "string" then return nil end
	for line in stack:gmatch("[^\n]+") do
		if not line:find("LibSummaryPanel", 1, true) then
			local name = line:match("[Aa]dd[Oo]ns[\\/]([^\\/]+)[\\/]")
			if name then return name end
		end
	end
end

local Meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata

local function AddonIcon(p)
	if p.opts.icon then return p.opts.icon end
	local a = p.addon
	if not a then return nil end
	local ldb = LibStub("LibDataBroker-1.1", true)
	local obj = ldb and ldb:GetDataObjectByName(a)
	if obj and obj.icon then return obj.icon end
	local ok, icon = pcall(Meta, a, "IconTexture")
	return ok and icon or nil
end

local function AddonNotes(p)
	if p.opts.notes then return p.opts.notes end
	if not (p.addon and Meta) then return nil end
	local ok, notes = pcall(Meta, p.addon, "Notes")
	return ok and notes or nil
end

-- ---------------------------------------------------------------------------
-- Summary panel
-- ---------------------------------------------------------------------------
-- kept on the library so an upgrade gives existing panels the new methods
local Panel = lib.Panel or {}
lib.Panel = Panel
Panel.__index = Panel

local function EntryKind(e)
	if e.cells then return "cells" end
	if e.grid and e.heading then return "gridhead" end
	if e.gap then return "gap" end
	if e.header then return "header" end
	if e.input ~= nil then return "input" end
	if e.toggle ~= nil then return "toggle" end
	if e.number ~= nil then return "number" end
	if e.choice ~= nil then return "choice" end
	return "row"
end

local function EntryHeight(e)
	local k = EntryKind(e)
	if k == "gap" then return e.gap end
	if k == "header" then return HEADER_H end
	if k == "input" then return INPUT_H end
	if k == "toggle" or k == "number" or k == "choice" then return CTRL_H end
	if k == "gridhead" then return ROW_H + 4 end
	return ROW_H
end

local function EntryKey(e)
	return e.key or e.label or e.header or e.text or tostring(e)
end

function Panel:Accent() return RGB(self.opts.color) end

local function MenuFor(p)
	local m = lib.menu
	return m and m:IsShown() and m.panel == p and m or nil
end

function lib:NewPanel(opts)
	local f = CreateFrame("Frame", opts.name, UIParent, BD_TEMPLATE)
	local p = setmetatable({ frame = f, opts = opts, rows = {}, entries = {}, offset = 0, acc = 0,
		addon = opts.addon or CallerAddon(), headerH = TITLE_H }, Panel)
	local accent = function() return p:Accent() end
	f:SetSize(opts.width or 320, 100)
	f:SetFrameStrata(opts.strata or "HIGH")
	f:SetToplevel(true)
	lib.MakeMovable(f, opts.pos, opts.defPoint or "CENTER", opts.defX or 0, opts.defY or 0)
	f:Hide()
	if opts.name then tinsert(UISpecialFrames, opts.name) end

	-- its own chrome (hidden while it sits in the combined window)
	f.chrome = {}
	f.bgTex = Fill(f, C.bg, "BACKGROUND", -8)
	f.bgTex:SetAllPoints()
	f.edge = Border(f, C.edge)
	f.shadow = { Border(f, { 0, 0, 0, 0.45 }, "BACKGROUND", 1), Border(f, { 0, 0, 0, 0.22 }, "BACKGROUND", 2),
		Border(f, { 0, 0, 0, 0.08 }, "BACKGROUND", 3) }
	f.topBar = f:CreateTexture(nil, "ARTWORK")
	f.topBar:SetPoint("TOPLEFT", 1, -1)
	f.topBar:SetPoint("TOPRIGHT", -1, -1)
	f.topBar:SetHeight(2)

	-- header: icon, title, version, notes (docked), close
	f.icon = f:CreateTexture(nil, "ARTWORK")
	TrimIcon(f.icon)
	f.iconEdge = Border(f, C.edge)
	f.iconEdge:SetShown(false)
	f.title = Text(f, "Title")
	f.title:SetJustifyH("LEFT")
	f.title:SetWordWrap(false)
	f.version = Text(f, "Small", C.text3)
	f.version:SetText(opts.version and ("v" .. opts.version) or "")
	f.notes = Text(f, "Small", C.text2)
	f.notes:SetJustifyH("LEFT")
	f.notes:SetWordWrap(false)
	f.close = CloseButton(f, function() p:Hide() end)
	f.close:SetPoint("TOPRIGHT", -6, -6)
	f.headLine = Fill(f, C.line, "ARTWORK")
	f.headLine:SetHeight(1)
	f.headFade = f:CreateTexture(nil, "ARTWORK", nil, 1)
	f.headFade:SetHeight(1)
	f.headFade:SetWidth(200)

	-- rows live in a clipping view, so rows scrolled half out of sight are cut off cleanly
	f.view = CreateFrame("Frame", nil, f)
	if f.view.SetClipsChildren then f.view:SetClipsChildren(true) end
	f.view:SetPoint("TOPLEFT", PAD, -(TITLE_H + 10))
	f.view:SetSize((opts.width or 320) - 2 * PAD, 10)
	f.colLines = {}
	-- measures text for the column layout
	f.measure = Text(f, "Row")
	f.measure:Hide()

	-- the slim scrollbar, and the old "scroll:" text (kept, empty, for anything that looks for it)
	f.track = Fill(f, { 1, 1, 1, 0.05 }, "ARTWORK")
	f.track:SetWidth(2)
	f.thumb = Fill(f, C.text3, "ARTWORK", 1)
	f.thumb:SetWidth(2)
	f.track:Hide()
	f.thumb:Hide()
	f.more = Text(f, "Small", C.text3)
	f.more:Hide()

	p.buttons = {}
	local prev
	for i, spec in ipairs(opts.buttons or {}) do
		local btn = FlatButton(f, spec.width or 86, 24, accent)
		if i == 1 then
			btn:SetPoint("BOTTOMLEFT", PAD, 10)
		else
			btn:SetPoint("LEFT", prev, "RIGHT", 6, 0)
		end
		btn.spec = spec
		btn.key = "button" .. i
		btn:SetText(type(spec.text) == "function" and spec.text() or spec.text)
		btn:SetScript("OnClick", function(self)
			if self.spec.confirm and not p:Confirmed(self.key) then
				p:Refresh()
				return
			end
			if self.spec.onClick then self.spec.onClick(p) end
			p:Refresh()
		end)
		btn:SetScript("OnEnter", function(self)
			Hover(self, true)
			if self.spec.tip then
				GameTooltip:SetOwner(self, "ANCHOR_TOP")
				GameTooltip:SetText(self.spec.tip, 1, 1, 1, 1, true)
				GameTooltip:Show()
			end
		end)
		btn:SetScript("OnLeave", function(self) Hover(self, false); GameTooltip:Hide() end)
		p.buttons[i] = btn
		prev = btn
	end
	p.footerH = (#p.buttons > 0) and FOOT_H or PAD
	if #p.buttons > 0 then
		f.footBg = Fill(f, C.foot, "BACKGROUND", -6)
		f.footBg:SetPoint("BOTTOMLEFT", 1, 1)
		f.footBg:SetPoint("BOTTOMRIGHT", -1, 1)
		f.footBg:SetHeight(FOOT_H - 1)
		f.footLine = Fill(f, C.line, "BORDER")
		f.footLine:SetPoint("BOTTOMLEFT", 1, FOOT_H)
		f.footLine:SetPoint("BOTTOMRIGHT", -1, FOOT_H)
		f.footLine:SetHeight(1)
	end
	f.more:SetPoint("BOTTOMRIGHT", -PAD, p.footerH - 1)
	p:LayoutHeader()
	Fader(f, 0.12)

	f:EnableMouseWheel(true)
	f:SetScript("OnMouseWheel", function(_, delta) p:Scroll(delta) end)
	f:SetScript("OnShow", function()
		p.offset = 0
		SnapAll()
		FadeIn(f)
		p:Refresh()
		if opts.onShow then opts.onShow(p) end
	end)
	f:SetScript("OnHide", function()
		p.confirmKey = nil
		local m = MenuFor(p)
		if m then m:Hide() end
		if opts.onHide then opts.onHide(p) end
	end)
	f:SetScript("OnUpdate", function(_, elapsed)
		p.acc = p.acc + elapsed
		if p.acc >= (opts.interval or 1) then
			p.acc = 0
			p:Refresh()
		end
	end)
	lib.panels[#lib.panels + 1] = p
	if lib.hub and lib.hub.Changed then lib.hub:Changed() end
	return p
end

-- The header: compact on its own (accent title, small icon), larger when docked in
-- the combined window (big title, the addon's icon and its one-line notes).
function Panel:LayoutHeader()
	local f, o = self.frame, self.opts
	local docked = self.dockedIn ~= nil
	local r, g, b = self:Accent()
	local icon = AddonIcon(self)
	self.headerH = docked and DOCK_H or TITLE_H
	f.title:SetText(Plain(o.title or ""))
	for _, t in ipairs({ f.icon, f.title, f.version, f.notes, f.headLine, f.headFade }) do t:ClearAllPoints() end
	if icon then f.icon:SetTexture(icon); TrimIcon(f.icon) end
	if docked then
		f.icon:SetSize(30, 30)
		f.icon:SetPoint("TOPLEFT", PAD + 2, -16)
		SetStyle(f.title, "Big")
		f.title:SetTextColor(1, 1, 1)
		if icon then f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 11, 1) else f.title:SetPoint("TOPLEFT", PAD + 2, -15) end
		f.notes:SetText(AddonNotes(self) or "")
		f.notes:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
		f.notes:SetWidth(math.max(60, (self.dockW or f:GetWidth() or 320) - (icon and 110 or 70)))
		f.notes:Show()
		f.version:SetPoint("TOPRIGHT", -40, -19)
	else
		f.icon:SetSize(16, 16)
		f.icon:SetPoint("TOPLEFT", PAD, -10)
		SetStyle(f.title, "Title")
		f.title:SetTextColor(r, g, b)
		if icon then f.title:SetPoint("LEFT", f.icon, "RIGHT", 7, 0) else f.title:SetPoint("TOPLEFT", PAD, -11) end
		f.notes:Hide()
		f.version:SetPoint("RIGHT", f.close, "LEFT", -6, 0)
	end
	if icon then f.icon:Show() else f.icon:Hide() end
	f.iconEdge:SetShown(docked and icon ~= nil)
	if docked and icon then FrameRegion(f.iconEdge, f.icon) end
	f.headLine:SetPoint("TOPLEFT", PAD, -self.headerH)
	f.headLine:SetPoint("TOPRIGHT", -PAD, -self.headerH)
	f.headFade:SetPoint("TOPLEFT", PAD, -self.headerH)
	Gradient(f.headFade, "HORIZONTAL", r, g, b, 0.9, 0)
	Gradient(f.topBar, "HORIZONTAL", r, g, b, 0.95, 0.25)
	-- its own chrome only when it stands alone
	local alone = not docked
	if alone then f.bgTex:Show(); f.topBar:Show() else f.bgTex:Hide(); f.topBar:Hide() end
	f.edge:SetShown(alone)
	for _, s in ipairs(f.shadow) do s:SetShown(alone) end
	if alone then f.close:Show() else f.close:Hide() end
	for _, btn in ipairs(self.buttons or {}) do btn:Paint() end
end

-- Two-click confirmation. Returns true when `key` was armed less than
-- CONFIRM_SECS ago (and disarms it); otherwise arms it and returns false.
function Panel:Confirmed(key)
	local now = GetTime()
	if self.confirmKey == key and now < (self.confirmUntil or 0) then
		self.confirmKey = nil
		return true
	end
	self.confirmKey, self.confirmUntil = key, now + CONFIRM_SECS
	return false
end

function Panel:IsArmed(key)
	return self.confirmKey == key and GetTime() < (self.confirmUntil or 0)
end

-- ---------------------------------------------------------------------------
-- Row widgets (created lazily per row, shown per entry kind)
-- ---------------------------------------------------------------------------
local function RowTip(row)
	local s = row:GetScript("OnEnter")
	if s then s(row) end
end
local function RowUntip(row)
	local s = row:GetScript("OnLeave")
	if s then s(row) end
end

-- the switch: a square track with a knob that sits right (on) or left (off)
local function EnsureCheck(panel, row)
	if row.check then return row.check end
	local s = CreateFrame("Button", nil, row)
	s:SetSize(30, 16)
	s:SetPoint("RIGHT", -1, 0)
	s.track = Fill(s, C.field, "BACKGROUND")
	s.track:SetAllPoints()
	s.edge = Border(s, C.edge)
	s.knob = s:CreateTexture(nil, "ARTWORK")
	s.knob:SetSize(10, 10)
	s.checked = false
	function s:Paint()
		local r, g, b = panel:Accent()
		self.knob:ClearAllPoints()
		if self.checked then
			Paint(self.track, { r, g, b }, 0.85)
			self.edge:SetColor(r, g, b, 1)
			Paint(self.knob, C.white, 1)
			self.knob:SetPoint("RIGHT", -3, 0)
		else
			Paint(self.track, C.field)
			if self.over then self.edge:SetColor(r, g, b, 0.8) else self.edge:SetColor(C.edge[1], C.edge[2], C.edge[3], 0.22) end
			Paint(self.knob, C.text3, 1)
			self.knob:SetPoint("LEFT", 3, 0)
		end
	end
	function s:SetChecked(v)
		self.checked = v and true or false
		self:Paint()
	end
	function s:GetChecked() return self.checked end
	s:SetScript("OnClick", function()
		-- the entry decides the real state on refresh
		panel:OnRowClick(row, "LeftButton")
	end)
	s:SetScript("OnEnter", function(self) self.over = true; self:Paint(); RowTip(row) end)
	s:SetScript("OnLeave", function(self) self.over = false; self:Paint(); RowUntip(row) end)
	s:Paint()
	row.check = s
	return s
end

-- a small square button with a glyph (the stepper's - and +)
local function GlyphButton(row, panel, glyph)
	local b = FlatButton(row, 18, 18, function() return panel:Accent() end, "Row")
	b:SetText(glyph)
	b:SetScript("OnEnter", function(self)
		Hover(self, true)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Shift-click for bigger steps", 1, 1, 1)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function(self) Hover(self, false); GameTooltip:Hide() end)
	return b
end

local function EnsureStepper(panel, row)
	if row.plus then return end
	row.plus = GlyphButton(row, panel, "+")
	row.plus:SetPoint("RIGHT", -1, 0)
	row.plus:SetScript("OnClick", function(_, btn) panel:Step(row, 1, btn) end)
	row.numBox = CreateFrame("Frame", nil, row)
	row.numBox:SetSize(46, 18)
	row.numBox:SetPoint("RIGHT", row.plus, "LEFT", -3, 0)
	row.numBox.bg = Fill(row.numBox, C.field, "BACKGROUND")
	row.numBox.bg:SetAllPoints()
	row.numBox.edge = Border(row.numBox, C.edge)
	row.num = Text(row.numBox, "Row", C.text)
	row.num:SetPoint("CENTER", 0, 0)
	row.num:SetJustifyH("CENTER")
	row.minus = GlyphButton(row, panel, "-")
	row.minus:SetPoint("RIGHT", row.numBox, "LEFT", -3, 0)
	row.minus:SetScript("OnClick", function(_, btn) panel:Step(row, -1, btn) end)
end

local function EnsureEdit(panel, row)
	if row.edit then return row.edit end
	local eb = CreateFrame("EditBox", nil, row)
	eb:SetSize(110, 20)
	eb:SetPoint("RIGHT", -1, 0)
	eb:SetAutoFocus(false)
	eb:SetFontObject(Font("Row") or ChatFontNormal or "ChatFontNormal")
	eb:SetTextColor(C.text[1], C.text[2], C.text[3])
	eb:SetTextInsets(6, 6, 0, 0)
	eb.bg = Fill(eb, C.field, "BACKGROUND")
	eb.bg:SetAllPoints()
	eb.edge = Border(eb, C.edge)
	eb.__lspInput = true
	local function paint(self)
		if self:HasFocus() or self.over then
			local r, g, b = panel:Accent()
			self.edge:SetColor(r, g, b, self:HasFocus() and 1 or 0.6)
		else
			self.edge:SetColor(C.edge[1], C.edge[2], C.edge[3], C.edge[4])
		end
	end
	eb:SetScript("OnEditFocusGained", paint)
	eb:SetScript("OnEditFocusLost", paint)
	eb:SetScript("OnEnter", function(self) self.over = true; paint(self); RowTip(row) end)
	eb:SetScript("OnLeave", function(self) self.over = false; paint(self); RowUntip(row) end)
	eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	eb:SetScript("OnEnterPressed", function(self)
		local e = row.entry
		if e and e.onEnter then
			local keep = e.onEnter(self:GetText() or "", e, panel)
			if not keep then self:SetText("") end
		end
		self:ClearFocus()
		panel:Refresh()
	end)
	row.edit = eb
	return eb
end

-- the choice box: current value and a chevron; a click opens the menu
local function EnsureChoice(panel, row)
	if row.box then return row.box end
	local b = CreateFrame("Button", nil, row)
	b:SetSize(130, 20)
	b:SetPoint("RIGHT", -1, 0)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b.bg = Fill(b, C.field, "BACKGROUND")
	b.bg:SetAllPoints()
	b.edge = Border(b, C.edge)
	b.value = Text(b, "Row", C.text)
	b.value:SetPoint("LEFT", 7, 0)
	b.value:SetPoint("RIGHT", -20, 0)
	b.value:SetJustifyH("LEFT")
	b.value:SetWordWrap(false)
	-- a small down chevron held to the right edge, whatever the box's width
	b.chev1 = Line(b, C.text2, 1.5, 0, 0, 0, 0)
	b.chev2 = Line(b, C.text2, 1.5, 0, 0, 0, 0)
	if b.chev1 then
		b.chev1:SetStartPoint("RIGHT", b, -14, 2); b.chev1:SetEndPoint("RIGHT", b, -10.5, -1.5)
		b.chev2:SetStartPoint("RIGHT", b, -10.5, -1.5); b.chev2:SetEndPoint("RIGHT", b, -7, 2)
	end
	function b:Paint()
		local r, g, bb = panel:Accent()
		if self.over then self.edge:SetColor(r, g, bb, 0.85) else self.edge:SetColor(C.edge[1], C.edge[2], C.edge[3], C.edge[4]) end
		local c = self.over and { r, g, bb } or C.text2
		if self.chev1 then self.chev1:SetColorTexture(c[1], c[2], c[3], 1); self.chev2:SetColorTexture(c[1], c[2], c[3], 1) end
	end
	b:SetScript("OnClick", function(_, btn) panel:OnRowClick(row, btn) end)
	b:SetScript("OnEnter", function(self) self.over = true; self:Paint(); RowTip(row) end)
	b:SetScript("OnLeave", function(self) self.over = false; self:Paint(); RowUntip(row) end)
	b:Paint()
	row.box = b
	return b
end

-- the shared choice menu: rows of options over a click-catcher that closes it
local function Menu()
	local m = lib.menu
	if m then return m end
	local catcher = CreateFrame("Button", nil, UIParent)
	catcher:SetAllPoints(UIParent)
	catcher:SetFrameStrata("FULLSCREEN_DIALOG")
	catcher:SetFrameLevel(10)
	catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	catcher:Hide()
	m = CreateFrame("Frame", "LibSummaryPanelMenu", UIParent)
	m:SetFrameStrata("FULLSCREEN_DIALOG")
	m:SetFrameLevel(20)
	m:SetClampedToScreen(true)
	m:EnableMouse(true)
	m.bg = Fill(m, { 0.085, 0.080, 0.076, 0.98 }, "BACKGROUND")
	m.bg:SetAllPoints()
	m.edge = Border(m, C.edge)
	m.shadow = Border(m, { 0, 0, 0, 0.4 }, "BACKGROUND", 1)
	m.rows = {}
	m.catcher = catcher
	catcher:SetScript("OnClick", function() m:Hide() end)
	m:SetScript("OnShow", function() catcher:Show() end)
	m:SetScript("OnHide", function() catcher:Hide(); m.panel, m.entry, m.row = nil, nil, nil end)
	m:Hide()
	tinsert(UISpecialFrames, "LibSummaryPanelMenu")
	lib.menu = m
	return m
end

local function MenuRow(m, i)
	local r = m.rows[i]
	if r then return r end
	r = CreateFrame("Button", nil, m)
	r:SetHeight(20)
	r.hl = Fill(r, C.white, "BACKGROUND")
	r.hl:SetAllPoints()
	r.hl:Hide()
	r.bar = Fill(r, C.white, "ARTWORK")
	r.bar:SetPoint("TOPLEFT", 0, 0)
	r.bar:SetPoint("BOTTOMLEFT", 0, 0)
	r.bar:SetWidth(2)
	r.label = Text(r, "Row", C.text)
	r.label:SetPoint("LEFT", 10, 0)
	r.label:SetJustifyH("LEFT")
	r:SetScript("OnEnter", function(self) self.hl:Show() end)
	r:SetScript("OnLeave", function(self) self.hl:Hide() end)
	r:SetScript("OnClick", function(self)
		local e, p = m.entry, m.panel
		m:Hide()
		if e and e.onChange then e.onChange(self.value, e, p) end
		if p then p:Refresh() end
	end)
	m.rows[i] = r
	return r
end

local function OpenMenu(panel, row, e)
	local m = Menu()
	local box = row.box
	if not box then return end
	local r, g, b = panel:Accent()
	local opts = e.options or {}
	local w = math.max(box:GetWidth() or 130, 110)
	for i, o in ipairs(opts) do
		local mr = MenuRow(m, i)
		mr.value = o
		mr.label:SetText(tostring(o))
		local on = o == e.choice
		Paint(mr.hl, { r, g, b }, 0.18)
		Paint(mr.bar, { r, g, b }, 1)
		if on then mr.bar:Show() else mr.bar:Hide() end
		local c = on and C.white or C.text
		mr.label:SetTextColor(c[1], c[2], c[3])
		mr:ClearAllPoints()
		mr:SetPoint("TOPLEFT", 1, -(3 + (i - 1) * 20))
		mr:SetPoint("TOPRIGHT", -1, -(3 + (i - 1) * 20))
		mr:Show()
		w = math.max(w, (mr.label:GetStringWidth() or 0) + 34)
	end
	for i = #opts + 1, #m.rows do m.rows[i]:Hide() end
	m:SetSize(math.min(w, 320), #opts * 20 + 6)
	if box.GetEffectiveScale and UIParent.GetEffectiveScale then
		local us = UIParent:GetEffectiveScale()
		if us and us > 0 then m:SetScale(box:GetEffectiveScale() / us) end
	end
	m:ClearAllPoints()
	local bottom = box:GetBottom()
	if bottom and bottom * (box:GetEffectiveScale() or 1) < (#opts * 20 + 12) * (m:GetEffectiveScale() or 1) then
		m:SetPoint("BOTTOMRIGHT", box, "TOPRIGHT", 0, 2)
	else
		m:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", 0, -2)
	end
	m.panel, m.entry, m.row = panel, e, row
	m:Show()
end

function Panel:GetRow(i)
	local row = self.rows[i]
	if row then return row end
	local f = self.frame
	local panel = self
	row = CreateFrame("Button", nil, f.view or f)
	row:SetHeight(ROW_H)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:RegisterForDrag("LeftButton")
	row:SetScript("OnDragStart", function() f:GetScript("OnDragStart")(f) end)
	row:SetScript("OnDragStop", function() f:GetScript("OnDragStop")(f) end)

	row.hl = Fill(row, { 1, 1, 1, 0.04 }, "HIGHLIGHT")
	row.hl:SetAllPoints()
	row.zebra = Fill(row, { 1, 1, 1, 0.025 }, "BACKGROUND")
	row.zebra:SetAllPoints()
	row.zebra:Hide()

	row.line = Fill(row, C.line, "ARTWORK")
	row.line:SetPoint("BOTTOMLEFT", 0, 3)
	row.line:SetPoint("BOTTOMRIGHT", 0, 3)
	row.line:SetHeight(1)
	row.fade = row:CreateTexture(nil, "ARTWORK", nil, 1)
	row.fade:SetPoint("BOTTOMLEFT", 0, 3)
	row.fade:SetSize(90, 1)

	row.right = Text(row, "Row", C.text2)
	row.right:SetPoint("RIGHT", -2, 0)
	row.right:SetJustifyH("RIGHT")
	row.right:SetWordWrap(false)

	row.left = Text(row, "Row", C.text)
	row.left:SetPoint("LEFT", 2, 0)
	row.left:SetPoint("RIGHT", row.right, "LEFT", -8, 0)
	row.left:SetJustifyH("LEFT")
	row.left:SetWordWrap(false)

	row:SetScript("OnClick", function(self, button) panel:OnRowClick(self, button) end)
	row:SetScript("OnEnter", function(self)
		local e = self.entry
		if e and e.tipItem then
			-- the item's own tooltip (other addons add their lines), then ours
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			pcall(GameTooltip.SetItemByID, GameTooltip, e.tipItem)
			if e.tip then
				for line in tostring(e.tip):gmatch("[^\n]+") do GameTooltip:AddLine(line, 0.85, 0.85, 0.85, true) end
			end
			GameTooltip:Show()
			return
		end
		local tip = e and e.tip
		if e and not tip then
			local k = EntryKind(e)
			if k == "choice" then tip = "Click to pick (right-click steps back through them)"
			elseif k == "input" then tip = "Type and press Enter. Shift-click an item link to paste it."
			elseif self.left.IsTruncated and self.left:IsTruncated() then tip = self.left:GetText()
			end
		end
		if tip then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(tip, 1, 1, 1, 1, true)
			GameTooltip:Show()
		end
	end)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)
	self.rows[i] = row
	return row
end

function Panel:OnRowClick(row, button)
	local e = row.entry
	if not e then return end
	local kind = EntryKind(e)
	if kind == "input" or kind == "header" then return end
	if e.confirm and not self:Confirmed(row.key) then
		self:Refresh()
		return
	end
	if kind == "toggle" then
		if e.onToggle then e.onToggle(not e.toggle, e, self) end
	elseif kind == "choice" and e.options and #e.options > 0 then
		if button == "RightButton" or not row.box then
			-- step through them: right-click backwards (and left-click without a box)
			local idx = 1
			for i, o in ipairs(e.options) do
				if o == e.choice then idx = i break end
			end
			local dir = (button == "RightButton") and -1 or 1
			idx = ((idx - 1 + dir) % #e.options) + 1
			if e.onChange then e.onChange(e.options[idx], e, self) end
		else
			local m = lib.menu
			if m and m:IsShown() and m.row == row then m:Hide() else OpenMenu(self, row, e) end
			return
		end
	elseif kind == "number" then
		-- clicking the row itself does nothing; - and + handle it
		return
	elseif e.onClick then
		e.onClick(e, self, button)
	end
	self:Refresh()
end

function Panel:Step(row, dir, button)
	local e = row.entry
	if not e or e.number == nil then return end
	local step = e.step or 1
	if (IsShiftKeyDown and IsShiftKeyDown()) or button == "RightButton" then
		step = step * (e.bigStep or 5)
	end
	local v = e.number + dir * step
	if e.min and v < e.min then v = e.min end
	if e.max and v > e.max then v = e.max end
	if e.integer ~= false then v = math.floor(v + 0.5) end
	if v ~= e.number and e.onChange then e.onChange(v, e, self) end
	self:Refresh()
end

local function HideWidgets(row)
	if row.check then row.check:Hide() end
	if row.plus then row.plus:Hide(); row.minus:Hide(); row.numBox:Hide() end
	if row.edit then row.edit:Hide() end
	if row.box then row.box:Hide() end
end

-- Anchor the label so it stops short of whichever right-hand widget is live.
local function AnchorLeft(row, widget)
	row.left:ClearAllPoints()
	row.left:SetPoint("LEFT", 2, 0)
	row.left:SetPoint("RIGHT", widget, "LEFT", -8, 0)
end

local ARMED = "|cffff5c55click again to confirm|r"

-- Tables: where each column sits across a row `width` wide (fixed widths, flex shares the rest)
local CELL_GAP = 10
local function GridColumns(grid, width)
	if grid._w == width and grid._pos then return grid._pos end
	local fixed, flex = 0, 0
	for _, c in ipairs(grid.cols) do
		if c.flex then flex = flex + (c.flex == true and 1 or c.flex) else fixed = fixed + (c.w or 60) end
	end
	local spare = math.max(40, width - 4 - fixed - (#grid.cols - 1) * CELL_GAP)
	local pos, x = {}, 2
	for i, c in ipairs(grid.cols) do
		local w = c.flex and math.floor(spare * (c.flex == true and 1 or c.flex) / math.max(1, flex)) or (c.w or 60)
		pos[i] = { x = x, w = w }
		x = x + w + CELL_GAP
	end
	grid._w, grid._pos = width, pos
	return pos
end

local function Cell(row, i)
	row.cells = row.cells or {}
	local fs = row.cells[i]
	if not fs then
		fs = Text(row, "Row", C.text)
		fs:SetWordWrap(false)
		row.cells[i] = fs
	end
	return fs
end

-- a column title you can click to sort by it
local function HeadButton(panel, row, i)
	row.heads = row.heads or {}
	local b = row.heads[i]
	if b then return b end
	b = CreateFrame("Button", nil, row)
	b:RegisterForClicks("LeftButtonUp")
	b:SetScript("OnClick", function(self)
		local e = row.entry
		local grid = e and e.grid
		local c = grid and grid.cols[self.index]
		if c and c.key and grid.onSort then
			grid.onSort(c.key, grid)
			panel:Refresh()
		end
	end)
	b:SetScript("OnEnter", function(self)
		local e = row.entry
		local c = e and e.grid and e.grid.cols[self.index]
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText((c and c.tip) or "Click to sort by this; click again to flip the order", 1, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	row.heads[i] = b
	return b
end

local function SortArrow(row)
	if not row.arrow then
		row.arrow = row:CreateTexture(nil, "OVERLAY")
		row.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
		row.arrow:SetSize(9, 8)
	end
	return row.arrow
end

local function HideCells(row)
	if row.cells then for _, fs in ipairs(row.cells) do fs:SetText(""); fs:Hide() end end
	if row.heads then for _, b in ipairs(row.heads) do b:Hide() end end
	if row.arrow then row.arrow:Hide() end
	if row.zebra then row.zebra:Hide() end
end

function Panel:LayoutCells(row, e, head)
	local r, g, b = self:Accent()
	local grid = e.grid
	local pos = GridColumns(grid, row:GetWidth() or 0)
	row.left:SetText("")
	for i, c in ipairs(grid.cols) do
		local fs, p = Cell(row, i), pos[i]
		local align = c.align or "LEFT"
		fs:ClearAllPoints()
		fs:SetPoint("LEFT", row, "LEFT", p.x, 0)
		fs:SetWidth(p.w)
		fs:SetJustifyH(align)
		if head then
			local sorted = grid.sort ~= nil and c.key == grid.sort
			fs:SetText(c.title or "")
			if sorted then fs:SetTextColor(r, g, b) else fs:SetTextColor(C.text3[1], C.text3[2], C.text3[3]) end
			if c.key and grid.onSort then
				local btn = HeadButton(self, row, i)
				btn.index = i
				btn:ClearAllPoints()
				btn:SetPoint("TOPLEFT", row, "TOPLEFT", p.x, 0)
				btn:SetSize(p.w, ROW_H + 4)
				btn:Show()
			end
			if sorted then
				local a = SortArrow(row)
				local tw = math.min(p.w, fs:GetStringWidth() or 0)
				a:ClearAllPoints()
				if align == "RIGHT" then
					a:SetPoint("RIGHT", row, "LEFT", p.x + p.w - tw - 3, 0)
				else
					a:SetPoint("LEFT", row, "LEFT", p.x + tw + 3, 0)
				end
				if grid.desc then a:SetTexCoord(0, 0.5625, 0, 1) else a:SetTexCoord(0, 0.5625, 1, 0) end
				a:SetVertexColor(r, g, b)
				a:Show()
			end
		else
			fs:SetText(e.cells[i] or "")
			fs:SetTextColor(C.text[1], C.text[2], C.text[3])
		end
		fs:Show()
	end
	if head then
		row.line:Show()
	else
		if e.stripe then row.zebra:Show() end
		if e.onClick or e.tipItem then row.hl:Show() end
	end
end

function Panel:LayoutRow(row, e)
	local kind = EntryKind(e)
	local r, g, b = self:Accent()
	row.entry = e
	row.key = EntryKey(e)
	HideWidgets(row)
	HideCells(row)
	row.line:Hide()
	row.fade:Hide()
	row.hl:Hide()
	row.right:SetText("")
	row.right:ClearAllPoints()
	row.right:SetPoint("RIGHT", -2, 0)
	row.left:SetTextColor(C.text[1], C.text[2], C.text[3])
	row.right:SetTextColor(C.text2[1], C.text2[2], C.text2[3])
	local armed = e.confirm and self:IsArmed(row.key)

	if kind == "cells" or kind == "gridhead" then
		self:LayoutCells(row, e, kind == "gridhead")
		return
	elseif kind == "header" then
		row.left:SetText(e.header)
		row.left:SetTextColor(r, g, b)
		row.right:SetText(e.value or "")
		row.right:SetTextColor(C.text3[1], C.text3[2], C.text3[3])
		row.right:ClearAllPoints()
		row.right:SetPoint("BOTTOMRIGHT", -2, 8)
		row.left:ClearAllPoints()
		row.left:SetPoint("BOTTOMLEFT", 1, 8)
		row.left:SetPoint("BOTTOMRIGHT", row.right, "BOTTOMLEFT", -8, 0)
		row.line:Show()
		row.fade:Show()
		Gradient(row.fade, "HORIZONTAL", r, g, b, 0.8, 0)
		return
	elseif kind == "toggle" then
		local c = EnsureCheck(self, row)
		c:SetChecked(e.toggle and true or false)
		c:Show()
		row.left:SetText(e.label or "")
		row.hl:Show()
		if armed then
			row.right:SetText(ARMED)
			row.right:ClearAllPoints()
			row.right:SetPoint("RIGHT", c, "LEFT", -8, 0)
		end
		AnchorLeft(row, armed and row.right or c)
	elseif kind == "number" then
		EnsureStepper(self, row)
		row.plus:Show(); row.minus:Show(); row.numBox:Show()
		row.num:SetText(e.format and e.format(e.number) or tostring(e.number))
		row.numBox:SetWidth(math.max(46, (row.num:GetStringWidth() or 0) + 14))
		row.left:SetText(e.label or "")
		AnchorLeft(row, row.minus)
	elseif kind == "choice" then
		local box = EnsureChoice(self, row)
		box:SetWidth(e.width or 130)
		box.value:SetText(tostring(e.choice))
		box:Show()
		row.left:SetText(e.label or "")
		row.hl:Show()
		if armed then
			row.right:SetText(ARMED)
			row.right:ClearAllPoints()
			row.right:SetPoint("RIGHT", box, "LEFT", -8, 0)
		end
		AnchorLeft(row, armed and row.right or box)
	elseif kind == "input" then
		local eb = EnsureEdit(self, row)
		eb:SetWidth(e.width or 110)
		if not eb:HasFocus() then eb:SetText(e.input or "") end
		eb:Show()
		row.left:SetText(e.label or "")
		AnchorLeft(row, eb)
	else
		row.left:SetText(e.label or e.text or "")
		if e.text then row.left:SetTextColor(C.text2[1], C.text2[2], C.text2[3]) end
		row.right:SetText(armed and ARMED or (e.value or ""))
		if e.onClick then row.hl:Show() end
		AnchorLeft(row, row.right)
	end
end

function Panel:Refresh()
	local f = self.frame
	if not f:IsShown() then return end
	self.entries = self.opts.build and self.opts.build(self) or {}

	for _, btn in ipairs(self.buttons) do
		if btn.spec.confirm and self:IsArmed(btn.key) then
			btn:SetText("|cffff5c55Confirm?|r")
		elseif type(btn.spec.text) == "function" then
			btn:SetText(btn.spec.text())
		else
			btn:SetText(btn.spec.text)
		end
	end
	self:Reflow()
end

-- How wide a row needs to be to show all of it, and whether it holds a control
-- (a control row must fit whole; a text row may be cut short).
function Panel:Natural(e)
	local m = self.frame.measure
	local function w(s)
		if s == nil or s == "" then return 0 end
		m:SetText(tostring(s))
		return m:GetStringWidth() or 0
	end
	local k = EntryKind(e)
	if k == "gap" then return 0, false end
	if k == "header" then return w(e.header) + w(e.value) + 18, false end
	local lw = w(e.label or e.text)
	if k == "toggle" then return lw + 48, true end
	if k == "number" then
		local v = e.format and e.format(e.number) or tostring(e.number)
		return lw + 66 + math.max(46, w(v) + 14), true
	end
	if k == "choice" then return lw + (e.width or 130) + 12, true end
	if k == "input" then return lw + (e.width or 110) + 12, true end
	return lw + w(e.value) + 14, false
end

-- How many columns fit across W: every control row whole, and most (85%) of the rest.
function Panel:ColumnCount(entries, W)
	local cap = self.opts.columns or MAX_COLS
	if cap < 2 or W < 2 * MIN_COL + GUT then return 1 end
	for _, e in ipairs(entries) do
		if e.cells or (e.grid and e.heading) then return 1 end -- tables take the full width
	end
	local need, widths = MIN_COL, {}
	for _, e in ipairs(entries) do
		local nw, control = self:Natural(e)
		if control then
			if nw > need then need = nw end
		elseif nw > 0 then
			widths[#widths + 1] = nw
		end
	end
	if #widths > 0 then
		table.sort(widths)
		need = math.max(need, widths[math.max(1, math.ceil(#widths * 0.85))])
	end
	return math.max(1, math.min(cap, math.floor((W + GUT) / (need + GUT))))
end

-- Newspaper packing: where each column starts so none is taller than `limit`, or nil
-- when that takes more than n columns. bySection breaks only before a header; otherwise
-- anywhere, but never leaving a header alone at the foot of a column. A gap at the top
-- of a column takes no room.
local function Pack(hs, gaps, heads, secH, n, limit, bySection)
	local starts, y = { 1 }, 0
	for i = 1, #hs do
		local h = hs[i]
		if y > 0 then
			local brk
			if bySection then
				brk = heads[i] and (y + secH[i] > limit)
			elseif heads[i] then
				brk = y + h + (hs[i + 1] or 0) > limit
			else
				brk = y + h > limit
			end
			if brk then
				if #starts == n then return nil end
				starts[#starts + 1] = i
				y = 0
			end
		end
		if not (y == 0 and gaps[i]) then y = y + h end
	end
	return starts
end

local function Tallest(hs, gaps, starts)
	local best = 0
	for c = 1, #starts do
		local y = 0
		for i = starts[c], (starts[c + 1] or (#hs + 1)) - 1 do
			if not (y == 0 and gaps[i]) then y = y + hs[i] end
		end
		if y > best then best = y end
	end
	return best
end

-- the most even packing into n columns (a binary search on the tallest column)
local function BestPack(hs, gaps, heads, secH, n, bySection, total)
	local lo, hi = total / n, total
	for _ = 1, 22 do
		local mid = (lo + hi) / 2
		if Pack(hs, gaps, heads, secH, n, mid, bySection) then hi = mid else lo = mid end
	end
	local starts = Pack(hs, gaps, heads, secH, n, hi, bySection) or { 1 }
	return starts, Tallest(hs, gaps, starts)
end

-- Lay the entries out: columns, column width, { entry, col, y, h } for each, total height.
function Panel:Flow(entries, W, availH)
	local n = self:ColumnCount(entries, W)
	local hs, gaps, heads, secH = {}, {}, {}, {}
	local total, sections = 0, 0
	for i, e in ipairs(entries) do
		hs[i] = EntryHeight(e)
		gaps[i] = e.gap ~= nil
		heads[i] = e.header ~= nil
		if heads[i] then sections = sections + 1 end
		total = total + hs[i]
	end
	local run = 0
	for i = #entries, 1, -1 do
		run = run + hs[i]
		if heads[i] then secH[i] = run; run = 0 end
	end
	-- a single section that fits as it is stays whole
	if n > 1 and sections <= 1 and total <= availH then n = 1 end
	local starts, tallest = { 1 }, total
	if n > 1 then
		local s1, t1 = BestPack(hs, gaps, heads, secH, n, true, total)
		local s2, t2 = BestPack(hs, gaps, heads, secH, n, false, total)
		-- whole sections unless that leaves the columns much less even
		if t1 <= t2 * 1.2 + 12 then starts, tallest = s1, t1 else starts, tallest = s2, t2 end
	end
	local cols = #starts
	local colW = math.floor((W - (cols - 1) * GUT) / cols)
	local place, c, y, lastHead = {}, 1, 0, nil
	tallest = 0
	for i, e in ipairs(entries) do
		if starts[c + 1] == i then
			tallest = math.max(tallest, y)
			c, y = c + 1, 0
			-- a section carried over from the last column gets its heading again
			local j = i
			while j <= #entries and gaps[j] do j = j + 1 end
			if lastHead and j <= #entries and not heads[j] then
				place[#place + 1] = { e = { header = lastHead.header, value = "continued", key = "cont:" .. c }, col = c, y = 0, h = HEADER_H }
				y = HEADER_H
			end
		end
		if heads[i] then lastHead = e end
		if not (y == 0 and gaps[i] and c > 1) then
			place[#place + 1] = { e = e, col = c, y = y, h = hs[i] }
			y = y + hs[i]
		end
	end
	tallest = math.max(tallest, y)
	return cols, colW, place, tallest
end

-- Place the rows for the current entries, size and scroll (no rebuild).
function Panel:Reflow()
	local f = self.frame
	if not f:IsShown() then return end
	local entries = self.entries or {}
	local docked = self.dockedIn ~= nil
	local top = self.headerH + 10
	local fullW = (docked and self.dockW) or f:GetWidth() or self.opts.width or 320
	local maxH = (docked and self.dockH) or self.opts.maxHeight or 560
	local availH = maxH - top - 6 - self.footerH
	local W = fullW - 2 * PAD
	local cols, colW, place, totalH = self:Flow(entries, W, availH)
	self.columns = cols

	local maxOffset = math.max(0, totalH - availH)
	self.offset = math.max(0, math.min(self.offset or 0, maxOffset))
	local off = self.offset
	local viewH = math.min(totalH, availH)
	f.view:ClearAllPoints()
	f.view:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -top)
	f.view:SetSize(W, math.max(1, viewH))
	local clips = f.view.SetClipsChildren ~= nil

	local used = 0
	for _, it in ipairs(place) do
		local e = it.e
		if not e.gap then
			local y0, y1 = it.y - off, it.y - off + it.h
			local whole = y0 >= -0.5 and y1 <= viewH + 0.5
			if y1 > 0 and y0 < viewH and (clips or whole) then
				used = used + 1
				local row = self:GetRow(used)
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", f.view, "TOPLEFT", (it.col - 1) * (colW + GUT), -y0)
				row:SetWidth(colW)
				row:SetHeight(it.h)
				self:LayoutRow(row, e)
				row:Show()
			end
		end
	end
	for j = used + 1, #self.rows do
		local row = self.rows[j]
		row.entry = nil
		if row.edit and row.edit:HasFocus() then row.edit:ClearFocus() end
		row:Hide()
	end

	-- a faint rule down the middle of each gutter
	for c = 1, cols - 1 do
		local l = f.colLines[c]
		if not l then
			l = Fill(f.view, C.line, "BACKGROUND")
			l:SetWidth(1)
			f.colLines[c] = l
		end
		local x = c * (colW + GUT) - math.floor(GUT / 2)
		l:ClearAllPoints()
		l:SetPoint("TOPLEFT", f.view, "TOPLEFT", x, -4)
		l:SetPoint("BOTTOMLEFT", f.view, "BOTTOMLEFT", x, 4)
		l:Show()
	end
	for c = math.max(1, cols), #f.colLines do f.colLines[c]:Hide() end

	-- the scrollbar: a thumb sized to how much shows, placed by the offset
	if maxOffset > 0 then
		local thumbH = math.max(18, availH * availH / totalH)
		f.track:ClearAllPoints()
		f.track:SetPoint("TOPRIGHT", f, "TOPRIGHT", -5, -top)
		f.track:SetHeight(availH)
		f.thumb:ClearAllPoints()
		f.thumb:SetPoint("TOPRIGHT", f.track, "TOPRIGHT", 0, -math.floor((availH - thumbH) * (off / maxOffset) + 0.5))
		f.thumb:SetHeight(thumbH)
		f.track:Show()
		f.thumb:Show()
	else
		f.track:Hide()
		f.thumb:Hide()
	end
	f.more:Hide()

	-- on its own it fits its content; docked, the combined window sets its size
	if not docked then f:SetHeight(top + viewH + 6 + self.footerH) end
end

function Panel:Scroll(delta)
	local step = ((IsShiftKeyDown and IsShiftKeyDown()) and 8 or 3) * ROW_H
	self.offset = math.max(0, (self.offset or 0) + (delta > 0 and -step or step))
	local m = MenuFor(self)
	if m then m:Hide() end
	self:Reflow()
end

-- The combined window this panel opens in, when there is one and it wants it.
local function RouteHub(p)
	local hub = lib.hub
	if hub and hub.Routes and hub:Routes(p) then return hub end
end

function Panel:Show()
	local hub = RouteHub(self)
	if hub then return hub:Open(self) end
	self.frame:Show()
end
function Panel:Hide()
	local hub = self.dockedIn
	if hub and hub.current == self then return hub:Hide() end
	self.frame:Hide()
end
function Panel:IsShown() return self.frame:IsShown() end
function Panel:Toggle()
	if self.frame:IsShown() then self:Hide() else self:Show() end
end
function Panel:ResetPosition()
	local o = self.opts
	local hub = self.dockedIn or RouteHub(self)
	if hub then
		-- it lives in the combined window: forget its own spot, and move the window back
		local t = Resolve(o.pos)
		if t then t.point, t.relPoint, t.x, t.y = nil, nil, nil, nil end
		hub:ResetPosition()
		return
	end
	lib.ResetPosition(self.frame, o.pos, o.defPoint or "CENTER", o.defX or 0, o.defY or 0)
end

-- ---------------------------------------------------------------------------
-- Combined window: a sidebar on the left (brand, one item per panel, reload and
-- size controls), and the chosen panel's own frame docked on the right.
-- ---------------------------------------------------------------------------
local Hub = lib.Hub or {}
lib.Hub = Hub
Hub.__index = Hub

local function InHub(p)
	return type(p) == "table" and p.frame ~= nil and p.opts ~= nil and p.opts.name ~= nil and p.opts.hub ~= false
end

function Hub:Accent() return RGB(self.opts.color) end

function lib:NewHub(opts)
	if lib.hub then return lib.hub end
	opts = opts or {}
	local f = CreateFrame("Frame", opts.name, UIParent, BD_TEMPLATE)
	local h = setmetatable({ frame = f, opts = opts, tabs = {}, list = {}, contentW = HUB_W - SIDE_W, sideW = SIDE_W }, Hub)
	local accent = function() return h:Accent() end
	local r, g, b = h:Accent()
	lib.hub = h
	f:SetSize(HUB_W, HUB_H)
	f:SetFrameStrata(opts.strata or "HIGH")
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:SetResizable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function() h:StartDrag() end)
	f:SetScript("OnDragStop", function() h:StopDrag() end)
	f:Hide()
	h:ApplyScale()
	h:ApplySize()
	h:RestorePosition()
	if opts.name then tinsert(UISpecialFrames, opts.name) end

	-- surfaces: window, sidebar slab, the split, a frame edge and a soft shadow
	f.bgTex = Fill(f, C.bg, "BACKGROUND", -8)
	f.bgTex:SetAllPoints()
	f.side = Fill(f, C.side, "BACKGROUND", -7)
	f.side:SetPoint("TOPLEFT", 0, 0)
	f.side:SetPoint("BOTTOMLEFT", 0, 0)
	f.side:SetWidth(SIDE_W)
	f.split = Fill(f, C.line, "BORDER")
	f.split:SetPoint("TOPLEFT", SIDE_W, 0)
	f.split:SetPoint("BOTTOMLEFT", SIDE_W, 0)
	f.split:SetWidth(1)
	f.edge = Border(f, C.edge)
	f.shadow = { Border(f, { 0, 0, 0, 0.5 }, "BACKGROUND", 1), Border(f, { 0, 0, 0, 0.25 }, "BACKGROUND", 2),
		Border(f, { 0, 0, 0, 0.1 }, "BACKGROUND", 3) }
	f.topBar = f:CreateTexture(nil, "ARTWORK")
	f.topBar:SetPoint("TOPLEFT", 1, -1)
	f.topBar:SetPoint("TOPRIGHT", -1, -1)
	f.topBar:SetHeight(2)
	Gradient(f.topBar, "HORIZONTAL", r, g, b, 1, 0.2)

	-- brand
	f.brandIcon = f:CreateTexture(nil, "ARTWORK")
	f.brandIcon:SetSize(30, 30)
	f.brandIcon:SetPoint("TOPLEFT", 16, -16)
	f.brandIcon:SetTexture(opts.icon or "Interface\\Icons\\INV_Misc_Bag_08")
	TrimIcon(f.brandIcon)
	f.brandEdge = Border(f, C.edge)
	FrameRegion(f.brandEdge, f.brandIcon)
	f.title = Text(f, "Title", { r, g, b })
	f.title:SetPoint("TOPLEFT", f.brandIcon, "TOPRIGHT", 10, -1)
	f.title:SetWidth(SIDE_W - 70)
	f.title:SetJustifyH("LEFT")
	f.title:SetWordWrap(false)
	f.title:SetText(Plain(opts.title or ""))
	f.subtitle = Text(f, "Small", C.text3)
	f.subtitle:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
	f.subtitle:SetWidth(SIDE_W - 70)
	f.subtitle:SetJustifyH("LEFT")
	f.subtitle:SetWordWrap(false)
	f.subtitle:SetText(opts.subtitle or "")
	f.brandRule = Fill(f, C.line, "ARTWORK")
	f.brandRule:SetPoint("TOPLEFT", 14, -DOCK_H)
	f.brandRule:SetPoint("TOPRIGHT", f, "TOPLEFT", SIDE_W - 14, -DOCK_H)
	f.brandRule:SetHeight(1)
	f.section = Text(f, "Small", { r, g, b })
	f.section:SetPoint("TOPLEFT", 16, -(DOCK_H + 13))
	f.section:SetText((opts.section or "ADDONS"):upper())

	f.empty = Text(f, "Row", C.text2)
	f.empty:SetPoint("TOPLEFT", SIDE_W + PAD + 2, -(DOCK_H + 12))
	f.empty:SetText("No addon windows to show yet.")
	f.empty:Hide()

	-- sidebar footer: window size, and a reload button
	f.footRule = Fill(f, C.line, "ARTWORK")
	f.footRule:SetPoint("BOTTOMLEFT", 14, SIDE_FOOT)
	f.footRule:SetPoint("BOTTOMRIGHT", f, "BOTTOMLEFT", SIDE_W - 14, SIDE_FOOT)
	f.footRule:SetHeight(1)
	f.sizeLabel = Text(f, "Small", C.text3)
	f.sizeLabel:SetPoint("BOTTOMLEFT", 16, SIDE_FOOT - 24)
	f.sizeLabel:SetText("Window size")
	f.sizePlus = FlatButton(f, 18, 18, accent, "Row")
	f.sizePlus:SetPoint("BOTTOMRIGHT", f, "BOTTOMLEFT", SIDE_W - 14, SIDE_FOOT - 27)
	f.sizePlus:SetText("+")
	f.sizeValue = Text(f, "Row", C.text)
	f.sizeValue:SetPoint("RIGHT", f.sizePlus, "LEFT", -6, 0)
	f.sizeValue:SetWidth(36)
	f.sizeValue:SetJustifyH("CENTER")
	f.sizeMinus = FlatButton(f, 18, 18, accent, "Row")
	f.sizeMinus:SetPoint("RIGHT", f.sizeValue, "LEFT", -6, 0)
	f.sizeMinus:SetText("-")
	for _, sb in ipairs({ f.sizeMinus, f.sizePlus }) do
		sb:SetScript("OnEnter", function(self) Hover(self, true) end)
		sb:SetScript("OnLeave", function(self) Hover(self, false) end)
	end
	f.sizeMinus:SetScript("OnClick", function() h:SetScale(h:Scale() - 0.05) end)
	f.sizePlus:SetScript("OnClick", function() h:SetScale(h:Scale() + 0.05) end)
	if opts.reload then
		f.reload = FlatButton(f, SIDE_W - 28, 24, accent)
		f.reload:SetPoint("BOTTOMLEFT", 14, 14)
		f.reload:SetText("Reload UI")
		f.reload:SetScript("OnEnter", function(self)
			Hover(self, true)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText("Reloads the interface (applies addons turned on or off).", 1, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		f.reload:SetScript("OnLeave", function(self) Hover(self, false); GameTooltip:Hide() end)
		f.reload:SetScript("OnClick", function() if ReloadUI then ReloadUI() end end)
	end

	f.close = CloseButton(f, function() h:Hide() end)
	f.close:SetPoint("TOPRIGHT", -8, -8)

	-- the resize grip: drag the bottom-right corner
	f.grip = CreateFrame("Button", nil, f)
	f.grip:SetSize(16, 16)
	f.grip:SetPoint("BOTTOMRIGHT", -2, 2)
	f.grip.lines = {}
	for i, d in ipairs({ 3, 7, 11 }) do
		f.grip.lines[i] = Line(f.grip, C.text3, 1, 7 - d, -7, 7, -7 + d)
	end
	local function paintGrip(on)
		local c = on and { r, g, b } or C.text3
		for _, l in ipairs(f.grip.lines) do l:SetColorTexture(c[1], c[2], c[3], 1) end
	end
	f.grip:SetScript("OnEnter", function(self)
		paintGrip(true)
		GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
		GameTooltip:SetText("Drag to resize", 1, 1, 1)
		GameTooltip:Show()
	end)
	f.grip:SetScript("OnLeave", function() paintGrip(false); GameTooltip:Hide() end)
	f.grip:SetScript("OnMouseDown", function() h:StartSizing() end)
	f.grip:SetScript("OnMouseUp", function() h:StopSizing() end)
	f:SetScript("OnSizeChanged", function() h:OnResize() end)
	Fader(f, 0.14)

	f:SetScript("OnShow", function() h:OnShow() end)
	f:SetScript("OnHide", function() h:OnHide() end)
	return h
end

function Hub:DB()
	local db = Resolve(self.opts.db)
	if type(db) ~= "table" then return nil end
	db.pos = db.pos or {}
	return db
end

local function DefaultPos(h)
	local o = h.opts
	return o.defPoint or "TOP", o.defX or 0, o.defY or -120
end

function Hub:RestorePosition()
	local db = self:DB()
	lib.RestorePosition(self.frame, db and db.pos, DefaultPos(self))
end

function Hub:ResetPosition()
	local db = self:DB()
	lib.ResetPosition(self.frame, db and db.pos, DefaultPos(self))
end

-- window size, 70% to 150%, kept in db.scale
function Hub:Scale()
	local db = self:DB()
	return (db and tonumber(db.scale)) or 1
end

function Hub:ApplyScale()
	local s = self:Scale()
	self.frame:SetScale(s)
	if self.frame.sizeValue then self.frame.sizeValue:SetText(math.floor(s * 100 + 0.5) .. "%") end
end

function Hub:SetScale(s)
	s = math.max(0.7, math.min(1.5, math.floor(s * 20 + 0.5) / 20))
	local f, db = self.frame, self:DB()
	local old = self:Scale()
	local left, top = f:GetLeft(), f:GetTop()
	if db then db.scale = (s ~= 1) and s or nil end
	self:ApplyScale()
	-- keep the top-left corner where it is on screen
	if left and top and old and s > 0 then
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / s, top * old / s)
		if db then lib.SavePosition(f, db.pos) end
	end
	SnapAll()
end

-- The window's size: db.size, else the default; never smaller than the sidebar needs
-- nor bigger than the screen.
function Hub:SizeBounds()
	local minH = self:MinHeight()
	local s = self:Scale()
	local maxW = (UIParent:GetWidth() or 1920) / s
	local maxH = (UIParent:GetHeight() or 1080) / s
	return HUB_MIN_W, minH, math.max(HUB_MIN_W, maxW), math.max(minH, maxH)
end

function Hub:ApplySize()
	local db = self:DB()
	local size = db and db.size
	local w, h = (size and tonumber(size.w)) or HUB_W, (size and tonumber(size.h)) or HUB_H
	local minW, minH, maxW, maxH = self:SizeBounds()
	w = math.max(minW, math.min(maxW, w))
	h = math.max(minH, math.min(maxH, h))
	local f = self.frame
	if f.SetResizeBounds then
		f:SetResizeBounds(minW, minH, maxW, maxH)
	elseif f.SetMinResize then
		f:SetMinResize(minW, minH)
		f:SetMaxResize(maxW, maxH)
	end
	f:SetSize(w, h)
	self:OnResize()
end

-- set the size (and keep it); nil, nil goes back to the default
function Hub:SetSize(w, h)
	local db = self:DB()
	if db then
		if w and h then
			db.size = { w = math.floor(w + 0.5), h = math.floor(h + 0.5) }
		else
			db.size = nil
		end
	end
	self:ApplySize()
end

function Hub:StartSizing()
	local f = self.frame
	self:ApplySize() -- bounds for the current number of tabs
	self.sizing = true
	f:StartSizing("BOTTOMRIGHT")
end

function Hub:StopSizing()
	local f = self.frame
	f:StopMovingOrSizing()
	self.sizing = false
	-- pin the top-left corner again (sizing can re-anchor it), then keep the size
	local left, top = f:GetLeft(), f:GetTop()
	if left and top then
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
		local db = self:DB()
		if db then lib.SavePosition(f, db.pos) end
	end
	self:SetSize(f:GetWidth(), f:GetHeight())
end

-- the docked panel follows the window's size as it changes
function Hub:OnResize()
	local f = self.frame
	self.contentW = (f:GetWidth() or HUB_W) - SIDE_W
	local cur = self.current
	if cur then
		cur.dockW, cur.dockH = self.contentW, f:GetHeight() or HUB_H
		cur:LayoutHeader()
		cur:Reflow()
	end
end

function Hub:StartDrag() self.frame:StartMoving() end
function Hub:StopDrag()
	local f = self.frame
	f:StopMovingOrSizing()
	-- pin the top-left corner where it was dropped, so the sidebar stays put while
	-- the window grows or shrinks with the panel on show
	local left, top = f:GetLeft(), f:GetTop()
	if left and top then
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
	end
	local db = self:DB()
	if db then lib.SavePosition(f, db.pos) end
end

-- the panels with a tab: opts.first in that order, then alphabetically by title
function Hub:Panels()
	local first = {}
	for i, name in ipairs(self.opts.first or {}) do first[name] = i end
	local list = {}
	for _, p in ipairs(lib.panels) do
		if InHub(p) then list[#list + 1] = p end
	end
	table.sort(list, function(a, b)
		local fa, fb = first[a.opts.name] or 1000, first[b.opts.name] or 1000
		if fa ~= fb then return fa < fb end
		local ta, tb = Plain(a.opts.title or a.opts.name):lower(), Plain(b.opts.title or b.opts.name):lower()
		if ta ~= tb then return ta < tb end
		return tostring(a.opts.name) < tostring(b.opts.name)
	end)
	return list
end

-- a panel, or a panel's frame name or title ("PeddlerFrame", "peddler")
function Hub:Find(which)
	if InHub(which) then return which end
	if type(which) ~= "string" then return nil end
	local q = which:lower()
	for _, p in ipairs(self:Panels()) do
		if p.opts.name:lower() == q or Plain(p.opts.title):lower() == q then return p end
	end
end

function Hub:Default()
	local db = self:DB()
	local list = self:Panels()
	for _, p in ipairs(list) do
		if db and p.opts.name == db.tab then return p end
	end
	return list[1]
end

-- should panel:Show() open `p` here?
function Hub:Routes(p)
	if not InHub(p) then return false end
	local r = self.opts.route
	if r == nil then return true end
	return Resolve(r) and true or false
end

function Hub:MinHeight()
	return NAV_TOP + #self.list * NAV_H + 14 + SIDE_FOOT
end

-- the window keeps its size; it only grows if the sidebar has outgrown it
function Hub:Fit()
	local f = self.frame
	if (f:GetHeight() or 0) < self:MinHeight() then self:ApplySize() end
end

-- a sidebar item: icon and name; the chosen one gets an accent bar and wash
function Hub:Tab(i)
	local tab = self.tabs[i]
	if tab then return tab end
	local hub = self
	tab = CreateFrame("Button", nil, self.frame)
	tab:SetHeight(NAV_H)
	tab:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	tab:RegisterForDrag("LeftButton")
	tab:SetScript("OnDragStart", function() hub:StartDrag() end)
	tab:SetScript("OnDragStop", function() hub:StopDrag() end)
	tab.wash = tab:CreateTexture(nil, "BACKGROUND")
	tab.wash:SetAllPoints()
	tab.hl = Fill(tab, { 1, 1, 1, 0.045 }, "HIGHLIGHT")
	tab.hl:SetAllPoints()
	tab.bar = Fill(tab, C.white, "ARTWORK")
	tab.bar:SetPoint("TOPLEFT", 0, 0)
	tab.bar:SetPoint("BOTTOMLEFT", 0, 0)
	tab.bar:SetWidth(2)
	tab.icon = tab:CreateTexture(nil, "ARTWORK")
	tab.icon:SetSize(16, 16)
	tab.icon:SetPoint("LEFT", 12, 0)
	TrimIcon(tab.icon)
	tab.label = Text(tab, "Nav", C.text2)
	tab.label:SetPoint("LEFT", tab.icon, "RIGHT", 9, 0)
	tab.label:SetPoint("RIGHT", -6, 0)
	tab.label:SetJustifyH("LEFT")
	tab.label:SetWordWrap(false)
	tab:SetScript("OnClick", function(self) if self.panel then hub:Select(self.panel) end end)
	tab:SetScript("OnEnter", function(self) self.over = true; hub:PaintTabs() end)
	tab:SetScript("OnLeave", function(self) self.over = false; hub:PaintTabs() end)
	self.tabs[i] = tab
	return tab
end

function Hub:PaintTabs()
	local r, g, b = self:Accent()
	for _, tab in ipairs(self.tabs) do
		local p = tab.panel
		if p then
			local on = p == self.current
			tab.selected = on
			Paint(tab.bar, { r, g, b }, 1)
			if on then
				Gradient(tab.wash, "HORIZONTAL", r, g, b, 0.22, 0)
				tab.wash:Show()
				tab.bar:Show()
				tab.label:SetTextColor(1, 1, 1)
			else
				tab.wash:Hide()
				tab.bar:Hide()
				local c = tab.over and C.text or C.text2
				tab.label:SetTextColor(c[1], c[2], c[3])
			end
			local lit = on or tab.over
			if tab.icon.SetDesaturated then tab.icon:SetDesaturated(not lit) end
			tab.icon:SetAlpha(lit and 1 or 0.7)
		end
	end
end

-- sidebar items for the panels there are now
function Hub:Layout()
	local f = self.frame
	local list = self:Panels()
	self.list = list
	for i, p in ipairs(list) do
		local tab = self:Tab(i)
		local y = -(NAV_TOP + (i - 1) * NAV_H)
		tab.panel = p
		tab:ClearAllPoints()
		tab:SetPoint("TOPLEFT", f, "TOPLEFT", 8, y)
		tab:SetPoint("TOPRIGHT", f, "TOPLEFT", SIDE_W - 8, y)
		tab.label:SetText(Plain(p.opts.title or p.opts.name))
		tab.iconPath = AddonIcon(p) or "Interface\\Icons\\INV_Misc_QuestionMark"
		tab.icon:SetTexture(tab.iconPath)
		TrimIcon(tab.icon)
		tab:Show()
	end
	for i = #list + 1, #self.tabs do
		self.tabs[i].panel = nil
		self.tabs[i]:Hide()
	end
	if #list == 0 then f.empty:Show() else f.empty:Hide() end
	self:PaintTabs()
	self:Fit()
	self:OnResize()
end

-- A panel hidden from inside while docked (its addon, Escape) closes the window.
local function HookPanelHide(p)
	if p.hubHooked then return end
	p.hubHooked = true
	p.frame:HookScript("OnHide", function()
		local hub = p.dockedIn
		if hub and hub.current == p then hub:Hide() end
	end)
end

function Hub:Dock(p)
	local f, hf = p.frame, self.frame
	HookPanelHide(p)
	self.current, p.dockedIn = p, self
	p.dockW, p.dockH = self.contentW, hf:GetHeight() or HUB_H
	p.offset = 0
	p.hubSaved = { start = f:GetScript("OnDragStart"), stop = f:GetScript("OnDragStop") }
	local hub = self
	-- dragging the panel (or its rows) moves the whole window
	f:SetScript("OnDragStart", function() hub:StartDrag() end)
	f:SetScript("OnDragStop", function() hub:StopDrag() end)
	f:SetParent(hf)
	f:SetFrameStrata(hf:GetFrameStrata())
	f:SetFrameLevel(hf:GetFrameLevel() + 2)
	f:SetToplevel(false)
	-- fill the space right of the sidebar, whatever size the window is
	f:ClearAllPoints()
	f:SetPoint("TOPLEFT", hf, "TOPLEFT", SIDE_W, 0)
	f:SetPoint("BOTTOMRIGHT", hf, "BOTTOMRIGHT", 0, 0)
	f:SetSize(p.dockW, p.dockH)
	p:LayoutHeader()
	hf.close:SetFrameLevel(f:GetFrameLevel() + 20)
	hf.grip:SetFrameLevel(f:GetFrameLevel() + 20)
	local db = self:DB()
	if db then db.tab = p.opts.name end
	self:PaintTabs()
	if f:IsShown() then p:Refresh() else f:Show() end
end

function Hub:Undock(p)
	local f, o = p.frame, p.opts
	if self.current == p then self.current = nil end
	p.dockedIn, p.dockW, p.dockH, p.offset = nil, nil, nil, 0
	f:Hide()
	local saved = p.hubSaved
	p.hubSaved = nil
	if saved then
		f:SetScript("OnDragStart", saved.start)
		f:SetScript("OnDragStop", saved.stop)
	end
	f:SetParent(UIParent)
	f:SetFrameStrata(o.strata or "HIGH")
	f:SetToplevel(true)
	f:SetWidth(o.width or 320)
	p:LayoutHeader()
	lib.RestorePosition(f, o.pos, o.defPoint or "CENTER", o.defX or 0, o.defY or 0)
	self:PaintTabs()
end

-- show `which` (a panel, or its name or title) on its tab
function Hub:Select(which)
	local p = self:Find(which)
	if not p then return end
	if self.current == p then
		if not p.frame:IsShown() then p.frame:Show() end
		return
	end
	if self.current then self:Undock(self.current) end
	self:Dock(p)
end

function Hub:Open(which)
	local p = which and self:Find(which)
	if self.frame:IsShown() then
		p = p or self.current or self:Default()
		if p then self:Select(p) end
	else
		self.want = p
		self.frame:Show()
	end
end

function Hub:OnShow()
	self:ApplyScale()
	SnapAll()
	FadeIn(self.frame)
	self:Layout()
	self:ApplySize()
	local p = (self.want and self:Find(self.want)) or self:Default()
	self.want = nil
	if p then self:Select(p) end
	if self.opts.onShow then self.opts.onShow(self) end
end

function Hub:OnHide()
	self.want = nil
	if self.current then self:Undock(self.current) end
	if self.opts.onHide then self.opts.onHide(self) end
end

-- a panel made while the window is open gets its tab straight away
function Hub:Changed()
	if not self.frame:IsShown() then return end
	self:Layout()
	if self.current then self.current:Refresh() end
end

function Hub:Show(which) self:Open(which) end
function Hub:Hide() self.frame:Hide() end
function Hub:IsShown() return self.frame:IsShown() end
function Hub:Toggle(which)
	local p = which and self:Find(which)
	if self.frame:IsShown() and (not p or p == self.current) then self:Hide() else self:Open(p) end
end

-- ---------------------------------------------------------------------------
-- Minimap button (LibDataBroker launcher + LibDBIcon)
--   opts.icon      texture path
--   opts.db        table holding .hide / .minimapPos (SavedVariables)
--   opts.onClick   function(button, mouseButton)
--   opts.tooltip   function(tooltip)
-- Returns a handle with :Toggle() / :SetShown(v) / :IsShown(), or nil when the
-- broker libs are missing.
-- ---------------------------------------------------------------------------
function lib:NewMinimapButton(name, opts)
	local ldb = LibStub("LibDataBroker-1.1", true)
	local dbi = LibStub("LibDBIcon-1.0", true)
	if not (ldb and dbi) then return nil end
	local db = opts.db
	local obj = ldb:GetDataObjectByName(name) or ldb:NewDataObject(name, {
		type = "launcher",
		icon = opts.icon,
		label = opts.label or name,
		text = opts.label or name,
		OnClick = function(self, button)
			if opts.onClick then opts.onClick(self, button) end
		end,
		OnTooltipShow = function(tt)
			if opts.tooltip then opts.tooltip(tt) end
		end,
	})
	if not dbi:IsRegistered(name) then
		dbi:Register(name, obj, db)
	end
	local h = {}
	function h:SetShown(v)
		db.hide = not v
		if v then dbi:Show(name) else dbi:Hide(name) end
	end
	function h:IsShown() return not db.hide end
	function h:Toggle()
		self:SetShown(db.hide and true or false)
		return not db.hide
	end
	return h
end
