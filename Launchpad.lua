-- Launchpad: a start menu for your minimap icons.
--
-- One minimap button (or a key) opens a menu of every addon's minimap icon with
-- its name, like the Windows Start menu: pinned favourites first, then the rest
-- A-Z, with a search box. An entry does exactly what that addon's own button does
-- (left, right and middle clicks, and its tooltip on hover), because it calls the
-- addon's own LibDataBroker launcher, or the button's own click script for the
-- few addons that draw their own button.
--
-- The addons' own buttons are hidden while Launchpad is loaded, unless you keep
-- one. Their own settings are untouched: remove Launchpad and they come back.
-- This file finds the icons, hides the buttons, and holds the settings window,
-- the slash command and the Windows-key listener. Menu.lua draws the menu.

local ADDON_NAME, ns = ...
local L = {}
ns.L = L
_G.Launchpad = L

local LSP = LibStub and LibStub("LibSummaryPanel-1.0", true)
local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
local DBI = LibStub and LibStub("LibDBIcon-1.0", true)
L.LSP, L.LDB, L.DBI = LSP, LDB, DBI

-- the key binding (Bindings.xml): Options > Keybindings > AddOns > Launchpad
BINDING_HEADER_LAUNCHPAD = "Launchpad"
BINDING_NAME_LAUNCHPAD_TOGGLE = "Open the start menu"

L.ICON = "Interface\\Icons\\INV_Misc_Rune_06"
L.COLOR = "4aa3f0"
local ACCENT = "|cff" .. L.COLOR
local YELLOW = "|cffffd100"
local GREY = "|cff888888"

local API = {
	num = (C_AddOns and C_AddOns.GetNumAddOns) or GetNumAddOns,
	info = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo,
	meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata,
}
L.version = API.meta and API.meta(ADDON_NAME, "Version") or "?"

local DEFAULTS = {
	hideButtons = true, -- hide the other addons' minimap buttons
	winKey = false,     -- open the menu on the Windows key, if the game reports it
	showTalents = true, -- the talent groups in the menu's right-hand column
	showGear = true,    -- the gear sets there too
	showGame = true,    -- the game's own windows (character, spellbook, map...) as tiles at its top
}

local db  -- LaunchpadDB: account-wide
local cdb -- LaunchpadCharDB: this character's (which gear set each talent group wears)
function L.Print(msg) print(ACCENT .. "Launchpad|r " .. tostring(msg)) end
local Print = L.Print

-- text without colour codes, textures or atlases, trimmed
local function Plain(s)
	if s == nil then return "" end
	s = tostring(s):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end
L.Plain = Plain

-- ---------------------------------------------------------------------------
-- Names: an addon's title from its TOC when it's short enough, else its name
-- ---------------------------------------------------------------------------
local MAX_LABEL = 28
local addons -- lower-case folder name -> { name, title, notes }

local function AddonInfo(name)
	if not addons then
		addons = {}
		for i = 1, (API.num and API.num() or 0) do
			local folder, title, notes = API.info(i)
			if folder then addons[folder:lower()] = { name = folder, title = Plain(title), notes = notes and Plain(notes) } end
		end
	end
	return name and addons[tostring(name):lower()] or nil
end

local function Label(name, alt)
	local info = AddonInfo(name)
	if info and info.title ~= "" and #info.title <= MAX_LABEL then return info.title, info end
	alt = alt and Plain(alt)
	if alt and alt ~= "" and #alt <= MAX_LABEL then return alt, info end
	return name, info
end

-- ---------------------------------------------------------------------------
-- Hand-made minimap buttons (addons that don't use LibDBIcon)
-- ---------------------------------------------------------------------------
-- Blizzard's own minimap buttons, and others that aren't an addon's launcher
local NOT_ADDON = {
	QueueStatusMinimapButton = true, ExpansionLandingPageMinimapButton = true, GarrisonLandingPageMinimapButton = true,
	PlumberLandingPageMinimapButton = true, MiniMapBattlefieldFrame = true, MiniMapLFGFrame = true, LFGMinimapFrame = true,
	MiniMapTrackingButton = true, MiniMapTracking = true, MiniMapMailFrame = true, MinimapZoomIn = true,
	MinimapZoomOut = true, GameTimeFrame = true, TimeManagerClockButton = true, AddonCompartmentFrame = true,
	MiniMapWorldMapButton = true,
}

-- the addon a hand-made button belongs to, from its name: "FarmLog_MinimapButton" -> "FarmLog"
local function OwnerOf(frameName)
	local gpi = frameName:match("^Lib_GPI_Minimap_(.+)$")
	if gpi then return gpi end
	local owner, n = frameName:gsub("_?[Mm]ini[Mm]ap_?[Bb]utton$", "")
	if n == 0 or owner == "" then return nil end
	return owner
end
L.OwnerOf = OwnerOf

local function IsHandMade(f)
	if type(f) ~= "table" or not f.IsObjectType or not f:IsObjectType("Button") then return false end
	local name = f:GetName()
	if type(name) ~= "string" or NOT_ADDON[name] or name:find("^LibDBIcon10_") or name:find("LandingPage") then return false end
	if not OwnerOf(name) then return false end
	return (f:GetScript("OnClick") or f:GetScript("OnMouseUp")) and true or false
end

local handMade = {} -- every hand-made button seen: they can be moved off the minimap later
local function ScanHandMade()
	local function look(...)
		for i = 1, select("#", ...) do
			local f = select(i, ...)
			if not handMade[f] and IsHandMade(f) then handMade[f] = true end
		end
	end
	if Minimap and Minimap.GetChildren then look(Minimap:GetChildren()) end
	if MinimapCluster and MinimapCluster.GetChildren then look(MinimapCluster:GetChildren()) end
	-- EllesmereUI Minimap moves buttons into its flyout and lists every one it found here
	local ebs = _G._EBS_CachedAddonButtons
	if type(ebs) == "table" then look(unpack(ebs)) end
end

-- the icon of a hand-made button: its icon texture, not the round border or background
local JUNK_ID = { [136467] = true, [136430] = true, [136477] = true }
local function IsJunk(t)
	local id = t.GetTextureFileID and t:GetTextureFileID()
	if type(id) == "number" and JUNK_ID[id] then return true end
	local path = t:GetTexture()
	if type(path) == "string" then
		path = path:lower()
		if path:find("trackingborder") or path:find("minimap%-background") or path:find("zoombutton%-highlight") then return true end
	end
	return false
end

local function HandMadeIcon(f)
	local name = f:GetName()
	local t = f.icon or f.Icon or _G[name .. "Icon"] or _G[name .. "_Icon"]
	if type(t) == "table" and t.GetTexture and t:GetTexture() then return t end
	local fallback
	for _, r in ipairs({ f:GetRegions() }) do
		if type(r) == "table" and r.IsObjectType and r:IsObjectType("Texture") and r:GetTexture() and not IsJunk(r) then
			if r:GetDrawLayer() == "ARTWORK" then return r end
			fallback = fallback or r
		end
	end
	return fallback
end

-- ---------------------------------------------------------------------------
-- Addons with no minimap icon. Every loaded addon belongs in the menu, so one
-- that has no minimap button gets an entry of Launchpad's making, with the
-- addon's own icon. It opens the first of these the addon has:
--   its page under Options > AddOns (a category named after the addon)
--   its Ace3 options window (an options table registered under its name)
--   its slash command (/name, or the command its SLASH_ key names after it)
-- An addon with none of those has nothing to open, and isn't listed: libraries,
-- data packs and the like. Nor is an addon that's a part of one already in the
-- menu (EllesmereUI's modules, DBM's, an addon's _Data or _Options folder):
-- its name starts with the other's.
-- Names are compared with colour codes, spaces and punctuation taken out.
-- The list is worked out again after an addon loads; /launchpad debug shows
-- which loaded addons were left out.
-- ---------------------------------------------------------------------------
local function Norm(s)
	return (Plain(s or ""):lower():gsub("[^%w]", ""))
end

local function Ask(obj, method, ...)
	local fn = type(obj) == "table" and obj[method]
	if type(fn) ~= "function" then return nil end
	local ok, a = pcall(fn, obj, ...)
	if ok then return a end
	return nil
end

-- name -> the id of its page under Options > AddOns
local function AddonPages()
	local pages = {}
	local panel, settings = rawget(_G, "SettingsPanel"), rawget(_G, "Settings")
	if type(panel) ~= "table" then return pages end
	local list = Ask(panel, "GetAllCategories")
	if type(list) ~= "table" then list = Ask(Ask(panel, "GetCategoryList"), "GetAllCategories") end
	local addOns = type(settings) == "table" and type(settings.CategorySet) == "table" and settings.CategorySet.AddOns or nil
	for _, cat in ipairs(type(list) == "table" and list or {}) do
		local name, id, set = Ask(cat, "GetName"), Ask(cat, "GetID"), Ask(cat, "GetCategorySet")
		if type(name) == "string" and id ~= nil and (addOns == nil or set == nil or set == addOns) then pages[Norm(name)] = id end
	end
	return pages
end

-- name -> the Ace3 options table registered under it
local function AceApps()
	local apps = {}
	local reg = LibStub and LibStub("AceConfigRegistry-3.0", true)
	if type(reg) == "table" and type(reg.IterateOptionsTables) == "function" then
		pcall(function()
			for app in reg:IterateOptionsTables() do
				if type(app) == "string" then apps[Norm(app)] = app end
			end
		end)
	end
	return apps
end

-- the addon's own slash command: /name first, then one whose key is its name, then one whose key starts with it
local function CommandFor(a, b)
	local best, bestScore
	for cmd, key in pairs(L.SlashMap()) do
		local k, c = Norm((tostring(key):gsub("^ACECONSOLE_", ""))), Norm(cmd)
		local score = ((c == a or c == b) and 1) or ((k == a or k == b) and 2) or ((#a >= 4 and k:sub(1, #a) == a) and 3) or nil
		if score and (not best or score < bestScore or (score == bestScore and (#cmd < #best or (#cmd == #best and cmd < best)))) then
			best, bestScore = cmd, score
		end
	end
	return best
end

local IsLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
local extras, extrasFor -- the entries made, and how many minimap icons there were when they were
L.leftOut = {}          -- loaded addons with nothing to open (for /launchpad debug)

local function OpenPage(id)
	if InCombatLockdown and InCombatLockdown() then
		Print("the game's settings open out of combat")
		return
	end
	local settings = rawget(_G, "Settings")
	if type(settings) == "table" and type(settings.OpenToCategory) == "function" then pcall(settings.OpenToCategory, id) end
end

-- base: the entries that have a minimap icon
local function AddonEntries(base)
	if extras and not L.extraStale and extrasFor == #base then return extras end
	extras, extrasFor, L.extraStale, L.leftOut = {}, #base, nil, {}
	if not db or not IsLoaded then return extras end
	-- names already in the menu; an addon whose name starts with one is a part of it
	local have = {}
	for _, e in ipairs(base) do
		have[#have + 1] = Norm(e.name)
		have[#have + 1] = Norm(e.label)
	end
	local function Have(n)
		if n == "" then return false end
		for _, h in ipairs(have) do
			if #h >= 3 and (h == n or n:sub(1, #h) == h or (#n >= 3 and h:sub(1, #n) == n)) then return true end
		end
		return false
	end
	local pages, apps = AddonPages(), AceApps()
	-- commands an addon has added since the last look
	if L.slashStale then L.SlashMap(true) end
	local loaded = {}
	for i = 1, (API.num and API.num() or 0) do
		local folder, title = API.info(i)
		if type(folder) == "string" and folder ~= ADDON_NAME then
			local ok, on = pcall(IsLoaded, folder)
			if ok and on then loaded[#loaded + 1] = { folder = folder, n = Norm(folder), t = Norm(title) } end
		end
	end
	-- shortest names first, so an addon comes before its parts
	table.sort(loaded, function(x, y)
		if #x.n ~= #y.n then return #x.n < #y.n end
		return x.n < y.n
	end)
	for _, a in ipairs(loaded) do
		if not Have(a.n) and not Have(a.t) then
			local page = pages[a.n] or (a.t ~= "" and pages[a.t]) or nil
			local app = not page and (apps[a.n] or (a.t ~= "" and apps[a.t])) or nil
			local cmd = not page and not app and CommandFor(a.n, a.t) or nil
			if page or app or cmd then
				local label, info = Label(a.folder)
				local icon = API.meta and API.meta(a.folder, "IconTexture") or nil
				local open
				if page then
					open = function() OpenPage(page) end
				elseif app then
					open = function()
						local dialog = LibStub and LibStub("AceConfigDialog-3.0", true)
						if dialog then pcall(dialog.Open, dialog, app) end
					end
				else
					open = function() L.RunLink({ command = cmd }) end
				end
				extras[#extras + 1] = { key = "addon:" .. a.folder, name = a.folder, label = label, notes = info and info.notes,
					kind = "addon", icon = icon, open = open, page = page and true or nil,
					opens = page and "its page under Options > AddOns" or app and "its options window" or cmd }
				have[#have + 1] = a.n
			else
				L.leftOut[#L.leftOut + 1] = a.folder
			end
		end
	end
	return extras
end

-- ---------------------------------------------------------------------------
-- The entries: { key, name, label, notes, kind = "ldb" | "frame" | "addon", obj, button, iconRegion }
-- ("addon": one with no minimap icon; it has icon and open instead of a button)
-- ---------------------------------------------------------------------------
function L.Entries()
	local list, taken = {}, {}
	if DBI and DBI.GetButtonList then
		for _, name in ipairs(DBI:GetButtonList()) do
			if name ~= ADDON_NAME then
				local button = DBI:GetMinimapButton(name)
				local obj = (button and button.dataObject) or (LDB and LDB:GetDataObjectByName(name))
				if obj and obj.OnClick then
					local label, info = Label(name, obj.label)
					list[#list + 1] = { key = "dbi:" .. name, name = name, label = label, notes = info and info.notes,
						kind = "ldb", obj = obj, button = button }
				end
				if button then taken[button] = true end
			end
		end
	end
	ScanHandMade()
	for f in pairs(handMade) do
		if not taken[f] then
			local frameName = f:GetName()
			local owner = OwnerOf(frameName)
			local label, info = Label(owner)
			list[#list + 1] = { key = "frame:" .. frameName, name = owner, label = label, notes = info and info.notes,
				kind = "frame", button = f, iconRegion = HandMadeIcon(f) }
		end
	end
	-- every other loaded addon that has something to open
	for _, e in ipairs(AddonEntries(list)) do list[#list + 1] = e end
	table.sort(list, function(a, b)
		local x, y = a.label:lower(), b.label:lower()
		if x ~= y then return x < y end
		return a.key < b.key
	end)
	return list
end

-- an entry by name, title or key: exact first, then the first containing it
function L.Find(query)
	query = Plain(query):lower()
	if query == "" then return nil end
	local list = L.Entries()
	for _, e in ipairs(list) do
		if e.label:lower() == query or e.name:lower() == query or e.key:lower() == query then return e end
	end
	for _, e in ipairs(list) do
		if e.label:lower():find(query, 1, true) or e.name:lower():find(query, 1, true) then return e end
	end
end

-- Launchpad's own button, when it's on screen (menus and launched addons anchor to it)
function L.StartButton()
	local b = DBI and DBI.GetMinimapButton and DBI:GetMinimapButton(ADDON_NAME)
	if b and b.IsVisible and b:IsVisible() then return b end
end

-- do what the entry's own minimap button does for this mouse button
function L.Launch(e, mouseButton)
	mouseButton = mouseButton or "LeftButton"
	if not e then return false end
	if e.kind == "addon" then
		-- no minimap button of its own: Launchpad opens its settings
		e.open()
		return true
	end
	if e.kind == "ldb" then
		if e.obj and e.obj.OnClick then
			e.obj.OnClick(L.StartButton() or UIParent, mouseButton)
			return true
		end
		return false
	end
	local f = e.button
	local click = f:GetScript("OnClick")
	if click then click(f, mouseButton, false) return true end
	local up = f:GetScript("OnMouseUp")
	if up then up(f, mouseButton) return true end
	return false
end

-- the entry's own tooltip beside the menu row; returns what to undo in HideTip
function L.ShowTip(e, owner, point, rel, x)
	local tt = GameTooltip
	local how = "tip"
	if e.kind == "ldb" then
		local obj = e.obj
		if obj.OnTooltipShow then
			tt:SetOwner(owner, "ANCHOR_NONE")
			tt:ClearAllPoints()
			tt:SetPoint(point, owner, rel, x, 0)
			obj.OnTooltipShow(tt)
			tt:Show()
			return "tip"
		elseif obj.OnEnter then
			obj.OnEnter(owner)
			return "enter"
		end
	elseif e.kind == "addon" then
		tt:SetOwner(owner, "ANCHOR_NONE")
		tt:ClearAllPoints()
		tt:SetPoint(point, owner, rel, x, 0)
		tt:AddLine(e.label, 1, 1, 1)
		if e.notes and e.notes ~= "" then tt:AddLine(e.notes, 0.8, 0.8, 0.8, true) end
		tt:AddLine(YELLOW .. "Click|r opens " .. tostring(e.opens), 0.8, 0.8, 0.8)
		tt:Show()
		return "tip"
	else
		-- a hand-made button's own OnEnter, its tooltip moved beside the menu; its OnLeave runs on leaving
		-- even when the game wouldn't show a tooltip for the hidden button (then ours is shown instead)
		local enter = e.button:GetScript("OnEnter")
		if enter then
			enter(e.button)
			how = "frame"
			if tt:IsShown() and tt:GetOwner() == e.button then
				tt:ClearAllPoints()
				tt:SetPoint(point, owner, rel, x, 0)
				return how
			end
		end
	end
	tt:SetOwner(owner, "ANCHOR_NONE")
	tt:ClearAllPoints()
	tt:SetPoint(point, owner, rel, x, 0)
	tt:AddLine(e.label, 1, 1, 1)
	if e.notes and e.notes ~= "" then tt:AddLine(e.notes, 0.8, 0.8, 0.8, true) end
	tt:Show()
	return how
end

function L.HideTip(e, owner, how)
	if how == "enter" and e.obj and e.obj.OnLeave then
		e.obj.OnLeave(owner)
	elseif how == "frame" then
		local leave = e.button:GetScript("OnLeave")
		if leave then leave(e.button) end
	end
	GameTooltip:Hide()
end

-- ---------------------------------------------------------------------------
-- Pins and kept buttons
-- ---------------------------------------------------------------------------
function L.IsPinned(e)
	for i, k in ipairs(db.pinned) do
		if k == e.key then return i end
	end
	return nil
end

function L.SetPinned(e, on)
	local i = L.IsPinned(e)
	if on and not i then
		db.pinned[#db.pinned + 1] = e.key
	elseif not on and i then
		table.remove(db.pinned, i)
	end
	L.Changed()
end

-- does this entry keep its own minimap button?
function L.Keeps(e)
	return not db.hideButtons or (db.keep[e.key] and true or false)
end

function L.SetKeep(e, on)
	db.keep[e.key] = on and true or nil
	L.ApplyButtons()
	L.Changed()
end

function L.SetHideButtons(on)
	db.hideButtons = on and true or false
	L.ApplyButtons()
	L.Changed()
end

-- the menu and the settings window redraw after a change
function L.Changed()
	if L.RefreshMenu then L.RefreshMenu() end
	if L.panel and L.panel:IsShown() then L.panel:Refresh() end
end

-- ---------------------------------------------------------------------------
-- Hiding the other buttons. A hidden button stays hidden even when its addon
-- (or LibDBIcon) shows it again, until you keep it or turn hiding off.
-- ---------------------------------------------------------------------------
local hidden, hooked = {}, {}
local busy = false
L.hidden = hidden

local function SafeHide(f)
	if InCombatLockdown and InCombatLockdown() and f.IsProtected and f:IsProtected() then
		L.pendingApply = true
		return
	end
	busy = true
	f:Hide()
	busy = false
end

-- EllesmereUI Minimap lays out the addon buttons it believes are shown: tell it,
-- for buttons it already tracks (ones it hasn't seen yet it records as they are)
local function TellEllesmere(f, shown)
	local vis = _G._EBS_AddonVisible
	if type(vis) == "table" and vis[f] ~= nil then vis[f] = shown and true or false end
end

-- a LibDBIcon button's own "hidden" setting (the table its addon registered it with)
local function OwnHide(f)
	return (type(f.db) == "table" and f.db.hide) and true or false
end

-- hidden[f] remembers the button's own setting as Launchpad last saw it. When a hidden button is shown
-- and that setting has gone from hidden to shown, you turned its button on somewhere else (its addon's
-- options, a hub's switch): it's a kept button from then on. Any other Show is the addon redrawing its
-- button, and it stays hidden.
local function HookShow(f)
	if hooked[f] then return end
	hooked[f] = true
	hooksecurefunc(f, "Show", function(self)
		local h = hidden[self]
		if busy or not h then return end
		if h.ownHide and not OwnHide(self) and h.key and db then
			hidden[self] = nil
			db.keep[h.key] = true
			TellEllesmere(self, true)
			L.Changed()
			return
		end
		SafeHide(self)
	end)
	hooksecurefunc(f, "Hide", function(self)
		local h = hidden[self]
		if h and not busy then h.ownHide = OwnHide(self) end
	end)
end

local function HideButton(f, key)
	if not hidden[f] then hidden[f] = { shown = f:IsShown() and true or false, key = key } end
	hidden[f].ownHide = OwnHide(f)
	HookShow(f)
	if f:IsShown() then SafeHide(f) end
	TellEllesmere(f, false)
end

function L.ApplyButtons()
	if not db then return end
	local restored = {}
	for _, e in ipairs(L.Entries()) do
		local f = e.button
		if f then
			if not L.Keeps(e) then
				HideButton(f, e.key)
			elseif hidden[f] then
				local was = hidden[f].shown
				hidden[f] = nil
				if e.kind == "ldb" then
					if not (f.db and f.db.hide) and DBI then DBI:Show(e.name) end
				elseif was then
					f:Show()
				end
				restored[#restored + 1] = f
			end
		end
	end
	if #restored > 0 then
		-- Satchel hides its own addons' buttons: let it decide those again
		local satchel = _G.Satchel
		if type(satchel) == "table" and satchel.ApplyButtons then satchel.ApplyButtons() end
		for _, f in ipairs(restored) do TellEllesmere(f, f:IsShown()) end
	end
end

if DBI and DBI.RegisterCallback then
	-- an addon making its button after Launchpad loaded (most do, at login)
	DBI.RegisterCallback(L, "LibDBIcon_IconCreated", function(_, button, name)
		if name == ADDON_NAME or not db then return end
		if db.hideButtons and not db.keep["dbi:" .. name] then HideButton(button, "dbi:" .. name) end
		L.extraStale = true
		if L.RefreshMenu then L.RefreshMenu() end
	end)
end

-- For addons that manage minimap buttons themselves (a hub's switches), by LibDBIcon name:
-- is Launchpad hiding this button, and keep it on the minimap (or collect it again).
function L.HidesButton(name)
	local b = DBI and DBI.GetMinimapButton and DBI:GetMinimapButton(name)
	return (b and hidden[b]) and true or false
end

function L.KeepButton(name, on)
	if not db or type(name) ~= "string" or name == ADDON_NAME then return end
	db.keep["dbi:" .. name] = on and true or nil
	L.ApplyButtons()
	L.Changed()
end

-- ---------------------------------------------------------------------------
-- Gear sets (the game's Equipment Manager) and talent groups (WoW Forever's
-- dual spec: two spec groups, the talent window's Primary and Secondary tabs,
-- switched with a short cast; Forever has no other saved talent builds).
-- Actions: { kind = "gear" | "talent", key, label, icon, note, active, ... }
-- ---------------------------------------------------------------------------
local ES = C_EquipmentSet
local SI = C_SpecializationInfo
local NO_SET = "Nothing"

-- each class's three talent trees, in the talent window's order, by their classic tab icons
local TREE_ICONS = {
	WARRIOR = { "Ability_Warrior_SavageBlow", "Spell_Nature_BloodLust", "Ability_Warrior_DefensiveStance" },
	PALADIN = { "Spell_Holy_HolyBolt", "Spell_Holy_DevotionAura", "Spell_Holy_AuraOfLight" },
	HUNTER = { "Ability_Hunter_BeastTaming", "Ability_Marksmanship", "Ability_Hunter_SwiftStrike" },
	ROGUE = { "Ability_Rogue_Eviscerate", "Ability_BackStab", "Ability_Stealth" },
	PRIEST = { "Spell_Holy_WordFortitude", "Spell_Holy_HolyBolt", "Spell_Shadow_ShadowWordPain" },
	SHAMAN = { "Spell_Nature_Lightning", "Spell_Nature_LightningShield", "Spell_Nature_MagicImmunity" },
	MAGE = { "Spell_Holy_MagicalSentry", "Spell_Fire_FireBolt02", "Spell_Frost_FrostBolt02" },
	WARLOCK = { "Spell_Shadow_DeathCoil", "Spell_Shadow_Metamorphosis", "Spell_Shadow_RainOfFire" },
	DRUID = { "Spell_Nature_StarFall", "Ability_Racial_BearForm", "Spell_Nature_HealingTouch" },
}
local TALENT_ICON = "Interface\\Icons\\INV_Misc_Book_11"

function L.GearSets()
	local list = {}
	if not (ES and ES.GetEquipmentSetIDs and ES.GetEquipmentSetInfo) then return list end
	local ok, ids = pcall(ES.GetEquipmentSetIDs)
	for _, id in ipairs(ok and type(ids) == "table" and ids or {}) do
		local okInfo, name, icon, setID, isEquipped, numItems, _, _, numLost = pcall(ES.GetEquipmentSetInfo, id)
		if okInfo and type(name) == "string" and name ~= "" then
			local lost = tonumber(numLost) or 0
			list[#list + 1] = { kind = "gear", key = "gear:" .. name, setID = setID or id, label = name, icon = icon,
				active = isEquipped and true or false, items = tonumber(numItems) or 0, missing = lost,
				note = lost > 0 and (lost .. " missing") or nil }
		end
	end
	table.sort(list, function(a, b) return a.label:lower() < b.label:lower() end)
	return list
end

-- a gear set by name, or by part of its name unless exact (a saved link must not pick a different set)
function L.FindGearSet(name, exact)
	name = Plain(name):lower()
	if name == "" then return nil end
	local sets = L.GearSets()
	for _, s in ipairs(sets) do if s.label:lower() == name then return s end end
	if exact then return nil end
	for _, s in ipairs(sets) do if s.label:lower():find(name, 1, true) then return s end end
end

local function NumGroups()
	local ok, n = pcall(GetNumSpecGroups)
	return (ok and type(n) == "number" and n > 0) and n or 1
end

function L.ActiveGroup()
	if not (SI and SI.GetActiveSpecGroup) then return nil end
	local ok, g = pcall(SI.GetActiveSpecGroup)
	return (ok and type(g) == "number") and g or nil
end

-- a group's build: { trees = { { name, spent } x3 }, lead = index of the tree with the most points }
-- (the talents are one trait tree whose three groups are the classic trees)
local function ReadGroup(group)
	local configID = SI.GetCombatConfigIDForSpecGroup(group)
	if not configID then return nil end
	local config = C_Traits.GetConfigInfo(configID)
	local treeID = config and config.treeIDs and config.treeIDs[1]
	if not treeID then return nil end
	local groups = C_Traits.GetGroupDisplayInfoByTreeID(treeID) or {}
	table.sort(groups, function(a, b) return (a.orderIndex or 0) < (b.orderIndex or 0) end)
	local ids = {}
	for i, g in ipairs(groups) do ids[i] = g.groupID end
	local spent = {}
	for _, g in ipairs(C_Traits.GetGroupCurrencyInfo(configID, ids) or {}) do
		local c = g.currencyInfos and g.currencyInfos[1]
		if c then spent[g.traitNodeGroupID] = tonumber(c.spent) or 0 end
	end
	local trees, lead, best = {}, nil, 0
	for i, g in ipairs(groups) do
		local n = spent[g.groupID] or 0
		trees[i] = { name = g.displayName, spent = n }
		if n > best then lead, best = i, n end
	end
	if #trees == 0 then return nil end
	return { trees = trees, lead = lead }
end

-- the two talent groups once dual spec is learned (none before: there is nothing to switch to)
function L.TalentGroups()
	local list = {}
	if not (SI and SI.SetActiveSpecGroup) or NumGroups() < 2 then return list end
	local active = L.ActiveGroup()
	local _, classFile = UnitClass("player")
	local icons = classFile and TREE_ICONS[classFile]
	for g = 1, math.min(NumGroups(), 2) do
		local ok, build = pcall(ReadGroup, g)
		build = ok and build or nil
		local groupName = g == 1 and "Primary" or "Secondary"
		local lead = build and build.lead
		local points
		if build then
			local p = {}
			for i, t in ipairs(build.trees) do p[i] = tostring(t.spent) end
			points = table.concat(p, "/")
		end
		list[#list + 1] = {
			kind = "talent", key = "talent:" .. g, group = g, groupName = groupName,
			label = lead and build.trees[lead].name or (groupName .. " talents"),
			icon = (lead and icons and icons[lead]) and ("Interface\\Icons\\" .. icons[lead]) or TALENT_ICON,
			note = points, build = build, active = g == active,
		}
	end
	return list
end

function L.EquipSet(set, why)
	if not set then return false end
	if set.active then
		if not why then Print(set.label .. " is already on") end
		return true
	end
	if InCombatLockdown and InCombatLockdown() then
		L.pendingSet = set.label
		Print("putting " .. set.label .. " on when the fight ends")
		return true
	end
	local ok, result = pcall(ES.UseEquipmentSet, set.setID)
	if not ok or result == false then
		Print("couldn't put " .. set.label .. " on" .. (ok and "" or (": " .. tostring(result))))
		return false
	end
	Print("wearing " .. set.label .. (why and (" (" .. why .. ")") or "")
		.. (set.missing > 0 and ("  - " .. set.missing .. " of its items aren't in your bags (in the bank?)") or ""))
	return true
end

function L.SwitchTalents(t)
	if not t then return false end
	if t.active then
		Print("your " .. t.groupName .. " talents are already active")
		return true
	end
	if InCombatLockdown and InCombatLockdown() then
		Print("you can't change talents in combat")
		return false
	end
	if not pcall(SI.SetActiveSpecGroup, t.group) then
		Print("couldn't switch to your " .. t.groupName .. " talents")
		return false
	end
	return true
end

-- a menu item: an addon (with the mouse button), a gear set or a talent group
function L.Activate(item, mouseButton)
	if not item then return false end
	if item.kind == "gear" then return L.EquipSet(item) end
	if item.kind == "talent" then return L.SwitchTalents(item) end
	if item.kind == "link" then return L.RunLink(item) end
	if item.kind == "found" then return L.OpenFound(item) end
	return L.Launch(item, mouseButton)
end

-- a gear set or talent group's tooltip beside the menu row
function L.ShowActionTip(a, owner, point, rel, x)
	local tt = GameTooltip
	tt:SetOwner(owner, "ANCHOR_NONE")
	tt:ClearAllPoints()
	tt:SetPoint(point, owner, rel, x, 0)
	if a.kind == "found" then
		if not (a.provider.Tip and pcall(a.provider.Tip, a, tt)) then
			tt:AddLine(a.label, 1, 1, 1)
			if a.note then tt:AddLine(a.note, 0.8, 0.8, 0.8) end
		end
	elseif a.kind == "link" then
		tt:AddLine(a.label, 1, 1, 1)
		tt:AddLine(a.ownerLabel .. (a.command and ("  " .. GREY .. a.command .. "|r") or ""), 0.8, 0.8, 0.8)
	elseif a.kind == "gear" then
		-- the game's own list of the set's items, where this client has it
		local function Lines()
			local n = tt:NumLines()
			return tonumber(n) or 0
		end
		local shown = tt.SetEquipmentSet and pcall(tt.SetEquipmentSet, tt, a.setID) and Lines() > 0
		if not shown and tt.SetEquipmentSet then shown = pcall(tt.SetEquipmentSet, tt, a.label) and Lines() > 0 end
		if not shown then
			tt:AddLine(a.label, 1, 1, 1)
			tt:AddLine(a.items .. " items", 0.8, 0.8, 0.8)
		end
		if a.missing > 0 then tt:AddLine(a.missing .. " of its items aren't in your bags", 1, 0.5, 0.3) end
		tt:AddLine(a.active and "You're wearing it" or (YELLOW .. "Click|r to put it on"), 0.8, 0.8, 0.8)
	else
		tt:AddLine(a.groupName .. " talents" .. (a.active and (" " .. ACCENT .. "(active)|r") or ""), 1, 1, 1)
		for _, t in ipairs(a.build and a.build.trees or {}) do
			tt:AddDoubleLine(t.name, tostring(t.spent), 0.8, 0.8, 0.8, 1, 1, 1)
		end
		local wear = cdb and cdb.gearFor[a.group]
		if wear then tt:AddLine("Puts on " .. wear, 0.8, 0.8, 0.8) end
		if not a.active then tt:AddLine(YELLOW .. "Click|r to switch (a short cast: stand still)", 0.8, 0.8, 0.8) end
	end
	tt:Show()
end

-- a talent group's own gear set goes on when you switch to it (however you switched)
function L.OnTalentGroup()
	local g = L.ActiveGroup()
	if not g then return end
	local was = L.lastGroup
	L.lastGroup = g
	if not was or was == g or not cdb then return end
	local wear = cdb.gearFor[g]
	local set = wear and L.FindGearSet(wear, true)
	if set then L.EquipSet(set, "your " .. (g == 1 and "Primary" or "Secondary") .. " talents") end
end

-- gear sets from the settings window: save what you're wearing as a new set, update one, delete one
local function GearIcon()
	for _, slot in ipairs({ 5, 16, 1, 7 }) do
		local tex = GetInventoryItemTexture and GetInventoryItemTexture("player", slot)
		if tex then return tex end
	end
	return 134400
end

function L.NewGearSet(name)
	name = Plain(name)
	if name == "" then return false end
	if not (ES and ES.CreateEquipmentSet) then Print("this client can't make gear sets") return false end
	if L.FindGearSet(name) and L.FindGearSet(name).label:lower() == name:lower() then
		Print("there's already a gear set called " .. name)
		return false
	end
	local ok, err = pcall(ES.CreateEquipmentSet, name, GearIcon())
	if not ok then Print("couldn't make " .. name .. ": " .. tostring(err)) return false end
	Print("saved what you're wearing as " .. name)
	return true
end

function L.SaveGearSet(set)
	local ok, err = pcall(ES.SaveEquipmentSet, set.setID)
	if not ok then Print("couldn't update " .. set.label .. ": " .. tostring(err)) return false end
	Print(set.label .. " now holds what you're wearing")
	return true
end

function L.DeleteGearSet(set)
	local ok, err = pcall(ES.DeleteEquipmentSet, set.setID)
	if not ok then Print("couldn't delete " .. set.label .. ": " .. tostring(err)) return false end
	for g, wear in pairs(cdb.gearFor) do
		if wear == set.label then cdb.gearFor[g] = nil end
	end
	Print(set.label .. " deleted")
	return true
end

-- ---------------------------------------------------------------------------
-- The game's own windows, as tiles in the menu. On WoW Forever, opening the
-- character sheet, spellbook or talents from addon code taints them (secret
-- values then break Blizzard's own code), so a tile is a secure button that
-- clicks the game's own micro menu button for you (Menu.lua), and a character
-- tab is a secure /click macro: the micro button, then the tab. Only windows
-- addons may open themselves (map, calendar, macros, AddOns) are plain calls.
-- Secure buttons can't change in combat, so the tiles work out of combat only.
--   click: the first of these buttons that exists (EllesmereUI's routes first:
--          they open its classic spellbook and talents while those are on)
--   tab:   that window opened on the tab whose title holds one of these words
--   call:  a plain function, with can() saying whether this client has it
-- A window this client doesn't have (no button, no tab) gets no tile.
-- ---------------------------------------------------------------------------
local function I(name) return "Interface\\Icons\\" .. name end
local GAME = {
	{ key = "character", label = "Character", icon = "portrait", click = { "CharacterMicroButton" } },
	{ key = "reputation", label = "Reputation", icon = I("INV_Misc_Token_ArgentDawn"), micro = "CharacterMicroButton",
		tabFrame = "CharacterFrame", tab = { "reputation" } },
	{ key = "skills", label = "Skills", icon = I("INV_Sword_04"), micro = "CharacterMicroButton", tabFrame = "CharacterFrame",
		tab = { "skill" } },
	{ key = "pvp", label = "PvP", icon = "pvp", micro = "CharacterMicroButton", tabFrame = "CharacterFrame",
		tab = { "honor", "pvp", "player vs" } },
	{ key = "currency", label = "Currency", icon = I("INV_Misc_Coin_01"), micro = "CharacterMicroButton",
		tabFrame = "CharacterFrame", tab = { "currenc", "token" } },
	{ key = "spellbook", label = "Spellbook", icon = I("INV_Misc_Book_09"),
		click = { "EUI_SpellbookRoute", "SpellbookMicroButton", "PlayerSpellsMicroButton" } },
	{ key = "talents", label = "Talents", icon = I("Ability_Marksmanship"), click = { "EUI_TalentsRoute", "TalentMicroButton" } },
	{ key = "professions", label = "Professions", icon = I("Trade_BlackSmithing"), click = { "ProfessionMicroButton" } },
	{ key = "quests", label = "Quests", icon = I("INV_Misc_Book_08"), click = { "QuestLogMicroButton" } },
	{ key = "map", label = "Map", icon = I("INV_Misc_Map_01"), click = { "WorldMapMicroButton" },
		can = function() return ToggleWorldMap ~= nil end, call = function() ToggleWorldMap() end },
	{ key = "achievements", label = "Achievements", icon = I("Achievement_General"),
		icons = { I("Achievement_Level_60"), I("INV_Misc_Trophy_Argent"), I("INV_Jewelry_Talisman_07") },
		click = { "AchievementMicroButton" } },
	{ key = "statistics", label = "Statistics", icon = I("INV_Misc_Note_04"), micro = "AchievementMicroButton",
		tabFrame = "AchievementFrame", tab = { "statistic" } },
	{ key = "collections", label = "Collections", icon = I("Ability_Mount_RidingHorse"), click = { "CollectionsMicroButton" } },
	{ key = "friends", label = "Friends", icon = I("Spell_Holy_PrayerOfSpirit"),
		click = { "QuickJoinToastButton", "FriendsMicroButton", "SocialsMicroButton" },
		can = function() return ToggleFriendsFrame ~= nil end, call = function() ToggleFriendsFrame() end },
	{ key = "guild", label = "Guild", icon = I("INV_Shirt_GuildTabard_01"), click = { "GuildMicroButton" },
		can = function() return ToggleGuildFrame ~= nil end, call = function() ToggleGuildFrame() end },
	{ key = "groups", label = "Groups", icon = I("INV_Misc_GroupNeedMore"), click = { "LFDMicroButton", "LFGMicroButton" } },
	{ key = "legacy", label = "Legacy", icon = I("INV_Misc_Book_06"), click = { "LegacyMicroButton" } },
	{ key = "calendar", label = "Calendar", icon = I("INV_Misc_PocketWatch_01"),
		can = function() return ToggleCalendar ~= nil end, call = function() ToggleCalendar() end },
	{ key = "macros", label = "Macros", icon = I("INV_Misc_Note_01"),
		can = function() return ShowMacroFrame ~= nil end, call = function() ShowMacroFrame() end },
	{ key = "addons", label = "AddOns", icon = I("Trade_Engineering"),
		can = function() return AddonList ~= nil end, call = function() ToggleFrame(AddonList) end },
	{ key = "menu", label = "Menu", icon = I("INV_Misc_Gear_01"), click = { "MainMenuMicroButton" },
		can = function() return GameMenuFrame ~= nil end, call = function() ToggleFrame(GameMenuFrame) end },
	{ key = "help", label = "Help", icon = I("INV_Misc_QuestionMark"), click = { "HelpMicroButton" } },
}
L.GAME = GAME

-- A tile's icon: the first of these the client has the art for. Not every client has every icon
-- (a missing one draws as nothing), and GetFileIDFromPath says which exist. Where the client
-- can't say, the first is taken as it always was.
function L.FirstIcon(icon, others)
	if type(icon) ~= "string" or not GetFileIDFromPath then return icon end
	local list = { icon }
	for _, other in ipairs(type(others) == "table" and others or {}) do list[#list + 1] = other end
	for _, path in ipairs(list) do
		local ok, id = pcall(GetFileIDFromPath, path)
		if ok and id then return path end
	end
	return nil
end

-- the art of the game's own button for a window (its micro menu button), when no icon will do
function L.ButtonArt(tex, w)
	local b = w and w.frame
	local art = type(b) == "table" and b.GetNormalTexture and b:GetNormalTexture()
	if type(art) ~= "table" then return false end
	local atlas = art.GetAtlas and art:GetAtlas()
	if type(atlas) == "string" and atlas ~= "" and tex.SetAtlas then
		tex:SetAtlas(atlas)
		tex:SetTexCoord(0, 1, 0, 1)
		return true
	end
	local file = art.GetTexture and art:GetTexture()
	if file then
		tex:SetTexture(file)
		if art.GetTexCoord then tex:SetTexCoord(art:GetTexCoord()) end
		return true
	end
	return false
end

-- more words that find a window in the menu's search (its name finds it too)
local WORDS = {
	character = "char paper doll equipment", reputation = "rep factions standing", skills = "weapon skills",
	pvp = "honor battleground bg", currency = "tokens money", spellbook = "spells abilities book",
	talents = "talent tree", professions = "trade tradeskill crafting", quests = "quest log",
	map = "world map", achievements = "achieve", statistics = "stats", collections = "mounts pets toys",
	friends = "social who", guild = "roster", groups = "lfg lfd dungeon finder group finder",
	calendar = "events", macros = "macro", addons = "addon list",
	menu = "game menu escape options settings interface logout exit quit", help = "support ticket gm",
}

local function FirstButton(names)
	for _, n in ipairs(names or {}) do
		local f = _G[n]
		if type(f) == "table" and f.Click then return f, n end
	end
end

-- the index of a window's tab whose title holds one of the words (it must be showing)
local function TabIndex(frameName, words)
	for i = 1, 12 do
		local t = _G[frameName .. "Tab" .. i]
		if type(t) == "table" and t.GetText and (not t.IsShown or t:IsShown()) then
			local text = tostring(t:GetText() or ""):lower()
			for _, w in ipairs(words) do
				if text ~= "" and text:find(w, 1, true) then return i end
			end
		end
	end
end

-- every window this client has, in order: { key, label, icon, mode = "click" | "tab" | "call", ... }
function L.GameWindows(all)
	local list = {}
	for _, d in ipairs(GAME) do
		local w = { kind = "window", key = d.key, label = d.label, icon = d.icon, words = WORDS[d.key], def = d }
		if d.tab then
			local micro = FirstButton({ d.micro })
			local index = micro and TabIndex(d.tabFrame, d.tab)
			if index then w.mode, w.micro, w.tabIndex = "tab", d.micro, index end
		elseif d.click and FirstButton(d.click) then
			w.mode, w.frame, w.frameName = "click", FirstButton(d.click)
		elseif d.call and d.can and d.can() then
			w.mode = "call"
		end
		if w.mode and (all or not db.hideGame[d.key]) then list[#list + 1] = w end
	end
	return list
end

-- a tab tile's macro, as things stand: open the window on that tab, switch to the tab, or close it
function L.TabMacro(w)
	local frame = _G[w.def.tabFrame]
	local shown = type(frame) == "table" and frame.IsShown and frame:IsShown()
	local selected = shown and (frame.selectedTab or (PanelTemplates_GetSelectedTab and PanelTemplates_GetSelectedTab(frame)))
	local tab = "/click " .. w.def.tabFrame .. "Tab" .. w.tabIndex
	if shown and selected == w.tabIndex then return "/click " .. w.micro end
	if shown then return tab end
	return "/click " .. w.micro .. "\n" .. tab
end

-- ---------------------------------------------------------------------------
-- Deep links: straight to a page inside an addon (Bazaar's Crafting view,
-- FojjiCore's Codex...). A link runs the addon's own slash command, so nothing
-- in the addon changes, and it only shows while that command exists (the addon
-- is loaded). Found by the menu's search ("craft", "bazaar deals"), and in an
-- addon's jump list (the arrow on its row). Yours come from the settings window
-- ("Name = /command"), and other addons can add theirs with Launchpad.AddLinks.
-- Each: { owner (its minimap icon's name), label, command, more words for search }
-- ---------------------------------------------------------------------------
local BUILTIN_LINKS = {
	{ "Bazaar", "Your items", "/bazaar mine", "bags sell post advice" },
	{ "Bazaar", "What sells", "/bazaar market", "market prices top sellers" },
	{ "Bazaar", "Crafting", "/bazaar craft", "craft profit recipes mats" },
	{ "Bazaar", "Deals", "/bazaar deals", "flips cheap bargains" },
	{ "Bazaar", "Movers", "/bazaar movers", "prices rising falling trends" },
	{ "Bazaar", "Guild sellers", "/bazaar guild", "guildies" },
	{ "Bazaar", "Settings", "/bazaar options", "options config" },
	{ "Chronicle", "Feed", "/chron toggle", "cards events" },
	{ "Chronicle", "Journey", "/chron journey", "journal book story" },
	{ "Chronicle", "Summary", "/chron summary", "stats settings" },
	{ "DropTracker", "Summary", "/drops show", "drops loot settings" },
	{ "DropTracker", "Drop browser", "/drops browse", "npc loot table drops" },
	{ "DropTracker", "New farming session", "/drops session", "reset farm" },
	{ "FarmLog", "Log", "/fl s", "farm loot gold per hour gph" },
	{ "FarmLog", "HUD", "/fl hud", "farm gold per hour" },
	{ "FarmLog", "Black Lotus log", "/fl bl", "lotus herbs" },
	{ "FarmLog", "Settings", "/fl", "options config" },
	{ "HookAndCook", "Guide", "/hook guide", "fishing cooking steps" },
	{ "HookAndCook", "Kitchen", "/hook kitchen", "cooking recipes stats" },
	{ "HookAndCook", "Tracker", "/hook tracker", "hud step" },
	{ "HookAndCook", "Settings", "/hook settings", "options config" },
	{ "Whereabouts", "Guild", "/where", "guildies online zones" },
	{ "Whereabouts", "Move log", "/where log", "moves zones" },
	{ "Whereabouts", "Settings", "/where settings", "options config alerts" },
	{ "Errand", "Ready to hand in", "/errand ready", "quests turn in" },
	{ "Errand", "Turn-in route", "/errand route", "quests path arrow" },
	{ "Errand", "Settings", "/errand settings", "options config" },
	{ "Sweep", "Destroyed log", "/sweep log", "bags trash" },
	{ "Sweep", "Quest items", "/sweep quests", "bags" },
	{ "Sweep", "Settings", "/sweep settings", "options config" },
	{ "Chime", "Settings", "/chime show", "options config real" },
	{ "Chime", "Test the card", "/chime test", "sound" },
	{ "Bloom", "Settings", "/bloom show", "options config hots" },
	{ "LingoMute", "Settings", "/lingo show", "options config language chat" },
	{ "LingoMute", "Last hidden message", "/lingo last", "chat filtered" },
	{ "Herald", "Share quests", "/herald share", "party group" },
	{ "Satchel", "All settings", "/satchel", "options config addons" },
	{ "Satchel", "Tray", "/satchel tray", "icons" },
	{ "FojjiCore", "Professions", "/fc prof", "profession guide levelling recipes" },
	{ "FojjiCore", "Profession cooldowns", "/fc cd", "transmute mooncloth" },
	{ "FojjiCore", "Guild professions", "/fc guild", "crafters recipes" },
	{ "FojjiCore", "Codex", "/fc codex", "database items" },
	{ "FojjiCore", "BiS Manager", "/fc bis", "best in slot gear plan" },
	{ "FojjiCore", "Dungeon Journal", "/fc dj", "dungeons bosses routes" },
	{ "FojjiCore", "Dungeon quests", "/fc dj quests", "dungeons" },
	{ "FojjiCore", "Group XP", "/fc dj xp", "experience party" },
	{ "FojjiCore", "Campfires", "/fc dj camp", "fire cooking" },
	{ "FojjiCore", "Gold per hour", "/fc gold", "gph farm" },
	{ "FojjiCore", "Guides", "/fc guides", "levelling" },
	{ "FojjiCore", "Exploration", "/fc explore", "zones discover" },
	{ "FojjiCore", "Talent templates", "/fc talents", "builds" },
	{ "FojjiCore", "Games", "/fc games", "fun" },
	{ "FojjiCore", "Battlegrounds", "/fc bg", "pvp" },
	{ "FojjiCore", "Speedrun timer", "/fc speedrun", "timer" },
	{ "FojjiCore", "News", "/fc news", "whats new" },
	{ "Questie", "My Journey", "/questie journey", "journal history quests" },
	{ "Questie", "Tracker", "/questie tracker", "quests" },
	{ "Questie", "Settings", "/questie", "options config" },
	{ "NovaInstanceTracker", "Instance log", "/nit", "lockouts dungeons" },
	{ "NovaInstanceTracker", "Trade log", "/nit trades", "money gold" },
	{ "NovaInstanceTracker", "Settings", "/nit config", "options" },
	{ "Launchpad", "Settings", "/launchpad options", "start menu options config" },
}
local extraLinks = {} -- from other addons: Launchpad.AddLinks

-- which slash command runs which handler (lower-case "/bazaar" -> its SlashCmdList key), read from the
-- SLASH_<KEY>n globals. On WoW Forever SlashCmdList can only be indexed by key: walking it with pairs()
-- finds none of the addons' commands. Walking every global takes a moment, so the menu asks again only
-- after an addon has loaded (L.slashStale), not each time it opens.
local slashMap
function L.SlashMap(refresh)
	if slashMap and not refresh then return slashMap end
	slashMap = {}
	L.slashStale = nil
	for k, v in pairs(_G) do
		if type(v) == "string" and type(k) == "string" and k:byte(1) == 83 then -- "S"
			local key = k:match("^SLASH_(.-)%d+$")
			if key then slashMap[v:lower()] = key end
		end
	end
	return slashMap
end

-- the handler behind a command, what follows the command, and the command itself
local function SlashOf(command)
	local cmd, rest = tostring(command or ""):match("^%s*(/%S+)%s*(.-)%s*$")
	if not cmd then return nil end
	-- the game's own lookup holds the commands typed so far, where the client leaves it reachable
	local hash = rawget(_G, "hash_SlashCmdList")
	local fn = type(hash) == "table" and hash[cmd:upper()] or nil
	if type(fn) ~= "function" then
		local key = L.SlashMap()[cmd:lower()]
		fn = key and SlashCmdList[key] or nil
	end
	return type(fn) == "function" and fn or nil, rest or "", cmd
end

-- another addon's links: Launchpad.AddLinks("MyAddon", { { label = "Options", command = "/myaddon config", words = "..." } })
-- (or run = function() ... end instead of a command)
function L.AddLinks(owner, list)
	if type(owner) ~= "string" or type(list) ~= "table" then return end
	extraLinks[owner] = list
	if L.RefreshMenu then L.RefreshMenu() end
end

-- the icon of a link's addon: its minimap icon's entry, or its TOC icon
local function OwnerLook(owner, byName)
	local entry = byName and byName[owner]
	local info = AddonInfo(owner)
	local label = entry and entry.label or (info and info.title ~= "" and #info.title <= MAX_LABEL and info.title) or owner
	local icon = API.meta and API.meta(owner, "IconTexture")
	return label, entry, icon
end

-- every link whose command exists: { kind = "link", key, owner, ownerLabel, label, command, words, iconEntry, icon }
function L.Links()
	local list, byName = {}, {}
	for _, e in ipairs(L.Entries()) do byName[e.name] = e end
	local function add(owner, label, command, words, run, custom)
		if type(label) ~= "string" or label == "" then return end
		if not run and not SlashOf(command) then return end
		local ownerLabel, entry, icon = OwnerLook(owner or "", byName)
		if custom and not owner then ownerLabel, entry, icon = "Your link", nil, nil end
		list[#list + 1] = {
			kind = "link", key = "link:" .. tostring(owner) .. ":" .. label, owner = owner, ownerLabel = ownerLabel,
			label = label, command = command, words = words, run = run, custom = custom,
			iconEntry = entry, icon = icon or L.ICON, note = ownerLabel,
		}
	end
	for _, l in ipairs(BUILTIN_LINKS) do add(l[1], l[2], l[3], l[4]) end
	for owner, links in pairs(extraLinks) do
		for _, l in ipairs(links) do add(owner, l.label, l.command, l.words, l.run) end
	end
	for _, l in ipairs(db.links) do add(nil, l.label, l.command, nil, nil, true) end
	return list
end

-- an addon's jump list: its links, in their order
function L.LinksFor(entry)
	local out = {}
	if not entry then return out end
	for _, l in ipairs(L.Links()) do
		if l.owner == entry.name then out[#out + 1] = l end
	end
	return out
end

function L.RunLink(link)
	if not link then return false end
	if link.run then
		link.run()
		return true
	end
	local fn, rest, cmd = SlashOf(link.command)
	if not fn then
		Print("there's no " .. tostring(cmd or link.command) .. " command (is its addon turned on?)")
		return false
	end
	fn(rest, DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.editBox)
	return true
end

-- your own links, from the settings window: "Name = /command"
function L.AddCustomLink(text)
	local label, command = tostring(text or ""):match("^%s*(.-)%s*=%s*(/.-)%s*$")
	if not label or label == "" or not command then
		Print("a link is a name and a command: Auction shopping = /tsm shop")
		return false
	end
	for _, l in ipairs(db.links) do
		if l.label:lower() == label:lower() then
			l.command = command
			Print("link " .. label .. " now runs " .. command)
			L.Changed()
			return true
		end
	end
	db.links[#db.links + 1] = { label = label, command = command }
	-- a command not known yet may have been added since the last look
	if not SlashOf(command) then L.SlashMap(true) end
	Print("link added: " .. label .. " runs " .. command .. (SlashOf(command) and "" or " (there's no such command yet: it shows once there is)"))
	L.Changed()
	return true
end

function L.RemoveCustomLink(label)
	for i, l in ipairs(db.links) do
		if l.label == label then
			table.remove(db.links, i)
			L.Changed()
			return true
		end
	end
	return false
end

-- ---------------------------------------------------------------------------
-- Other addons' searches: the menu's search asks them too, and a result opens
-- in that addon. (Settings, the game's and your addons', are searched the same
-- way: SettingsSearch.lua.) ItemTree is the first: its "search everything" (items,
-- creatures, quests, vendors, zones, nodes, sets), the very search its own box
-- runs, and a pick opens its window on that page as a pick from its own list
-- does. Another addon can add one: Launchpad.AddSearchProvider{ name, label,
-- Ready(), Search(query) -> results, Open(result), Icon(result, texture),
-- Tip(result, tooltip) }; a result needs a label, and may have display (the
-- label coloured) and note (what it is, drawn dim at the right).
-- ---------------------------------------------------------------------------
local providers = {}
L.providers = providers
L.SEARCH_MIN = 3 -- letters before other addons are asked

function L.AddSearchProvider(p)
	if type(p) ~= "table" or type(p.name) ~= "string" or type(p.Search) ~= "function" or type(p.Open) ~= "function" then return end
	-- asked in order (p.order, 50 unless it says), then as they were added
	for i, q in ipairs(providers) do
		if q.name == p.name then
			p.seq = q.seq
			providers[i] = p
			return
		end
	end
	p.seq = #providers + 1
	providers[#providers + 1] = p
	table.sort(providers, function(a, b)
		local x, y = tonumber(a.order) or 50, tonumber(b.order) or 50
		if x ~= y then return x < y end
		return a.seq < b.seq
	end)
end

-- a provider that's there, ready and not turned off in the settings
function L.ProviderOn(p)
	if not p or (db and db.providerOff[p.name]) then return false end
	if p.Ready then
		local ok, ready = pcall(p.Ready)
		return ok and ready and true or false
	end
	return true
end

function L.ProvidersOn()
	for _, p in ipairs(providers) do
		if L.ProviderOn(p) then return true end
	end
	return false
end

-- every provider's results for a query: { kind = "found", provider, label, display, note, group, ... }
-- more: addon name -> kind -> extra rows asked for through its "+N more" rows (a result with more = kind)
function L.SearchProviders(query, more)
	local out = {}
	for _, p in ipairs(providers) do
		if L.ProviderOn(p) then
			local ok, list = pcall(p.Search, query, more and more[p.name] or nil)
			if ok and type(list) == "table" then
				for _, r in ipairs(list) do
					if type(r) == "table" and type(r.label) == "string" and r.label ~= "" then
						r.kind, r.provider = "found", p
						out[#out + 1] = r
					end
				end
			end
		end
	end
	return out
end

function L.OpenFound(r)
	if not (r and r.provider) or r.more then return false end
	r.provider.Open(r)
	return true
end

-- ItemTree, through its own search and open (ItemTree.UI.Frame: SearchAll, SearchModel, OpenPicked)
local itRequested = false
-- its rows say what they are in row.group; items are split further by their class, so recipes get
-- a heading of their own. The headings come out in IT_ORDER, each in ItemTree's own order (best match first).
local IT_GROUPS = { item = "Items", creature = "NPCs", quest = "Quests", vendor = "Vendors", zone = "Zones",
	node = "Nodes", set = "Sets", trainer = "Trainers" }
local IT_ORDER = { Items = 1, Recipes = 2, NPCs = 3, Quests = 4, Vendors = 5, Zones = 6, Nodes = 7, Sets = 8, Trainers = 9 }
local IT_SKIP = { hint = true, trainerkind = true }
local ITEM_CLASS = { [0] = "Consumable", [1] = "Container", [2] = "Weapon", [4] = "Armour", [5] = "Reagent",
	[6] = "Projectile", [7] = "Trade goods", [9] = "Recipe", [11] = "Quiver", [12] = "Quest item", [13] = "Key",
	[15] = "Miscellaneous" }
local RECIPE_CLASS = 9

-- an item's class from ItemTree's quick look at it (Data:ItemGlance: its names table only), or nil
local function ItemClass(it, id)
	local data = type(it) == "table" and it.Data
	if type(data) ~= "table" or type(data.ItemGlance) ~= "function" then return nil end
	local ok, glance = pcall(data.ItemGlance, data, id)
	return ok and type(glance) == "table" and tonumber(glance.class) or nil
end
local function ItemTreeFrame()
	local it = rawget(_G, "ItemTree")
	local ui = type(it) == "table" and it.UI
	local f = type(ui) == "table" and ui.Frame
	if type(f) == "table" and type(f.SearchAll) == "function" and type(f.SearchModel) == "function"
		and type(f.OpenPicked) == "function" then
		return f, it
	end
end

L.AddSearchProvider({
	name = "ItemTree", label = "ItemTree",
	Ready = function()
		if not ItemTreeFrame() then return false end
		-- its data is a second addon it loads at login; ask for it once if it isn't there yet
		local api = rawget(_G, "ItemTreeAPI")
		if type(api) == "table" and type(api.IsReady) == "function" then
			local ok, ready = pcall(api.IsReady)
			if ok and not ready and not itRequested and type(api.RequestData) == "function" then
				itRequested = true
				pcall(api.RequestData)
			end
			return ok and ready and true or false
		end
		return true
	end,
	Search = function(query, more)
		local f, it = ItemTreeFrame()
		-- "search everything" whatever ItemTree's own setting says: the menu is asked for anything.
		-- more: kind -> extra rows, as ItemTree's own "+N more" rows ask for them
		local rows = f.SearchModel(f.SearchAll(query, nil, true, more))
		local out = {}
		for _, row in ipairs(type(rows) == "table" and rows or {}) do
			if type(row) ~= "table" or row.fill or row.hint or IT_SKIP[row.group] or row.kind == "hint" then
				-- a hint or a filler row: nothing to open
			elseif row.more then
				-- ItemTree holds rows of this kind back: "+23 more creatures" asks for them
				if type(row.name) == "string" and row.name ~= "" then
					out[#out + 1] = { label = row.name, more = row.more, moreCount = tonumber(row.moreCount) or 0,
						asset = row.asset, group = IT_GROUPS[row.more] or IT_GROUPS[row.group] }
				end
			elseif (row.key ~= nil or row.id ~= nil) and type(row.name) == "string" and row.name ~= "" then
				local display = row.name
				local q = tonumber(row.quality)
				local colors = rawget(_G, "ITEM_QUALITY_COLORS")
				if row.id and q and type(colors) == "table" and colors[q] and colors[q].hex then
					display = colors[q].hex .. row.name .. "|r"
				end
				-- under a heading of its kind; what it is exactly, dim at the right
				local group = IT_GROUPS[row.group] or (row.id and "Items") or nil
				local note = type(row.idText) == "string" and row.idText ~= "" and row.idText or nil
				if row.id then
					local class = ItemClass(it, row.id)
					if class == RECIPE_CLASS then group = "Recipes" end
					note = row.questItem and "Quest item" or (class and ITEM_CLASS[class]) or "Item"
				end
				out[#out + 1] = { label = row.name, display = display, key = row.key, itemId = row.id,
					note = note or "ItemTree", asset = row.asset, iconFile = row.iconFile, group = group }
			end
		end
		-- kinds in a fixed order, each keeping ItemTree's order
		for i, r in ipairs(out) do r.rank = (IT_ORDER[r.group] or 99) * 10000 + i end
		table.sort(out, function(a, b) return a.rank < b.rank end)
		return out
	end,
	Open = function(r)
		local f = ItemTreeFrame()
		if f and r.key ~= nil then f.OpenPicked(r.key, { restore = false }) end
	end,
	-- what a shift-click sends to chat (or the auction house, or wherever links go): an item's
	-- link, a quest's where the game has one, otherwise the name
	Link = function(r)
		if r.itemId then
			local get = (C_Item and C_Item.GetItemInfo) or rawget(_G, "GetItemInfo")
			if type(get) == "function" then
				local ok, _, link = pcall(get, r.itemId)
				if ok and type(link) == "string" and link ~= "" then return link end
			end
			-- an item the game hasn't loaded yet: the link written out, in its quality colour
			local colour = type(r.display) == "string" and r.display:match("^(|c%x%x%x%x%x%x%x%x)") or "|cffffffff"
			return colour .. "|Hitem:" .. r.itemId .. "::::::::::::::::::|h[" .. r.label .. "]|h|r"
		end
		local quest = type(r.key) == "string" and tonumber(r.key:match("^quest:(%d+)$"))
		local questLink = rawget(_G, "GetQuestLink")
		if quest and type(questLink) == "function" then
			local ok, link = pcall(questLink, quest)
			if ok and type(link) == "string" and link ~= "" then return link end
		end
		return r.label
	end,
	Icon = function(r, tex)
		local it = rawget(_G, "ItemTree")
		local A = type(it) == "table" and it.Assets or nil
		if r.itemId then
			tex:SetTexture((A and A.ItemIcon and A.ItemIcon(r.itemId)) or 134400)
			tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		elseif r.iconFile then
			tex:SetTexture(r.iconFile)
			tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		elseif r.asset and A and A.Apply then
			A.Apply(tex, r.asset)
		else
			tex:SetTexture(L.ICON)
		end
	end,
	Tip = function(r, tt)
		if r.more then
			tt:AddLine(r.label, 1, 1, 1)
			tt:AddLine(YELLOW .. "Click|r to list more of them here", 0.8, 0.8, 0.8)
			return
		end
		-- an item: the game's own tooltip (ItemTree's lines on it too)
		if r.itemId and tt.SetItemByID then
			tt:SetItemByID(r.itemId)
		else
			tt:AddLine(r.label, 1, 1, 1)
			if r.note then tt:AddLine(r.note, 0.8, 0.8, 0.8) end
		end
		tt:AddLine(YELLOW .. "Click|r to open it in ItemTree", 0.8, 0.8, 0.8)
		tt:AddLine(YELLOW .. "Shift-click|r to link it in chat", 0.8, 0.8, 0.8)
	end,
})

-- ItemTree as the search sees it: "on", "off" (installed, not loaded) or "missing"
function L.ItemTreeState()
	if ItemTreeFrame() then return "on" end
	return AddonInfo("ItemTree") and "off" or "missing"
end

-- a line for the end of the search results when part of the search is missing, or nil
function L.SearchHint()
	if not db or db.providerOff.ItemTree then return nil end
	local state = L.ItemTreeState()
	if state == "missing" then return "Install ItemTree to search items, NPCs and quests" end
	if state == "off" then return "Turn ItemTree on to search items, NPCs and quests" end
	return nil
end

-- a plain-call tile's function (out of combat; the tiles hide in combat anyway)
function L.CallWindow(w)
	if InCombatLockdown and InCombatLockdown() then return false end
	local ok, err = pcall(w.def.call)
	if not ok then Print("couldn't open " .. w.label .. ": " .. tostring(err)) end
	return ok
end

-- ---------------------------------------------------------------------------
-- The Windows key: WoW's key bindings can't take it, so a listener that passes
-- every key on watches for it. Off by default; /launchpad keytest shows whether
-- the game reports it at all (Windows usually keeps that key to itself).
-- ---------------------------------------------------------------------------
local WIN_KEYS = { LMETA = true, RMETA = true, LWIN = true, RWIN = true, LSUPER = true, RSUPER = true }
L.WIN_KEYS = WIN_KEYS
local keyFrame

local function KeyFrame()
	if keyFrame then return keyFrame end
	keyFrame = CreateFrame("Frame", "LaunchpadKeyListener", UIParent)
	keyFrame:SetScript("OnKeyDown", function(self, key)
		if self.testUntil and GetTime() <= self.testUntil then
			Print("key: " .. YELLOW .. tostring(key) .. "|r"
				.. (WIN_KEYS[key] and "  - that's the Windows key: /launchpad winkey makes it open the menu" or ""))
		end
		if db and db.winKey and WIN_KEYS[key] then L.ToggleMenu("key") end
	end)
	L.keyFrame = keyFrame
	return keyFrame
end

function L.UpdateKeyFrame()
	local testing = keyFrame and keyFrame.testUntil and GetTime() <= keyFrame.testUntil
	local want = (db and db.winKey) or testing
	if not want and not keyFrame then return end
	if InCombatLockdown and InCombatLockdown() then
		L.pendingKey = true
		return
	end
	local f = KeyFrame()
	f:EnableKeyboard(want and true or false)
	if f.SetPropagateKeyboardInput then f:SetPropagateKeyboardInput(true) end
end

function L.SetWinKey(on)
	db.winKey = on and true or false
	L.UpdateKeyFrame()
	L.Changed()
end

function L.KeyTest(secs)
	secs = secs or 15
	local f = KeyFrame()
	f.testUntil = GetTime() + secs
	L.UpdateKeyFrame()
	Print("for " .. secs .. " seconds, every key you press is named here. Press the Windows key: if no line appears for it,"
		.. " the game never sees that key, so bind another one (Options > Keybindings > AddOns > Launchpad).")
	C_Timer.After(secs + 0.1, function()
		if f.testUntil and GetTime() > f.testUntil then
			f.testUntil = nil
			L.UpdateKeyFrame()
			Print("key test over")
		end
	end)
end

-- ---------------------------------------------------------------------------
-- Settings window and minimap button
-- ---------------------------------------------------------------------------
local function KeyText()
	local key = GetBindingKey and GetBindingKey("LAUNCHPAD_TOGGLE")
	if not key then return nil end
	return (GetBindingText and GetBindingText(key)) or key
end
L.KeyText = KeyText

-- an inline icon for text: Interface\Icons art is cropped like the menu crops it
local function IconText(e)
	local tex, crop
	if e.kind == "ldb" then
		tex = e.obj.icon
	elseif e.kind == "addon" then
		tex = e.icon or L.ICON
	elseif e.iconRegion then
		tex = e.iconRegion:GetTexture()
	end
	if not tex then return "" end
	crop = type(tex) == "string" and tex:lower():find("^interface[\\/]icons[\\/]") ~= nil
	return "|T" .. tostring(tex) .. (crop and ":16:16:0:0:64:64:5:59:5:59|t " or ":16:16|t ")
end
L.IconText = IconText

local grid = {
	cols = {
		{ title = "Addon", flex = true },
		{ title = "Menu", w = 60, align = "CENTER", tip = "Pinned entries sit at the top of the menu" },
		{ title = "Minimap", w = 60, align = "CENTER", tip = "Whether it keeps its own minimap button" },
		{ title = "Options", w = 78, align = "CENTER",
			tip = "Read this addon's options so the search can list them. Click: read them. Right-click: forget them." },
	},
}

-- Which column of a table row the mouse is over (1 = the first). The table is the settings
-- library's: it keeps where each column sits on the grid it was given, and the row under the
-- mouse is the frame that has the mouse. nil when the client won't say.
function L.ClickedColumn(g)
	local pos = type(g) == "table" and g._pos
	local foci = GetMouseFoci and GetMouseFoci()
	local row = type(foci) == "table" and foci[1] or (GetMouseFocus and GetMouseFocus()) or nil
	if type(pos) ~= "table" or type(row) ~= "table" or type(row.GetLeft) ~= "function" then return nil end
	local left, scale, x = row:GetLeft(), row:GetEffectiveScale(), GetCursorPosition()
	if not (left and x and scale) or scale <= 0 then return nil end
	x = x / scale - left
	for i, p in ipairs(pos) do
		if x >= p.x - 5 and x < p.x + p.w + 5 then return i end
	end
	return nil
end

local function Build()
	local out = {}
	local entries = L.Entries()
	local key = KeyText()
	out[#out + 1] = { header = "Start menu", value = #entries .. " icons" }
	out[#out + 1] = { label = "Hide the other minimap buttons", toggle = db.hideButtons,
		onToggle = function(v) L.SetHideButtons(v) end,
		tip = "Every addon is still in the menu. Turn this off to see their own buttons again." }
	out[#out + 1] = { label = "Key to open it", value = key and (YELLOW .. key .. "|r") or (GREY .. "none yet: click to pick|r"),
		onClick = function() L.ShowSetup() end,
		tip = "Click to pick the key here. It's also under Options > Keybindings > AddOns > Launchpad." }
	out[#out + 1] = { label = "Open with the Windows key", toggle = db.winKey, onToggle = function(v) L.SetWinKey(v) end,
		tip = "Only works if the game sees the Windows key, and Windows usually keeps it. Check with /launchpad keytest." }

	-- the right-hand column: talent groups and gear sets
	local groups, sets = L.TalentGroups(), L.GearSets()
	out[#out + 1] = { header = "Talents and gear", value = #sets .. " gear set" .. (#sets == 1 and "" or "s") }
	out[#out + 1] = { label = "Talents in the menu", toggle = db.showTalents ~= false,
		onToggle = function(v) db.showTalents = v; L.Changed() end,
		tip = "Your two talent groups (dual spec) in the menu's right-hand column: click one to switch" }
	out[#out + 1] = { label = "Gear sets in the menu", toggle = db.showGear ~= false,
		onToggle = function(v) db.showGear = v; L.Changed() end,
		tip = "Your gear sets in the menu's right-hand column: click one to put it on" }
	if #groups < 2 then
		out[#out + 1] = { text = "Dual spec isn't learned on this character, so there are no talents to switch." }
	end
	if #groups >= 2 and #sets > 0 then
		local options = { NO_SET }
		for _, s in ipairs(sets) do options[#options + 1] = s.label end
		for _, t in ipairs(groups) do
			out[#out + 1] = {
				label = t.groupName .. " (" .. t.label .. ") wears", choice = cdb.gearFor[t.group] or NO_SET, options = options,
				onChange = function(v) cdb.gearFor[t.group] = (v ~= NO_SET) and v or nil; L.Changed() end,
				tip = "This gear set goes on whenever you switch to these talents (on this character)",
			}
		end
	end
	out[#out + 1] = { label = "New set from what you're wearing", input = "", width = 120,
		onEnter = function(text) L.NewGearSet(text); L.Changed() end,
		tip = "Type a name and press Enter: your gear right now becomes a gear set" }
	if #sets > 0 then
		local chosen = L.FindGearSet(cdb.manageSet or "", true) or sets[1]
		local options = {}
		for _, s in ipairs(sets) do options[#options + 1] = s.label end
		out[#out + 1] = { label = "Gear set", choice = chosen.label, options = options,
			onChange = function(v) cdb.manageSet = v end, tip = "The set the two rows below change" }
		out[#out + 1] = { label = "  Save what you're wearing into it", confirm = true,
			onClick = function() L.SaveGearSet(chosen); L.Changed() end, tip = "Click twice: the set becomes the gear you have on" }
		out[#out + 1] = { label = "  Delete it", confirm = true,
			onClick = function() L.DeleteGearSet(chosen); cdb.manageSet = nil; L.Changed() end, tip = "Click twice: the set is gone for good" }
	end

	-- the game's own windows, as tiles at the top of the right-hand column
	local windows = L.GameWindows(true)
	out[#out + 1] = { header = "Game windows", value = #windows .. " on this client" }
	out[#out + 1] = { label = "Game windows in the menu", toggle = db.showGame ~= false,
		onToggle = function(v) db.showGame = v; L.Changed() end,
		tip = "Character, spellbook, talents, quests, map and the rest as tiles at the top of the menu's right-hand column."
			.. " They open the game's own windows, out of combat." }
	if db.showGame ~= false then
		for _, w in ipairs(windows) do
			out[#out + 1] = { label = "    " .. w.label, toggle = not db.hideGame[w.key],
				onToggle = function(v) db.hideGame[w.key] = (not v) or nil; L.Changed() end }
		end
	end

	-- other addons' searches
	if #providers > 0 then
		out[#out + 1] = { header = "Search other addons" }
		for _, p in ipairs(providers) do
			out[#out + 1] = { label = "Search " .. (p.label or p.name), toggle = not db.providerOff[p.name],
				onToggle = function(v) db.providerOff[p.name] = (not v) or nil; L.Changed() end,
				tip = p.name == "ItemTree"
					and "Items, recipes, NPCs, quests, vendors, zones and more, from ItemTree's own search. A result opens in ItemTree."
					or p.tip or ("Results from " .. (p.label or p.name) .. ", opening in it") }
			if p.name == "ItemTree" and L.ItemTreeState() ~= "on" then
				out[#out + 1] = { text = L.ItemTreeState() == "off" and "    ItemTree is installed but switched off."
					or "    ItemTree isn't installed. With it the search also finds items, recipes, NPCs, quests and zones." }
			end
		end
	end

	-- addons whose options live in their own window: Launchpad reads them off it (Scan.lua)
	local readable = L.ScansDue and L.ScansDue(true) or {}
	if #readable > 0 then
		out[#out + 1] = { header = "Read addons' own windows" }
		for _, r in ipairs(readable) do
			local name = r.label or r.addon
			local state, n, v = L.ScanState(r.addon)
			local value
			if L.ScanRunning() == r.addon then
				value = ACCENT .. "reading...|r"
			elseif state == "current" then
				value = n .. " listed"
			elseif state == "old" then
				value = YELLOW .. n .. " listed, from " .. tostring(v) .. "|r"
			else
				value = GREY .. "not read yet|r"
			end
			out[#out + 1] = { label = "Read " .. name .. "'s options", value = value, confirm = true,
				onClick = function() L.RunScan(r.addon) end,
				tip = name .. " keeps its options in its own window, so the search can't see them from outside."
					.. " Launchpad opens that window, steps through its pages for a few seconds and reads them."
					.. "\nClick twice to read them now. Do it again when " .. name .. " updates." }
		end
		out[#out + 1] = { label = "Read again by itself after an update", toggle = db.autoScan == true,
			onToggle = function(v) db.autoScan = v and true or nil; L.Changed() end,
			tip = "A few seconds after you log in, when one of these addons has a new version. Its window opens and closes by itself."
				.. " Off: Launchpad says so in chat once and waits for you." }
	end

	-- deep links: built in, and yours
	local links, builtin = L.Links(), 0
	for _, l in ipairs(links) do if not l.custom then builtin = builtin + 1 end end
	out[#out + 1] = { header = "Links", value = builtin .. " built in" }
	out[#out + 1] = { text = "Pages inside your addons, found by the search or the arrow on an addon's row." }
	out[#out + 1] = { label = "Add a link", input = "", width = 170,
		onEnter = function(text) L.AddCustomLink(text) end,
		tip = "Name = /command, then Enter. For example: Auction shopping = /tsm shop\nThe same name again changes its command." }
	for _, l in ipairs(db.links) do
		out[#out + 1] = { label = "    " .. l.label, value = GREY .. l.command .. "|r", confirm = true,
			onClick = function() L.RemoveCustomLink(l.label) end, tip = "Click twice to remove this link" }
	end

	out[#out + 1] = { header = "Your addons", value = #entries .. (#entries == 1 and " addon" or " addons") }
	-- read every addon's options, from the top of the table down: starts on a second click, stops on one
	local readingAll = L.ReadingAll and L.ReadingAll() or false
	local known = 0
	for _, e in ipairs(entries) do
		local state, n = "none", 0
		if L.OptionsState then state, n = L.OptionsState(e) end
		if state == "current" or state == "old" then known = known + n end
	end
	local doing = readingAll and select(4, L.ScanProgress()) or nil
	out[#out + 1] = { label = readingAll and "Stop reading" or "Read all options",
		value = readingAll and (ACCENT .. (doing ~= "" and doing or "reading...") .. "|r")
			or (known > 0 and (known .. " options listed") or (GREY .. "none read yet|r")),
		confirm = not readingAll, onClick = function() L.ReadAll() end,
		tip = "Reads every addon's options for the search, from the top of this table down: each addon opens for a"
			.. " moment and closes again, and a bar at the top of the screen shows how far along it is."
			.. "\nClick twice to start. While it runs, one click stops it." }
	out[#out + 1] = { text = "Click a cell: pin it, keep its button, or read its options." }
	out[#out + 1] = { grid = grid, heading = true }
	for i, e in ipairs(entries) do
		local own
		if not e.button then
			-- no minimap button of its own: Launchpad made its entry
			own = GREY .. "none|r"
		elseif not db.hideButtons then
			own = GREY .. "shown|r"
		elseif db.keep[e.key] then
			own = ACCENT .. "kept|r"
		else
			own = GREY .. "hidden|r"
		end
		-- its options, as the search knows them
		local state, n = "none", 0
		if L.OptionsState then state, n = L.OptionsState(e) end
		local read
		if e.page and state == "none" then
			-- its page under Options > AddOns is read by the search without being asked
			read = GREY .. "auto|r"
		elseif state == "reading" then
			read = ACCENT .. "reading" .. (n > 0 and (" " .. n) or "") .. "|r"
		elseif state == "current" then
			read = n .. " listed"
		elseif state == "old" then
			read = YELLOW .. n .. " old|r"
		else
			read = GREY .. "read|r"
		end
		out[#out + 1] = {
			grid = grid, stripe = i % 2 == 0,
			cells = { IconText(e) .. e.label, L.IsPinned(e) and (YELLOW .. "pinned|r") or (GREY .. "pin|r"), own, read },
			-- the cell clicked says what to do; where the client won't say which, as before:
			-- left keeps the button, right pins
			onClick = function(_, _, mouseButton)
				local col = L.ClickedColumn(grid)
				local right = mouseButton == "RightButton"
				if col == 4 then
					if right then L.ForgetOptions(e) else L.ReadOptions(e) end
				elseif col == 2 or (right and col ~= 3) then
					L.SetPinned(e, not L.IsPinned(e))
				elseif e.button then
					L.SetKeep(e, not db.keep[e.key])
				end
			end,
			tip = e.label .. (e.notes and e.notes ~= "" and ("\n" .. e.notes) or "")
				.. "\n\nMenu: pin it to the top of the menu (right-click anywhere does too)"
				.. (e.button and "\nMinimap: keep its own minimap button, or hide it"
					or ("\nIt has no minimap button: a click in the menu opens " .. tostring(e.opens)))
				.. "\nOptions: open it and read its options, so the search can list them. Click through its tabs,"
				.. " then close it. Right-click to forget them.",
		}
	end
	return out
end

local function MinimapTooltip(tt)
	tt:AddLine(ACCENT .. "Launchpad|r")
	tt:AddLine("A start menu for your minimap icons", 1, 1, 1)
	tt:AddLine(" ")
	tt:AddLine(YELLOW .. "Left-click|r  the menu" .. (KeyText() and ("  (or " .. KeyText() .. ")") or ""), 0.8, 0.8, 0.8)
	tt:AddLine(YELLOW .. "Right-click|r  settings (/launchpad)", 0.8, 0.8, 0.8)
end

local function SetupUI()
	if not LSP then return end
	L.panel = LSP:NewPanel({
		name = "LaunchpadFrame", title = "Launchpad", version = L.version, color = L.COLOR, width = 380, columns = 1,
		icon = L.ICON, pos = function() return db.panelPos end, build = Build,
		buttons = {
			{ text = "Open menu", width = 90, onClick = function() L.ShowMenu("click") end, tip = "The start menu" },
		},
	})
	L.minimap = LSP:NewMinimapButton(ADDON_NAME, {
		icon = L.ICON, db = db.minimap, label = "Launchpad",
		onClick = function(self, mouseButton)
			if mouseButton == "RightButton" then L.panel:Toggle() else L.ToggleMenu("click", self) end
		end,
		tooltip = MinimapTooltip,
	})
end

function L.OpenOptions()
	if L.panel then L.panel:Show() end
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
-- gear and talent changes redraw the menu's right-hand column (skipping any event this client lacks)
local REDRAW = { EQUIPMENT_SETS_CHANGED = true, PLAYER_EQUIPMENT_CHANGED = true, EQUIPMENT_SWAP_FINISHED = true,
	ACTIVE_TALENT_GROUP_CHANGED = true, PLAYER_TALENT_UPDATE = true, TRAIT_CONFIG_UPDATED = true }
local GROUP_EVENTS = { ACTIVE_TALENT_GROUP_CHANGED = true, PLAYER_TALENT_UPDATE = true, TRAIT_CONFIG_UPDATED = true }
for event in pairs(REDRAW) do pcall(ev.RegisterEvent, ev, event) end
ev:SetScript("OnEvent", function(_, event, arg)
	if REDRAW[event] then
		if GROUP_EVENTS[event] then L.OnTalentGroup() end
		if L.RefreshMenu then L.RefreshMenu() end
		return
	end
	-- an addon that has just loaded may have added slash commands (links run them)
	if event == "ADDON_LOADED" or event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
		L.slashStale = true
		L.extraStale = true -- and may be an addon with no minimap icon, or bring a settings page
	end
	if event == "ADDON_LOADED" and arg == ADDON_NAME then
		LaunchpadDB = LaunchpadDB or {}
		db = LaunchpadDB
		for k, v in pairs(DEFAULTS) do
			if db[k] == nil then db[k] = v end
		end
		db.keep = type(db.keep) == "table" and db.keep or {}
		db.pinned = type(db.pinned) == "table" and db.pinned or {}
		db.hideGame = type(db.hideGame) == "table" and db.hideGame or {} -- game window key -> true: not in the menu
		db.links = type(db.links) == "table" and db.links or {} -- your own links: { label, command }
		db.providerOff = type(db.providerOff) == "table" and db.providerOff or {} -- other addons' searches turned off
		db.minimap = db.minimap or {}
		db.panelPos = db.panelPos or {}
		L.db = db
		-- this character's: talent group -> gear set name, and the set the settings window is changing.
		-- Before 0.6.2 the links were account-wide (db.gearFor): each character starts from a copy of them.
		LaunchpadCharDB = LaunchpadCharDB or {}
		cdb = LaunchpadCharDB
		if type(cdb.gearFor) ~= "table" then
			cdb.gearFor = {}
			for g, name in pairs(type(db.gearFor) == "table" and db.gearFor or {}) do cdb.gearFor[g] = name end
		end
		L.cdb = cdb
		-- buttons of addons loaded before Launchpad already exist
		L.ApplyButtons()
	elseif event == "PLAYER_LOGIN" then
		SetupUI()
		C_Timer.After(0, function() L.ApplyButtons() end)
		L.UpdateKeyFrame()
	elseif event == "PLAYER_ENTERING_WORLD" then
		L.ApplyButtons()
		L.lastGroup = L.lastGroup or L.ActiveGroup()
		-- hand-made buttons can turn up a few seconds later
		C_Timer.After(3, function() L.ApplyButtons() end)
		C_Timer.After(12, function() L.ApplyButtons() end)
	elseif event == "PLAYER_REGEN_ENABLED" then
		if L.pendingKey then
			L.pendingKey = nil
			L.UpdateKeyFrame()
		end
		if L.pendingApply then
			L.pendingApply = nil
			L.ApplyButtons()
		end
		if L.pendingSet then
			local set = L.FindGearSet(L.pendingSet)
			L.pendingSet = nil
			if set then L.EquipSet(set, "after the fight") end
		end
	end
end)

-- ---------------------------------------------------------------------------
-- Slash command
-- ---------------------------------------------------------------------------
local function OnOff(v) return v and "|cff40ff40on|r" or (GREY .. "off|r") end

SLASH_LAUNCHPAD1 = "/launchpad"
SLASH_LAUNCHPAD2 = "/lpad"
SlashCmdList["LAUNCHPAD"] = function(msg)
	if not db then return end
	local raw = strtrim(msg or "")
	local cmd, rest = raw:match("^(%S*)%s*(.-)$")
	cmd = (cmd or ""):lower()
	if cmd == "" or cmd == "menu" then
		L.ToggleMenu("command")
	elseif cmd == "options" or cmd == "config" or cmd == "settings" then
		if L.panel then L.panel:Toggle() end
	elseif cmd == "pin" or cmd == "unpin" then
		local e = L.Find(rest)
		if not e then
			Print("/launchpad " .. cmd .. " <addon>: no minimap icon called '" .. rest .. "'")
		else
			L.SetPinned(e, cmd == "pin")
			Print(e.label .. (cmd == "pin" and " pinned to the top of the menu" or " unpinned"))
		end
	elseif cmd == "keep" then
		local e = L.Find(rest)
		if not e then
			Print("/launchpad keep <addon>: keeps that addon's own minimap button (or hides it again)")
		else
			L.SetKeep(e, not db.keep[e.key])
			Print(e.label .. "'s own minimap button: " .. (db.keep[e.key] and "kept" or "hidden"))
		end
	elseif cmd == "buttons" then
		L.SetHideButtons(not db.hideButtons)
		Print("the other minimap buttons are " .. (db.hideButtons and "hidden (they're all in the menu)" or "shown again"))
	elseif cmd == "minimap" then
		if L.minimap then
			local v = L.minimap:Toggle()
			Print("Launchpad's own minimap button " .. OnOff(v) .. (v and "" or " (open the menu with /launchpad or your key)"))
		end
	elseif cmd == "gear" then
		local set = L.FindGearSet(rest)
		if set then
			L.EquipSet(set)
		else
			local names = {}
			for _, s in ipairs(L.GearSets()) do names[#names + 1] = s.label end
			Print("/launchpad gear <set>: your sets are " .. (#names > 0 and table.concat(names, ", ") or "none yet"))
		end
	elseif cmd == "spec" or cmd == "talents" then
		local want = rest:lower()
		local group = (want == "1" or want:find("^prim")) and 1 or (want == "2" or want:find("^sec")) and 2 or nil
		local groups = L.TalentGroups()
		if #groups < 2 then
			Print("dual spec isn't learned on this character")
		elseif not group then
			-- no group named: switch to the other one
			for _, t in ipairs(groups) do if not t.active then L.SwitchTalents(t) end end
		else
			L.SwitchTalents(groups[group])
		end
	elseif cmd == "key" or cmd == "setup" then
		L.ShowSetup()
	elseif cmd == "scan" then
		L.ScanCommand(rest)
	elseif cmd == "read" and rest:lower() == "all" then
		L.ReadAll()
	elseif cmd == "read" then
		local e = L.Find(rest)
		if e then
			L.ReadOptions(e)
		else
			Print("/launchpad read <addon>: opens that addon and reads its window's options for the search")
		end
	elseif cmd == "keytest" then
		L.KeyTest(15)
	elseif cmd == "winkey" then
		L.SetWinKey(not db.winKey)
		Print("open with the Windows key " .. OnOff(db.winKey)
			.. (db.winKey and " (if nothing happens, the game doesn't see that key: try /launchpad keytest)" or ""))
	elseif cmd == "reset" then
		if L.panel then L.panel:ResetPosition() end
		db.menuPos = nil
		L.HideMenu()
		Print("the settings window is back in its default place, and the menu opens at its button again")
	elseif cmd == "debug" then
		local minors = LibStub and LibStub.minors or {}
		Print(L.version .. "  LibDBIcon " .. tostring(minors["LibDBIcon-1.0"] or DBI ~= nil)
			.. "  LibSummaryPanel " .. tostring(minors["LibSummaryPanel-1.0"] or LSP ~= nil)
			.. "  EllesmereUI Minimap " .. (type(_G._EBS_AddonVisible) == "table" and "yes" or "no")
			.. "  Satchel " .. (type(_G.Satchel) == "table" and "yes" or "no"))
		print("  other buttons " .. (db.hideButtons and "hidden" or "shown") .. ", key " .. (KeyText() or "none")
			.. ", Windows key " .. (db.winKey and "on" or "off") .. ", start button "
			.. (L.StartButton() and "shown" or "not shown"))
		local sets, setNames = L.GearSets(), {}
		for _, s in ipairs(sets) do setNames[#setNames + 1] = s.label .. (s.active and " (worn)" or "") end
		print("  gear sets: " .. (ES and (#sets > 0 and table.concat(setNames, ", ") or "none") or "no Equipment Manager on this client"))
		local groups, names = L.TalentGroups(), {}
		for _, t in ipairs(groups) do
			names[#names + 1] = t.groupName .. " " .. t.label .. " " .. tostring(t.note) .. (t.active and " (active)" or "")
				.. (cdb.gearFor[t.group] and (" wears " .. cdb.gearFor[t.group]) or "")
		end
		print("  talent groups: " .. NumGroups() .. ", active " .. tostring(L.ActiveGroup())
			.. (#names > 0 and (": " .. table.concat(names, ", ")) or ""))
		local wins = {}
		for _, w in ipairs(L.GameWindows(true)) do
			wins[#wins + 1] = w.label .. " (" .. (w.mode == "click" and w.frameName or w.mode == "tab" and ("tab " .. w.tabIndex)
				or "call") .. (db.hideGame[w.key] and ", off" or "") .. ")"
		end
		print("  game windows: " .. (#wins > 0 and table.concat(wins, ", ") or "none found"))
		local byOwner, owners, custom = {}, {}, 0
		for _, l in ipairs(L.Links()) do
			if l.custom then
				custom = custom + 1
			else
				if not byOwner[l.ownerLabel] then owners[#owners + 1] = l.ownerLabel end
				byOwner[l.ownerLabel] = (byOwner[l.ownerLabel] or 0) + 1
			end
		end
		for i, o in ipairs(owners) do owners[i] = o .. " " .. byOwner[o] end
		print("  links: " .. (#owners > 0 and table.concat(owners, ", ") or "none") .. (custom > 0 and (", yours " .. custom) or ""))
		if L.SettingsCounts then
			local game, pages, text, ace, scan = L.SettingsCounts()
			print("  settings search: game " .. game .. ", addon pages " .. pages .. ", text read off pages " .. text
				.. ", Ace3 options " .. ace .. ", read from addon windows " .. tostring(scan))
			if L.scanError then print("  last trouble reading an addon: " .. tostring(L.scanError)) end
		if #L.leftOut > 0 then
			print("  loaded addons with nothing to open (not listed): " .. table.concat(L.leftOut, ", "))
		end
			for _, r in ipairs(L.Scanners and L.Scanners() or {}) do
				local state, n, v = L.ScanState(r.addon)
				print("  scan " .. r.addon .. ": " .. state .. ", " .. n .. " options" .. (v and (", read from version " .. v) or ""))
			end
		end
		for _, e in ipairs(L.Entries()) do
			local f = e.button
			print(string.format("  %s  [%s %s]  button %s%s%s", e.label, e.kind,
				(e.kind == "frame" and f and f:GetName()) or e.name .. (e.kind == "addon" and (", opens " .. tostring(e.opens)) or ""),
				f and (f:IsShown() and "shown" or "hidden") or "none", hidden[f or 0] and ", hidden by Launchpad" or "",
				L.IsPinned(e) and ", pinned" or ""))
		end
	elseif cmd == "help" then
		Print("/launchpad: open the menu  |  /launchpad options  |  /launchpad key: pick the key that opens it"
			.. "  |  /launchpad pin|unpin <addon>  |  /launchpad keep <addon>")
		print("  /launchpad scan [addon]: read an addon's own options window so the search can list them"
			.. "  |  /launchpad read <addon>: open any addon and read what's on its window  |  /launchpad read all")
		print("  /launchpad gear <set>: put a gear set on  |  /launchpad spec [1|2]: switch talents (no number: the other group)"
			.. "  - both work in macros, /lpad for short")
		print("  /launchpad buttons: hide or show the other minimap buttons  |  /launchpad minimap: Launchpad's own button"
			.. "  |  /launchpad keytest: does the game see the Windows key?  |  /launchpad winkey  |  /launchpad reset  |  /launchpad debug")
	else
		local e = L.Find(raw)
		if e then
			L.Launch(e, "LeftButton")
		else
			Print("no minimap icon called '" .. raw .. "'. /launchpad help")
		end
	end
end
