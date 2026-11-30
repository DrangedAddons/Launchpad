-- Launchpad's start menu, laid out like the Windows 7 Start menu:
--   left: every minimap icon (pinned ones first, then A-Z), icon and name
--   right: the game's windows as tiles, your two talent groups (dual spec) and your gear sets
--   top: a search box that finds all of them; bottom: you, Settings and Reload
-- Opened from Launchpad's minimap button, its key binding, /launchpad, or the
-- Windows key when the game reports it. Click an entry to do what its minimap
-- button does; the star pins it. Type to search; Up/Down, Tab, Enter and Escape work.
--
-- The search box is Launchpad's own, not the game's edit box: an edit box keeps
-- Enter to itself, and the game's windows need Enter to reach a secure button
-- (see "The secure layer" below). Typed characters arrive through OnChar.
local _, ns = ...
local L = ns.L

local W, SIDE_W, ROW_H, SLOTS, PAD = 290, 236, 26, 16, 8
local TILE_COLS, TILE_W, TILE_H, TILE_HEAD = 4, 56, 50, 22
local SEARCH_H, FOOT_H = 28, 46
local TOP = PAD + SEARCH_H + 6
local MAX_QUERY = 40
local STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
local CHECK = "Interface\\Buttons\\UI-CheckBox-Check"
local SEARCH_ICON = "Interface\\Common\\UI-Searchbox-Icon"
local PROXY = "LaunchpadKeyProxy"

local C = (L.LSP and L.LSP.colors) or {
	bg = { 0.071, 0.067, 0.063, 0.97 }, side = { 0.050, 0.047, 0.045, 1 }, foot = { 0.056, 0.053, 0.050, 1 },
	field = { 0.032, 0.030, 0.028, 0.92 }, hover = { 1, 1, 1, 0.085 }, line = { 1, 1, 1, 0.075 }, edge = { 1, 1, 1, 0.12 },
	text = { 0.90, 0.90, 0.91 }, text2 = { 0.63, 0.63, 0.66 }, text3 = { 0.43, 0.43, 0.46 },
}
local AR, AG, AB = tonumber(L.COLOR:sub(1, 2), 16) / 255, tonumber(L.COLOR:sub(3, 4), 16) / 255, tonumber(L.COLOR:sub(5, 6), 16) / 255

local menu, slots, sideRows, items, sideItems
local offset, selected = 0, nil
local query, typing, swallowChar = "", false, false
-- a fight: from PLAYER_REGEN_DISABLED (the game's lockdown starts just after that event) to its end
local fighting = false
local function InFight() return fighting or InCombatLockdown() end
local windows, tileAreaH = {}, 0 -- the game windows' tiles, and the height they take at the top of the column
local linksByOwner = {}           -- an addon's minimap name -> its links (its jump list)
local providerCache = {}          -- other addons' results by search text, while the menu is open
local providerMore = {}           -- search text -> addon -> kind -> how many more rows were asked for ("+12 more")
local pendingQuery                -- the text they'll be asked about next
local PROVIDER_WAIT = 0.15        -- after the last key, as ItemTree's own box waits
local flyout                      -- the jump list (below the rows)
local ShowJump, HideJump, JumpKey
local LayoutSecure, HideSecure, RunWindow -- the secure layer (below the frame code)

-- Expressway when EllesmereUI or FojjiCore has registered it, else the game's Arial Narrow
local fontPath
local function SetFont(fs, size)
	if not fontPath then
		local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
		fontPath = (LSM and LSM.Fetch and LSM:Fetch("font", "Expressway", true)) or "Fonts\\ARIALN.TTF"
	end
	fs:SetFont(fontPath, size, "")
end

local function Text(parent, size, color, layer)
	local fs = parent:CreateFontString(nil, layer or "OVERLAY")
	SetFont(fs, size)
	fs:SetTextColor(color[1], color[2], color[3])
	fs:SetJustifyH("LEFT")
	fs:SetWordWrap(false)
	return fs
end

local function Fill(parent, layer, c)
	local t = parent:CreateTexture(nil, layer)
	t:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
	return t
end

local function Border(f, c)
	local function line(p1, p2, horizontal)
		local t = Fill(f, "BORDER", c)
		t:SetPoint(p1)
		t:SetPoint(p2)
		if horizontal then t:SetHeight(1) else t:SetWidth(1) end
	end
	line("TOPLEFT", "TOPRIGHT", true)
	line("BOTTOMLEFT", "BOTTOMRIGHT", true)
	line("TOPLEFT", "BOTTOMLEFT", false)
	line("TOPRIGHT", "BOTTOMRIGHT", false)
end

-- ---------------------------------------------------------------------------
-- What the lists show: { header = text }, { entry = addon, pinned = bool },
-- { action = gear set or talent group } or { window = a game window }
-- ---------------------------------------------------------------------------
local function Query() return L.Plain(query):lower() end

local function Selectable(it) return it and (it.entry or it.action or it.window) end

-- every word typed is somewhere in these ("baz craft" finds Bazaar's Crafting link)
local function Matches(q, ...)
	local hay = {}
	for i = 1, select("#", ...) do
		local s = select(i, ...)
		if type(s) == "string" then hay[#hay + 1] = s:lower() end
	end
	local text = table.concat(hay, " ")
	for word in q:gmatch("%S+") do
		if not text:find(word, 1, true) then return false end
	end
	return true
end

local function Talents() return L.db.showTalents ~= false and L.TalentGroups() or {} end
local function Gear() return L.db.showGear ~= false and L.GearSets() or {} end
-- the game's windows open out of combat only (secure buttons), so a fight leaves them out
local function Windows() return (L.db.showGame ~= false and not InFight()) and L.GameWindows() or {} end

local function BuildItems()
	local all = L.Entries()
	local q = Query()
	items = {}
	-- the links that exist now, and which addons have a jump list
	local allLinks = L.Links()
	linksByOwner = {}
	for _, l in ipairs(allLinks) do
		if l.owner then
			linksByOwner[l.owner] = linksByOwner[l.owner] or {}
			table.insert(linksByOwner[l.owner], l)
		end
	end
	if q ~= "" then
		-- results of every kind; a heading for each once there's more than addons
		local wins, links, talents, gear, addons = {}, {}, {}, {}, {}
		for _, w in ipairs(Windows()) do
			if Matches(q, w.label, w.words) then wins[#wins + 1] = { window = w } end
		end
		for _, l in ipairs(allLinks) do
			if Matches(q, l.label, l.ownerLabel, l.owner, l.words) then links[#links + 1] = { action = l } end
		end
		for _, a in ipairs(Talents()) do
			if Matches(q, a.label, a.groupName, "talents", "spec") then talents[#talents + 1] = { action = a } end
		end
		for _, a in ipairs(Gear()) do
			if Matches(q, a.label, "gear") then gear[#gear + 1] = { action = a } end
		end
		for _, e in ipairs(all) do
			if Matches(q, e.label, e.name) then addons[#addons + 1] = { entry = e } end
		end
		-- other addons' results (ItemTree's), a group each, last: asked a moment after the typing
		-- stops (as ItemTree's own box does), then kept for this text while the menu is open
		local groups = { { "GAME", wins }, { "LINKS", links }, { "TALENTS", talents }, { "GEAR SETS", gear },
			{ "ADDONS", addons } }
		local waiting = false
		if #q >= L.SEARCH_MIN and L.ProvidersOn() then
			local found = providerCache[q]
			if found then
				-- a heading per kind of result, in the order the addon gave them (ItemTree: items,
				-- recipes, NPCs, quests...); a result that names no kind goes under its addon's name
				local byHead, order = {}, {}
				for _, r in ipairs(found) do
					local head = (r.group or r.provider.label or r.provider.name):upper()
					if not byHead[head] then
						byHead[head] = { rows = {}, more = 0 }
						order[#order + 1] = head
					end
					table.insert(byHead[head].rows, { action = r })
					if r.more then byHead[head].more = byHead[head].more + (tonumber(r.moreCount) or 0) end
				end
				for _, head in ipairs(order) do groups[#groups + 1] = { head, byHead[head].rows, byHead[head].more } end
			else
				waiting = true
				if pendingQuery ~= q then
					pendingQuery = q
					C_Timer.After(PROVIDER_WAIT, function()
						if pendingQuery ~= q then return end
						pendingQuery = nil
						if not (menu and menu:IsShown()) or Query() ~= q then return end
						providerCache[q] = L.SearchProviders(q, providerMore[q])
						L.RefreshMenu()
					end)
				end
			end
		end
		local headed = #wins + #links + #talents + #gear + (#groups - 5) > 0
		for _, group in ipairs(groups) do
			if #group[2] > 0 then
				if headed then
					-- the heading counts its rows: "10", or "10 of 33" when the addon holds more back
					local more, shown = group[3] or 0, 0
					for _, it in ipairs(group[2]) do
						if not (it.action and it.action.more) then shown = shown + 1 end
					end
					items[#items + 1] = { header = group[1], result = true,
						count = more > 0 and (shown .. " of " .. (shown + more)) or tostring(shown) }
				end
				for _, it in ipairs(group[2]) do items[#items + 1] = it end
			end
		end
		if #items == 0 then
			items[1] = { header = waiting and "Searching..." or ("Nothing called \"" .. q .. "\"") }
		end
		-- what's missing from the search (ItemTree not installed), said once at the end
		local hint = #q >= L.SEARCH_MIN and not waiting and L.SearchHint()
		if hint then items[#items + 1] = { header = hint, hint = true } end
		return
	end
	local byKey = {}
	for _, e in ipairs(all) do byKey[e.key] = e end
	local pins = {}
	for _, key in ipairs(L.db.pinned) do
		if byKey[key] then pins[#pins + 1] = byKey[key] end
	end
	if #pins > 0 then
		items[#items + 1] = { header = "PINNED" }
		for _, e in ipairs(pins) do items[#items + 1] = { entry = e, pinned = true } end
	end
	items[#items + 1] = { header = #all > 0 and "ALL ADDONS" or "No addons found" }
	for _, e in ipairs(all) do items[#items + 1] = { entry = e } end
end

-- the right-hand column: the game's windows as tiles, then talent groups, then gear sets
local function BuildSide()
	windows = (L.db.showGame ~= false) and L.GameWindows() or {}
	tileAreaH = #windows > 0 and (TILE_HEAD + math.ceil(#windows / TILE_COLS) * TILE_H + 4) or 0
	sideItems = {}
	local talents, gear = Talents(), Gear()
	if #talents > 0 then
		sideItems[#sideItems + 1] = { header = "TALENTS" }
		for _, a in ipairs(talents) do sideItems[#sideItems + 1] = { action = a } end
	end
	if #gear > 0 then
		sideItems[#sideItems + 1] = { header = "GEAR SETS" }
		for _, a in ipairs(gear) do
			if #sideItems >= SLOTS then break end
			sideItems[#sideItems + 1] = { action = a }
		end
	end
end

local function FirstEntry(from, step)
	local i = from
	while items[i] do
		if Selectable(items[i]) then return i end
		i = i + step
	end
	return nil
end

-- the best result for what's typed: the first whose name starts with all of it, else with its
-- last word ("bazaar craft" -> Crafting), else the first
local function BestEntry(q)
	local last = q:match("(%S+)%s*$") or q
	for _, start in ipairs({ q, last }) do
		for i, it in ipairs(items) do
			local x = Selectable(it)
			if x and x.label:lower():sub(1, #start) == start then return i end
		end
	end
	return FirstEntry(1, 1)
end

-- ---------------------------------------------------------------------------
-- Drawing
-- ---------------------------------------------------------------------------
local function IsIconArt(icon) return type(icon) == "string" and icon:lower():find("^interface[\\/]icons[\\/]") ~= nil end

-- a game window's icon: art, the player's portrait, or the faction's PvP banner
local function WindowIcon(tex, w)
	tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	tex:SetVertexColor(1, 1, 1)
	if w.icon == "portrait" and SetPortraitTexture then
		SetPortraitTexture(tex, "player")
		tex:SetTexCoord(0, 1, 0, 1)
	elseif w.icon == "pvp" then
		local horde = UnitFactionGroup and UnitFactionGroup("player") == "Horde"
		tex:SetTexture("Interface\\Icons\\" .. (horde and "INV_BannerPVP_01" or "INV_BannerPVP_02"))
	else
		-- the first of its icons this client has; else the game's own button art for it
		local icon = L.FirstIcon(w.icon, w.def and w.def.icons)
		if icon then
			tex:SetTexture(icon)
		elseif not L.ButtonArt(tex, w) then
			tex:SetTexture(L.ICON)
		end
	end
end

local function SetIcon(tex, e)
	tex:SetTexCoord(0, 1, 0, 1)
	tex:SetVertexColor(1, 1, 1)
	if e.kind == "window" then
		WindowIcon(tex, e)
	elseif e.kind == "found" then
		-- another addon's result: that addon draws its icon
		if not (e.provider.Icon and pcall(e.provider.Icon, e, tex)) then tex:SetTexture(L.ICON) end
	elseif e.kind == "link" then
		-- its addon's icon
		if e.iconEntry then return SetIcon(tex, e.iconEntry) end
		tex:SetTexture(e.icon or L.ICON)
		if IsIconArt(e.icon or L.ICON) then tex:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
	elseif e.kind == "ldb" then
		local obj = e.obj
		local icon = obj.icon or L.ICON
		tex:SetTexture(icon)
		if type(obj.iconCoords) == "table" then
			tex:SetTexCoord(unpack(obj.iconCoords))
		elseif IsIconArt(icon) then
			tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		end
		if obj.iconR then tex:SetVertexColor(obj.iconR, obj.iconG or 1, obj.iconB or 1) end
	elseif e.kind == "addon" then
		-- an addon with no minimap icon: the icon its .toc names
		local icon = e.icon or L.ICON
		tex:SetTexture(icon)
		if IsIconArt(icon) then tex:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
	elseif e.kind == "frame" then
		local r = e.iconRegion
		if r and r:GetTexture() then
			tex:SetTexture(r:GetTexture())
			tex:SetTexCoord(r:GetTexCoord())
			tex:SetVertexColor(r:GetVertexColor())
		else
			tex:SetTexture(L.ICON)
			tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		end
	else
		-- gear sets and talent groups: icon art (a file ID for a gear set's chosen icon)
		tex:SetTexture(e.icon or L.ICON)
		tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	end
end

-- The dim note at a row's right edge must never crowd the name out or run off the row. The name
-- gets the room it needs; the note gets what's left, or 40% of the row if that's more, and is cut
-- short with dots beyond that. (Its tooltip has both in full.)
local NOTE_FIXED = 12 + 20 + 9 + 6 + 26 -- the icon and the gaps around name and note
local function Natural(fs)
	local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()
	return tonumber(w) or tonumber(fs:GetStringWidth()) or 0
end

local function FitNote(b)
	local rowW = tonumber(b:GetWidth()) or 0
	if rowW <= 0 then rowW = W - 9 end
	local room = math.max(rowW - NOTE_FIXED, 20)
	local nameW = math.min(Natural(b.text), room)
	local noteW = math.min(Natural(b.note), math.max(room - nameW, math.floor(room * 0.4)))
	b.note:SetWidth(math.max(noteW, 1))
end

-- one row, left or right column: a heading, an addon, a gear set / talent group, or a game window
local function Draw(b, it)
	b.item = it
	if it.header then
		b.head:SetText(it.header)
		-- a search heading is in the accent colour, with a line above it and its count at the right
		if it.result then b.head:SetTextColor(AR, AG, AB) else b.head:SetTextColor(C.text3[1], C.text3[2], C.text3[3]) end
		b.head:Show()
		b.count:SetText(it.count or "")
		b.count:SetShown(it.count ~= nil)
		b.rule:SetShown(it.result and true or false)
		b.icon:Hide()
		b.text:Hide()
		b.note:Hide()
		b.check:Hide()
		if b.star then b.star:Hide() end
		b:EnableMouse(false)
	else
		local x = Selectable(it)
		b.head:Hide()
		b.count:Hide()
		b.rule:Hide()
		SetIcon(b.icon, x)
		b.icon:Show()
		b.text:SetText(x.display or x.label)
		b.text:Show()
		local noted = it.action ~= nil and x.note ~= nil and x.note ~= ""
		b.note:SetText(noted and x.note or "")
		b.note:SetShown(noted)
		if noted then FitNote(b) end
		b.check:SetShown(it.action ~= nil and x.active == true)
		if b.star then
			if it.entry then
				local pinned = L.IsPinned(x) ~= nil
				b.star.pinned = pinned
				b.star.tex:SetDesaturated(not pinned)
				b.star:SetAlpha(pinned and 1 or 0.22)
				b.star:Show()
			else
				b.star:Hide()
			end
		end
		-- an addon with links has an arrow for its jump list; the name stops short of it
		local jump = b.jump and it.entry and linksByOwner[x.name] and true or false
		if b.jump then
			b.jump:SetShown(jump)
			b.jump:SetAlpha(0.45)
			b.text:ClearAllPoints()
			b.text:SetPoint("LEFT", b.icon, "RIGHT", 9, 0)
			b.text:SetPoint("RIGHT", jump and b.jump or b.note, "LEFT", jump and -2 or -6, 0)
		end
		b:EnableMouse(true)
	end
	b:Show()
end

local function PaintSelection()
	for i, b in ipairs(slots) do
		local on = b:IsShown() and Selectable(b.item) and (i + offset) == selected
		b.sel:SetShown(on and true or false)
		b.bar:SetShown(on and true or false)
		b.text:SetTextColor(on and 1 or C.text[1], on and 1 or C.text[2], on and 1 or C.text[3])
	end
end

local function Render()
	-- the rows move under a jump list: it closes
	if HideJump then HideJump() end
	local n = math.min(#items, SLOTS)
	offset = math.max(0, math.min(offset, #items - SLOTS))
	for i = 1, SLOTS do
		local b, it = slots[i], items[i + offset]
		if i > n or not it then
			b:Hide()
			b.item = nil
		else
			Draw(b, it)
		end
	end
	-- the right-hand column: the tiles' area (the tiles themselves are secure buttons laid over it), then rows
	local nSide = #sideItems
	for i, b in ipairs(sideRows) do
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", menu.side, "TOPLEFT", 1, -(4 + tileAreaH + (i - 1) * ROW_H))
		b:SetPoint("TOPRIGHT", menu.side, "TOPRIGHT", -2, -(4 + tileAreaH + (i - 1) * ROW_H))
		if sideItems[i] then Draw(b, sideItems[i]) else b:Hide() b.item = nil end
	end
	local hasSide = nSide > 0 or #windows > 0
	menu.side:SetShown(hasSide)
	menu.side.gameHead:SetShown(#windows > 0)
	menu.side.combatNote:SetShown(#windows > 0 and InFight() and true or false)
	menu:SetWidth(W + (hasSide and SIDE_W or 0))
	menu:SetHeight(TOP + math.max(n * ROW_H, tileAreaH + nSide * ROW_H) + 6 + FOOT_H)
	-- a slim scroll thumb when the list is longer than the menu
	if #items > SLOTS then
		local trackH = SLOTS * ROW_H
		local thumbH = math.max(18, trackH * SLOTS / #items)
		local y = (trackH - thumbH) * offset / (#items - SLOTS)
		menu.thumb:SetHeight(thumbH)
		menu.thumb:ClearAllPoints()
		menu.thumb:SetPoint("TOPRIGHT", menu, "TOPLEFT", W - 3, -(TOP + y))
		menu.thumb:Show()
	else
		menu.thumb:Hide()
	end
	PaintSelection()
	-- the secure buttons follow the rows: the tiles, and one over each game window found by the search
	if menu:IsShown() then LayoutSecure() end
end

local function Refresh()
	BuildItems()
	BuildSide()
	if selected and not Selectable(items[selected]) then selected = nil end
	if Query() ~= "" then selected = BestEntry(Query()) end
	Render()
end

-- keep the selected row in view
local function ScrollTo(i)
	if not i then return end
	if i <= offset then
		offset = i - 1
		if i > 1 and items[i - 1] and items[i - 1].header then offset = i - 2 end
	elseif i > offset + SLOTS then
		offset = i - SLOTS
	end
	Render()
end

local function Move(step)
	if not items then return end
	local start = selected and (selected + step) or (step > 0 and 1 or #items)
	local i = FirstEntry(start, step)
	if i then
		selected = i
		ScrollTo(i)
	end
end

-- a "+12 more" row: ask its addon for more of that kind, and stay open on the new rows
local function ExpandFound(r)
	local q = Query()
	local at = selected
	providerMore[q] = providerMore[q] or {}
	local more = providerMore[q]
	more[r.provider.name] = more[r.provider.name] or {}
	local kinds = more[r.provider.name]
	kinds[r.more] = (kinds[r.more] or 0) + (tonumber(r.moreStep) or 20)
	providerCache[q] = L.SearchProviders(q, more)
	BuildItems()
	BuildSide()
	selected = (at and Selectable(items[at])) and at or BestEntry(q)
	Render()
end

-- an addon, gear set or talent group (a game window is the secure layer's: RunWindow)
local function Run(it, mouseButton)
	if it.action and it.action.kind == "found" and it.action.more then return ExpandFound(it.action) end
	menu:Hide()
	if it.entry then L.Launch(it.entry, mouseButton) else L.Activate(it.action, mouseButton) end
end

-- ---------------------------------------------------------------------------
-- The search box: typed by Launchpad itself while the menu has the keyboard.
-- It edits like any text box. Left and Right move the cursor (with Ctrl, a
-- word at a time), Home and End jump to the ends, and Shift with any of them
-- selects. Ctrl+A or a double-click selects it all; a click puts the cursor
-- there and a Shift-click selects up to there. Typing replaces what's selected;
-- Backspace and Delete remove it, or else the character (with Ctrl, the word)
-- before or after the cursor. There's no copy or paste: only the game's own
-- edit boxes reach the clipboard.
-- Right with the cursor at the end of the text opens the selected addon's jump
-- list.
-- The game doesn't repeat a held key for a frame (only for its own edit boxes),
-- so Backspace, Delete and the arrows repeat here: after REPEAT_DELAY, every
-- REPEAT_RATE, until the key comes up.
-- ---------------------------------------------------------------------------
local REPEAT_DELAY, REPEAT_RATE = 0.45, 0.045
local REPEATS = { BACKSPACE = true, DELETE = true, UP = true, DOWN = true, LEFT = true, RIGHT = true }
local held, heldNext -- the key being held, and when it next repeats
-- positions are byte offsets into the text, 0 to #query, always between two characters
local cursor = 0 -- where typing goes
local anchor     -- the other end of the selection, or nil
local scroll = 0 -- how much of a long text has moved out of the box on the left

-- the position after the character that starts at i, and before the one that ends at i
local function After(s, i)
	if i >= #s then return #s end
	local b = s:byte(i + 1)
	local n = b >= 240 and 4 or b >= 224 and 3 or b >= 192 and 2 or 1
	return math.min(#s, i + n)
end

local function Before(s, i)
	if i <= 0 then return 0 end
	local j = i
	while j > 1 do
		local b = s:byte(j)
		if b < 128 or b >= 192 then break end
		j = j - 1
	end
	return j - 1
end

-- the start of the word before i, and the start of the word after it
local function WordBefore(s, i)
	while i > 0 and s:sub(i, i):find("%s") do i = i - 1 end
	while i > 0 and not s:sub(i, i):find("%s") do i = i - 1 end
	return i
end

local function WordAfter(s, i)
	local n = #s
	while i < n and not s:sub(i + 1, i + 1):find("%s") do i = i + 1 end
	while i < n and s:sub(i + 1, i + 1):find("%s") do i = i + 1 end
	return i
end

-- both ends of the selection, or nothing
local function Selection()
	if anchor and anchor ~= cursor then return math.min(anchor, cursor), math.max(anchor, cursor) end
end

-- how wide a piece of the text is drawn (measured with a dot after it: a space at the end counts)
local function Width(sb, s)
	if s == "" then return 0 end
	sb.measure:SetText(".")
	local dot = tonumber(sb.measure:GetStringWidth()) or 0
	sb.measure:SetText(s .. ".")
	return math.max(0, (tonumber(sb.measure:GetStringWidth()) or 0) - dot)
end

-- draw the text, the cursor and the selection. A text wider than the box slides so the
-- cursor is always in it: nothing is drawn outside the box.
local function ShowQuery()
	local sb = menu.search
	local room = math.max((tonumber(sb:GetWidth()) or 0) - 36, 40)
	if cursor < scroll then scroll = cursor end
	while scroll < cursor and Width(sb, query:sub(scroll + 1, cursor)) > room do scroll = After(query, scroll) end
	while scroll > 0 and Width(sb, query:sub(Before(query, scroll) + 1)) <= room do scroll = Before(query, scroll) end
	sb.text:SetWidth(room)
	sb.text:SetText(query:sub(scroll + 1))
	sb.hint:SetShown(query == "" and not typing)
	local a, b = Selection()
	if a then
		local x1 = a > scroll and Width(sb, query:sub(scroll + 1, a)) or 0
		local x2 = math.min(room, Width(sb, query:sub(scroll + 1, b)))
		sb.selection:ClearAllPoints()
		sb.selection:SetPoint("LEFT", sb.text, "LEFT", x1 - 1, 0)
		sb.selection:SetWidth(math.max(2, x2 - x1 + 2))
	end
	sb.selection:SetShown(a ~= nil)
	sb.caret:ClearAllPoints()
	sb.caret:SetPoint("LEFT", sb.text, "LEFT", math.min(room, Width(sb, query:sub(scroll + 1, cursor))) + 1, 0)
	sb.caret:SetShown(typing and not a)
	sb.blink = 0
end

-- the text changed: the list starts from the top again
local function Edited()
	offset = 0
	ShowQuery()
	Refresh()
end

local function SetQuery(q)
	query = q or ""
	cursor, anchor, scroll = #query, nil, 0
	Edited()
end

local function SelectAll()
	if query ~= "" then anchor, cursor = 0, #query else anchor = nil end
	ShowQuery()
end

local function StartTyping()
	typing = true
	menu:EnableKeyboard(true)
	if not InCombatLockdown() and menu.SetPropagateKeyboardInput then menu:SetPropagateKeyboardInput(false) end
	ShowQuery()
end

local function StopTyping()
	typing, held, anchor = false, nil, nil
	menu:EnableKeyboard(false)
	ShowQuery()
end

-- take the selection out of the text (true if there was one)
local function DeleteSelection()
	local a, b = Selection()
	if not a then return false end
	query = query:sub(1, a) .. query:sub(b + 1)
	cursor, anchor = a, nil
	return true
end

-- type text at the cursor, over the selection if there is one, up to the search's length
local function Insert(text)
	local changed = DeleteSelection()
	local room = MAX_QUERY - #query
	if room > 0 and text ~= "" then
		if #text > room then
			text = text:sub(1, room)
			-- not through the middle of a character
			while #text > 0 and After(text, Before(text, #text)) ~= #text do text = text:sub(1, Before(text, #text)) end
			local last = Before(text, #text)
			local b = text:byte(last + 1)
			if b and b >= 192 and #text - last < (b >= 240 and 4 or b >= 224 and 3 or 2) then text = text:sub(1, last) end
		end
		query = query:sub(1, cursor) .. text .. query:sub(cursor + 1)
		cursor = cursor + #text
		changed = changed or text ~= ""
	end
	if changed then Edited() end
end

-- Backspace and Delete: the selection, else the character (with Ctrl, the word) before or after the cursor
local function Backspace()
	if DeleteSelection() then return Edited() end
	if cursor == 0 then return end
	local to = IsControlKeyDown() and WordBefore(query, cursor) or Before(query, cursor)
	query = query:sub(1, to) .. query:sub(cursor + 1)
	cursor = to
	Edited()
end

local function Delete()
	if DeleteSelection() then return Edited() end
	if cursor >= #query then return end
	local to = IsControlKeyDown() and WordAfter(query, cursor) or After(query, cursor)
	query = query:sub(1, cursor) .. query:sub(to + 1)
	Edited()
end

-- move the cursor to a position; with Shift held the selection grows or shrinks to it
local function MoveTo(to)
	if IsShiftKeyDown() then anchor = anchor or cursor else anchor = nil end
	cursor = to
	if anchor == cursor then anchor = nil end
	ShowQuery()
end

-- Left, Right, Home and End
local function MoveCursor(key)
	local a, b = Selection()
	local shift, ctrl = IsShiftKeyDown(), IsControlKeyDown()
	if key == "HOME" then
		MoveTo(0)
	elseif key == "END" then
		MoveTo(#query)
	elseif key == "LEFT" then
		-- without Shift a selection collapses to its near end
		MoveTo((a and not shift) and a or (ctrl and WordBefore(query, cursor) or Before(query, cursor)))
	else
		MoveTo((a and not shift) and b or (ctrl and WordAfter(query, cursor) or After(query, cursor)))
	end
end

-- a click in the box, x pixels from the start of the drawn text: the cursor goes to the nearest gap
local function ClickAt(x)
	local sb = menu.search
	local best, bestGap, i = scroll, math.huge, scroll
	while true do
		local gap = math.abs(Width(sb, query:sub(scroll + 1, i)) - x)
		if gap < bestGap then best, bestGap = i, gap end
		if i >= #query then break end
		i = After(query, i)
	end
	MoveTo(best)
end

-- the key (with its modifiers) is Launchpad's own key binding: it closes the menu, as it opened it
local function IsOwnKey(key)
	if not GetBindingKey then return false end
	local combo = (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "")
		.. (IsShiftKeyDown() and "SHIFT-" or "") .. key
	for _, k in ipairs({ GetBindingKey("LAUNCHPAD_TOGGLE") }) do
		if k == combo then return true end
	end
	return false
end

-- Enter in the search box commits the search: the text and its results stay, anything still being
-- looked up is looked up now, and the keyboard goes back to the game. It opens nothing (a click
-- on a result does that, or Ctrl+Enter), so the next Enter opens chat as it always does, with the
-- menu still up to link from.
local function Commit()
	local q = Query()
	if #q >= L.SEARCH_MIN and L.ProvidersOn() and not providerCache[q] then
		pendingQuery = nil
		providerCache[q] = L.SearchProviders(q, providerMore[q])
	end
	StopTyping()
	Refresh()
end

local function Enter(key)
	local i = selected or FirstEntry(1, 1)
	local it = i and items[i]
	if not Selectable(it) then return end
	if it.window then
		RunWindow(it.window, key)
	else
		Run(it, "LeftButton")
	end
end

-- isRepeat: a held key repeating (from the search box's OnUpdate), not a new press
local function OnKeyDown(self, key, isRepeat)
	-- a key passed on to the game (Enter for a game window) is passed on once only
	if not InCombatLockdown() and self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(false) end
	if not isRepeat then
		if REPEATS[key] then held, heldNext = key, GetTime() + REPEAT_DELAY else held = nil end
	end
	if IsOwnKey(key) then
		swallowChar = true
		self:Hide()
	elseif key == "A" and IsControlKeyDown() then
		SelectAll()
	elseif key == "BACKSPACE" then
		Backspace()
	elseif key == "DELETE" then
		Delete()
	elseif JumpKey(key) then
		-- an open jump list took it
		return
	elseif key == "RIGHT" and cursor == #query and not Selection() and not IsShiftKeyDown() and not IsControlKeyDown() then
		-- nowhere further to go in the text: the selected addon's jump list
		held = nil
		local row = selected and slots[selected - offset]
		if row and row:IsShown() and row.item and row.item.entry then ShowJump(row, true) end
	elseif key == "LEFT" or key == "RIGHT" or key == "HOME" or key == "END" then
		MoveCursor(key)
	elseif key == "ESCAPE" then
		if query ~= "" then SetQuery("") else self:Hide() end
	elseif key == "ENTER" or key == "NUMPADENTER" then
		if IsControlKeyDown() then
			-- Ctrl+Enter opens the selected result, as a click on it does
			Enter((IsAltKeyDown() and "ALT-" or "") .. "CTRL-" .. (IsShiftKeyDown() and "SHIFT-" or "") .. key)
		else
			Commit()
		end
	elseif key == "UP" then
		Move(-1)
	elseif key == "DOWN" then
		Move(1)
	elseif key == "TAB" then
		Move(IsShiftKeyDown() and -1 or 1)
	end
end

local function OnKeyUp(_, key)
	if key == held then held = nil end
end

-- the held key's repeats (called from the search box's OnUpdate)
local function RepeatHeld()
	if held and typing and GetTime() >= heldNext then
		heldNext = GetTime() + REPEAT_RATE
		OnKeyDown(menu, held, true)
	end
end

local function OnChar(_, ch)
	if swallowChar then
		swallowChar = false
		return
	end
	-- Ctrl and Alt with a letter are commands (Ctrl+A), not typing
	if IsControlKeyDown() or IsAltKeyDown() then return end
	if not typing then return end
	Insert(ch)
end

-- ---------------------------------------------------------------------------
-- Shift-click into the search. With the menu open, a shift-click on an item in
-- your bags, a link in chat, a quest in the quest log or anything else that
-- would link to chat puts its name in the search box instead. The game sends
-- every such link through one function (ChatFrameUtil.InsertLink); Launchpad
-- watches it go by. It's watched from outside, never replaced: replacing it
-- taints the game's own code. That means the click's other meaning still
-- happens: a shift-clicked quest is also tracked or untracked, as the quest log
-- does. A shift-clicked stack would also open the split-stack box, so that box
-- is closed again when it opens in the very click the link came from.
-- A link is left alone while a chat box (or any other text box) has the
-- keyboard: it's going there.
-- ---------------------------------------------------------------------------
local tookLinkAt -- GetTime() of the click a link was taken from

local function LinkName(link)
	local name = link:match("|h%[(.-)%]|h") or link:match("%[(.-)%]") or link
	name = L.Plain(name)
	if name == "" then return nil end
	-- no longer than the search takes, cut at a word
	if #name > MAX_QUERY then
		name = name:sub(1, MAX_QUERY)
		name = name:match("^(.*%S)%s+%S*$") or name
		-- not through the middle of a character
		name = name:gsub("[\194-\244][\128-\191]*$", function(last)
			local lead = last:byte(1)
			local need = lead >= 240 and 4 or lead >= 224 and 3 or 2
			return #last == need and last or ""
		end)
	end
	return name
end

local sendingLink = false -- Launchpad is sending a link out itself: not one to take into the search

-- whether a chat box is open (the game's own answer)
local function ChatOpen()
	local util = rawget(_G, "ChatFrameUtil")
	local ask = (type(util) == "table" and util.GetActiveWindow) or rawget(_G, "ChatEdit_GetActiveWindow")
	if type(ask) ~= "function" then return false end
	local ok, box = pcall(ask)
	return ok and box ~= nil and box ~= false
end

-- Send a link where the game would send any shift-clicked link: the open chat box, or the auction
-- house search, a macro, a profession search and so on, by the game's own function and in its own
-- order. If nothing takes it, chat opens with the link in it. The menu stays open.
local function SendLink(link)
	local util = rawget(_G, "ChatFrameUtil")
	local insert = (type(util) == "table" and util.InsertLink) or rawget(_G, "ChatEdit_InsertLink")
	local took = false
	if type(insert) == "function" then
		sendingLink = true
		local ok, result = pcall(insert, link)
		sendingLink = false
		took = ok and result and true or false
	end
	if not took then
		local open = (type(util) == "table" and util.OpenChat) or rawget(_G, "ChatFrame_OpenChat")
		if type(open) == "function" then pcall(open, link) end
	end
	-- the keyboard is the chat box's (or that window's) now
	if typing then StopTyping() end
end

-- a shift-click on a result: link it, if its addon can say what its link is
local function LinkItem(it)
	local r = it and it.action
	if not (r and r.kind == "found" and not r.more and type(r.provider.Link) == "function") then return false end
	local ok, link = pcall(r.provider.Link, r)
	if not ok or type(link) ~= "string" or link == "" then return false end
	SendLink(link)
	return true
end

local function TakeLink(link)
	if sendingLink then return end
	if not (menu and menu:IsShown()) or type(link) ~= "string" then return end
	local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
	if focus then return end
	local name = LinkName(link)
	if not name then return end
	tookLinkAt = GetTime()
	if not typing then StartTyping() end
	SetQuery(name)
end

local linksHooked, splitHooked = false, false
local function HookLinks()
	if not linksHooked then
		local util = rawget(_G, "ChatFrameUtil")
		if type(util) == "table" and type(util.InsertLink) == "function" then
			hooksecurefunc(util, "InsertLink", TakeLink)
			linksHooked = true
		elseif type(rawget(_G, "ChatEdit_InsertLink")) == "function" then
			hooksecurefunc("ChatEdit_InsertLink", TakeLink)
			linksHooked = true
		end
	end
	local split = rawget(_G, "StackSplitFrame")
	if not splitHooked and type(split) == "table" and split.HookScript then
		splitHooked = true
		split:HookScript("OnShow", function(self)
			if tookLinkAt and tookLinkAt == GetTime() then self:Hide() end
		end)
	end
end

-- ---------------------------------------------------------------------------
-- Rows
-- ---------------------------------------------------------------------------
-- where a row's tooltip goes: beside the whole menu, on the side away from the screen's edge
local function TipSide(isSide)
	if menu.tipLeft then return "TOPRIGHT", "TOPLEFT", isSide and -(W + 6) or -7 end
	return "TOPLEFT", "TOPRIGHT", isSide and 7 or ((menu:GetWidth() or W) - (W - 8) + 6)
end

local function WindowTip(w, owner, point, rel, x)
	GameTooltip:SetOwner(owner, "ANCHOR_NONE")
	GameTooltip:ClearAllPoints()
	GameTooltip:SetPoint(point, owner, rel, x, 0)
	GameTooltip:AddLine(w.label, 1, 1, 1)
	if w.mode == "tab" then GameTooltip:AddLine("The character window's " .. w.label .. " tab", 0.8, 0.8, 0.8) end
	GameTooltip:AddLine("The game's own window (out of combat)", 0.8, 0.8, 0.8)
	GameTooltip:Show()
end

local function RowEnter(b)
	local it = b.item
	local x = Selectable(it)
	if not x then return end
	if b.isSide then
		b.sel:Show()
	else
		for i, s in ipairs(slots) do if s == b then selected = i + offset end end
		PaintSelection()
	end
	local point, rel, dx = TipSide(b.isSide)
	menu.tipItem, menu.tipOwner = x, b
	if it.entry then
		menu.tipHow = L.ShowTip(x, b, point, rel, dx)
	elseif it.window then
		menu.tipHow = "action"
		WindowTip(x, b, point, rel, dx)
	else
		menu.tipHow = "action"
		L.ShowActionTip(x, b, point, rel, dx)
	end
end

local function RowLeave(b)
	if b.isSide then b.sel:Hide() end
	if menu.tipOwner == b then
		if menu.tipHow == "action" then GameTooltip:Hide() else L.HideTip(menu.tipItem, b, menu.tipHow) end
		menu.tipItem, menu.tipOwner, menu.tipHow = nil, nil, nil
	end
end

local function Row(parent, withStar)
	local b = CreateFrame("Button", nil, parent)
	b:SetHeight(ROW_H)
	b:RegisterForClicks("AnyUp")
	b.sel = Fill(b, "BACKGROUND", C.hover)
	b.sel:SetAllPoints()
	b.sel:Hide()
	b.bar = b:CreateTexture(nil, "ARTWORK")
	b.bar:SetColorTexture(AR, AG, AB, 1)
	b.bar:SetPoint("TOPLEFT", 0, -4)
	b.bar:SetPoint("BOTTOMLEFT", 0, 4)
	b.bar:SetWidth(2)
	b.bar:Hide()
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetSize(20, 20)
	b.icon:SetPoint("LEFT", b, "LEFT", 12, 0)
	-- right edge: a tick for the worn set / active talents, or the pin star; a dim note before it
	b.check = b:CreateTexture(nil, "OVERLAY")
	b.check:SetTexture(CHECK)
	b.check:SetSize(18, 18)
	b.check:SetPoint("RIGHT", b, "RIGHT", -5, 0)
	b.check:SetVertexColor(AR, AG, AB)
	b.check:Hide()
	b.note = Text(b, 11, C.text3)
	b.note:SetJustifyH("RIGHT")
	b.note:SetPoint("RIGHT", b, "RIGHT", -26, 0)
	b.text = Text(b, 13, C.text)
	b.text:SetPoint("LEFT", b.icon, "RIGHT", 9, 0)
	b.text:SetPoint("RIGHT", b.note, "LEFT", -6, 0)
	b.head = Text(b, 10, C.text3)
	b.head:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 12, 5)
	b.head:SetPoint("RIGHT", b, "RIGHT", -10, 0)
	b.count = Text(b, 10, C.text3)
	b.count:SetJustifyH("RIGHT")
	b.count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -12, 5)
	b.count:Hide()
	b.rule = Fill(b, "BORDER", C.line)
	b.rule:SetPoint("TOPLEFT", b, "TOPLEFT", 12, -3)
	b.rule:SetPoint("TOPRIGHT", b, "TOPRIGHT", -10, -3)
	b.rule:SetHeight(1)
	b.rule:Hide()

	if withStar then
		-- the star: pinned entries sit at the top of the menu
		local star = CreateFrame("Button", nil, b)
		star:SetSize(14, 14)
		star:SetPoint("RIGHT", b, "RIGHT", -8, 0)
		star.tex = star:CreateTexture(nil, "ARTWORK")
		star.tex:SetAllPoints()
		star.tex:SetTexture(STAR)
		star:SetScript("OnClick", function()
			local e = b.item and b.item.entry
			if e then L.SetPinned(e, not L.IsPinned(e)) end
		end)
		star:SetScript("OnEnter", function(self)
			self:SetAlpha(1)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(self.pinned and "Unpin" or "Pin to the top", 1, 1, 1)
			GameTooltip:Show()
		end)
		star:SetScript("OnLeave", function(self)
			self:SetAlpha(self.pinned and 1 or 0.22)
			GameTooltip:Hide()
		end)
		b.star = star

		-- the arrow: the addon's jump list (its links), like the Start menu's
		local jump = CreateFrame("Button", nil, b)
		jump:SetSize(16, 16)
		jump:SetPoint("RIGHT", b, "RIGHT", -26, 0)
		jump.tex = jump:CreateTexture(nil, "ARTWORK")
		jump.tex:SetAllPoints()
		jump.tex:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
		jump:SetScript("OnEnter", function(self)
			self:SetAlpha(1)
			ShowJump(b)
		end)
		jump:SetScript("OnLeave", function(self) self:SetAlpha(0.45) end)
		jump:SetScript("OnClick", function() ShowJump(b) end)
		jump:Hide()
		b.jump = jump
	end

	b:SetScript("OnEnter", RowEnter)
	b:SetScript("OnLeave", RowLeave)
	b:SetScript("OnClick", function(self, mouseButton)
		-- a shift-click links a result that has a link (an item, a quest): the menu stays open
		if mouseButton == "LeftButton" and IsShiftKeyDown() and LinkItem(self.item) then return end
		-- a game window's row is covered by a secure button that takes its clicks
		if Selectable(self.item) and not self.item.window then Run(self.item, mouseButton) end
	end)
	b:Hide()
	return b
end

-- ---------------------------------------------------------------------------
-- The jump list: an addon's links beside its row, from the arrow (hover or
-- click) or the Right key. It sits over the right-hand column, above the game
-- windows' tiles, and closes a moment after the mouse leaves it and the arrow.
-- With the keyboard: Up/Down pick a link, Enter opens it, Left or Escape close it.
-- ---------------------------------------------------------------------------
-- where a tooltip goes from inside the menu: beside the whole menu, away from the screen's edge
local function BesideMenu(owner)
	local ol, orr, ml, mr = owner:GetLeft(), owner:GetRight(), menu:GetLeft(), menu:GetRight()
	if menu.tipLeft and ol and ml then return "TOPRIGHT", "TOPLEFT", -(ol - ml + 6) end
	if orr and mr and mr > orr then return "TOPLEFT", "TOPRIGHT", mr - orr + 6 end
	return "TOPLEFT", "TOPRIGHT", 6
end

local function PaintJump()
	for i, r in ipairs(flyout.rows) do
		local on = r:IsShown() and flyout.sel == i
		r.sel:SetShown(on and true or false)
		r.bar:SetShown(on and true or false)
	end
end

local function RunJump(i)
	local r = flyout.rows[i]
	local link = r and r:IsShown() and r.item and r.item.action
	if not link then return end
	menu:Hide()
	L.RunLink(link)
end

local function JumpRow(i)
	local r = Row(flyout, false)
	r:SetPoint("TOPLEFT", flyout, "TOPLEFT", 1, -(TILE_HEAD + (i - 1) * ROW_H))
	r:SetPoint("TOPRIGHT", flyout, "TOPRIGHT", -1, -(TILE_HEAD + (i - 1) * ROW_H))
	r:SetScript("OnEnter", function(self)
		flyout.sel = i
		PaintJump()
		local link = self.item and self.item.action
		if link then L.ShowActionTip(link, self, BesideMenu(self)) end
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	r:SetScript("OnClick", function() RunJump(i) end)
	flyout.rows[i] = r
	return r
end

local function CreateJump()
	flyout = CreateFrame("Frame", "LaunchpadJumpList", menu)
	flyout:SetFrameStrata("FULLSCREEN_DIALOG")
	flyout:SetClampedToScreen(true)
	flyout:EnableMouse(true)
	flyout:SetWidth(SIDE_W - 4)
	local bg = Fill(flyout, "BACKGROUND", C.bg)
	bg:SetAllPoints()
	Border(flyout, C.edge)
	local accent = flyout:CreateTexture(nil, "ARTWORK")
	accent:SetColorTexture(AR, AG, AB, 1)
	accent:SetPoint("TOPLEFT", 1, -1)
	accent:SetPoint("BOTTOMLEFT", 1, 1)
	accent:SetWidth(2)
	flyout.head = Text(flyout, 10, C.text3)
	flyout.head:SetPoint("TOPLEFT", flyout, "TOPLEFT", 13, -(TILE_HEAD - 17))
	flyout.rows = {}
	flyout.away = 0
	flyout:SetScript("OnUpdate", function(self, elapsed)
		if self.keyboard then return end
		if self:IsMouseOver() or (self.arrow and self.arrow:IsMouseOver()) then
			self.away = 0
			return
		end
		self.away = self.away + (elapsed or 0)
		if self.away > 0.4 then self:Hide() end
	end)
	flyout:SetScript("OnHide", function() GameTooltip:Hide() end)
	flyout:Hide()
	L.jumpList = flyout
end

-- b: an addon's row in the left column
ShowJump = function(b, viaKeyboard)
	local e = b and b.item and b.item.entry
	local links = e and linksByOwner[e.name]
	if not links then return end
	if not flyout then CreateJump() end
	if flyout:IsShown() and flyout.entry == e and not viaKeyboard then return end
	flyout.entry, flyout.arrow, flyout.away = e, b.jump, 0
	flyout.head:SetText(e.label:upper())
	local n = math.min(#links, SLOTS)
	for i = 1, n do
		local r = flyout.rows[i] or JumpRow(i)
		Draw(r, { action = links[i] })
		r.note:Hide() -- its own addon's name, which the heading already says
	end
	for i = n + 1, #flyout.rows do
		flyout.rows[i]:Hide()
		flyout.rows[i].item = nil
	end
	flyout:SetHeight(TILE_HEAD + n * ROW_H + 6)
	flyout:ClearAllPoints()
	-- its first link beside the addon's row, its heading beside the row above
	flyout:SetPoint("TOPLEFT", b, "TOPRIGHT", 2, TILE_HEAD)
	flyout.keyboard = viaKeyboard and true or false
	flyout.sel = viaKeyboard and 1 or nil
	PaintJump()
	flyout:Show()
end

HideJump = function()
	if flyout and flyout:IsShown() then flyout:Hide() end
end

-- the keyboard inside an open jump list (true: the key was its)
JumpKey = function(key)
	if not (flyout and flyout:IsShown() and flyout.keyboard) then return false end
	local n = 0
	for _, r in ipairs(flyout.rows) do if r:IsShown() then n = n + 1 end end
	if key == "UP" then
		flyout.sel = math.max(1, (flyout.sel or 1) - 1)
		PaintJump()
	elseif key == "DOWN" or key == "TAB" then
		flyout.sel = math.min(n, (flyout.sel or 0) + 1)
		PaintJump()
	elseif key == "ENTER" or key == "NUMPADENTER" then
		-- as in the list: Ctrl+Enter opens, plain Enter commits the search
		if not IsControlKeyDown() then return false end
		RunJump(flyout.sel or 1)
	elseif key == "LEFT" or key == "ESCAPE" then
		HideJump()
	else
		return false
	end
	return true
end

-- ---------------------------------------------------------------------------
-- Footer: you, Settings and Reload
-- ---------------------------------------------------------------------------
local function FootButton(parent, label, tip, onClick)
	local b = CreateFrame("Button", nil, parent)
	b.text = Text(b, 12, C.text2)
	b.text:SetText(label)
	b.text:SetPoint("CENTER")
	b:SetSize(math.max(40, (b.text:GetStringWidth() or 40) + 14), 24)
	b.bg = Fill(b, "BACKGROUND", C.hover)
	b.bg:SetAllPoints()
	b.bg:Hide()
	b:SetScript("OnEnter", function(self)
		self.bg:Show()
		self.text:SetTextColor(AR, AG, AB)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(tip, 1, 1, 1)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function(self)
		self.bg:Hide()
		self.text:SetTextColor(C.text2[1], C.text2[2], C.text2[3])
		GameTooltip:Hide()
	end)
	b:SetScript("OnClick", onClick)
	return b
end

local function UpdateFooter()
	local f = menu.foot
	if SetPortraitTexture then SetPortraitTexture(f.portrait, "player") end
	local name = UnitName("player") or "?"
	local className, classFile = UnitClass("player")
	local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
	f.name:SetText(name)
	if c then f.name:SetTextColor(c.r, c.g, c.b) else f.name:SetTextColor(C.text[1], C.text[2], C.text[3]) end
	local level = UnitLevel and UnitLevel("player")
	f.sub:SetText((level and level > 0 and ("Level " .. level .. " ") or "") .. (className or ""))
end

-- ---------------------------------------------------------------------------
-- The frame
-- ---------------------------------------------------------------------------
local function CreateMenu()
	menu = CreateFrame("Frame", "LaunchpadMenu", UIParent)
	menu:SetFrameStrata("DIALOG")
	menu:SetClampedToScreen(true)
	menu:EnableMouse(true)
	menu:SetWidth(W)
	menu:SetHeight(TOP + FOOT_H)
	local bg = Fill(menu, "BACKGROUND", C.bg)
	bg:SetAllPoints()
	Border(menu, C.edge)
	local accent = menu:CreateTexture(nil, "ARTWORK")
	accent:SetColorTexture(AR, AG, AB, 1)
	accent:SetPoint("TOPLEFT", 1, -1)
	accent:SetPoint("TOPRIGHT", -1, -1)
	accent:SetHeight(2)

	-- the search box, across the whole menu: click it (or open the menu with its key) to type
	local sb = CreateFrame("Button", "LaunchpadMenuSearch", menu)
	sb:SetHeight(SEARCH_H - 4)
	sb:SetPoint("TOPLEFT", menu, "TOPLEFT", PAD, -(PAD + 2))
	sb:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -PAD, -(PAD + 2))
	local field = Fill(sb, "BACKGROUND", C.field)
	field:SetAllPoints()
	Border(sb, C.line)
	local glass = sb:CreateTexture(nil, "ARTWORK")
	glass:SetTexture(SEARCH_ICON)
	glass:SetSize(14, 14)
	glass:SetPoint("LEFT", sb, "LEFT", 6, 0)
	glass:SetVertexColor(C.text2[1], C.text2[2], C.text2[3])
	sb.text = Text(sb, 13, C.text)
	sb.text:SetPoint("LEFT", sb, "LEFT", 24, 0)
	sb.caret = sb:CreateTexture(nil, "OVERLAY")
	sb.caret:SetColorTexture(AR, AG, AB, 1)
	sb.caret:SetSize(1, 14)
	sb.caret:SetPoint("LEFT", sb.text, "RIGHT", 1, 0)
	sb.caret:Hide()
	-- the highlight behind selected text (Ctrl+A, a double-click)
	sb.selection = sb:CreateTexture(nil, "ARTWORK")
	sb.selection:SetColorTexture(AR, AG, AB, 0.38)
	sb.selection:SetHeight(16)
	sb.selection:SetPoint("LEFT", sb.text, "LEFT", -1, 0)
	sb.selection:Hide()
	-- never shown: measures pieces of the text, for the cursor and the selection
	sb.measure = Text(sb, 13, C.text)
	sb.measure:Hide()
	sb.hint = Text(sb, 13, C.text3)
	sb.hint:SetPoint("LEFT", sb, "LEFT", 24, 0)
	sb.hint:SetText("Search addons, settings, game windows, gear and talents")
	sb.blink = 0
	sb:SetScript("OnUpdate", function(self, elapsed)
		if not typing then return end
		-- a chat box (or any other text box) has taken the keyboard: the search lets go of it
		if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() then return StopTyping() end
		self.blink = (self.blink + (elapsed or 0)) % 1
		self.caret:SetAlpha(self.blink < 0.55 and 1 or 0)
		RepeatHeld()
	end)
	sb:SetScript("OnClick", function(self)
		StartTyping()
		-- the cursor goes where the click was (with Shift, the selection reaches there)
		local left, scale, x = self.text:GetLeft(), self:GetEffectiveScale(), GetCursorPosition()
		if left and x and scale and scale > 0 then ClickAt(x / scale - left) end
	end)
	sb:SetScript("OnDoubleClick", function()
		StartTyping()
		SelectAll()
	end)
	sb:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Search", 1, 1, 1)
		GameTooltip:AddLine("Type, or shift-click an item, a link in chat or a quest to search for it.", 0.8, 0.8, 0.8, true)
		GameTooltip:AddLine("It edits like any text box: arrows, Home and End, Shift to select, Ctrl for a word.", 0.6, 0.6, 0.6, true)
		GameTooltip:AddLine("Enter keeps the search and gives the keyboard back, so the next Enter opens chat."
			.. " Click a result to open it (or Ctrl+Enter); shift-click an item or quest to link it.", 0.6, 0.6, 0.6, true)
		GameTooltip:Show()
	end)
	sb:SetScript("OnLeave", function() GameTooltip:Hide() end)
	menu.search = sb

	-- the keyboard, while typing: characters build the search, the other keys work it
	menu:SetScript("OnKeyDown", OnKeyDown)
	menu:SetScript("OnKeyUp", OnKeyUp)
	menu:SetScript("OnChar", OnChar)

	-- the left column: addons, and search results
	slots = {}
	for i = 1, SLOTS do
		local b = Row(menu, true)
		b:SetPoint("TOPLEFT", menu, "TOPLEFT", 1, -(TOP + (i - 1) * ROW_H))
		b:SetPoint("TOPRIGHT", menu, "TOPLEFT", W - 8, -(TOP + (i - 1) * ROW_H))
		slots[i] = b
	end
	menu.slots = slots
	menu.thumb = Fill(menu, "OVERLAY", { AR, AG, AB, 0.55 })
	menu.thumb:SetWidth(3)
	menu.thumb:Hide()

	-- the right-hand column: game windows, talents and gear sets, on a darker panel
	local side = CreateFrame("Frame", nil, menu)
	side:SetPoint("TOPLEFT", menu, "TOPLEFT", W, -(TOP - 4))
	side:SetPoint("BOTTOMRIGHT", menu, "BOTTOMRIGHT", -1, FOOT_H)
	local sbg = Fill(side, "BACKGROUND", C.side or C.foot)
	sbg:SetAllPoints()
	local sline = Fill(side, "BORDER", C.line)
	sline:SetPoint("TOPLEFT")
	sline:SetPoint("BOTTOMLEFT")
	sline:SetWidth(1)
	side:Hide()
	menu.side = side
	-- the game windows' heading; their tiles are secure buttons laid over the space under it
	side.gameHead = Text(side, 10, C.text3)
	side.gameHead:SetPoint("TOPLEFT", side, "TOPLEFT", 13, -(4 + TILE_HEAD - 17))
	side.gameHead:SetText("GAME")
	side.combatNote = Text(side, 11, C.text3)
	side.combatNote:SetPoint("TOPLEFT", side, "TOPLEFT", 13, -(4 + TILE_HEAD + 8))
	side.combatNote:SetPoint("RIGHT", side, "RIGHT", -10, 0)
	side.combatNote:SetWordWrap(true)
	side.combatNote:SetText("The game's windows open from here out of combat.")
	side.combatNote:Hide()
	sideRows = {}
	for i = 1, SLOTS do
		local b = Row(side, false)
		b.isSide = true
		sideRows[i] = b
	end
	menu.sideRows = sideRows

	-- footer
	local foot = CreateFrame("Frame", nil, menu)
	foot:SetPoint("BOTTOMLEFT", 1, 1)
	foot:SetPoint("BOTTOMRIGHT", -1, 1)
	foot:SetHeight(FOOT_H - 1)
	local fbg = Fill(foot, "BACKGROUND", C.foot)
	fbg:SetAllPoints()
	local fline = Fill(foot, "BORDER", C.line)
	fline:SetPoint("TOPLEFT")
	fline:SetPoint("TOPRIGHT")
	fline:SetHeight(1)
	foot.portrait = foot:CreateTexture(nil, "ARTWORK")
	foot.portrait:SetSize(28, 28)
	foot.portrait:SetPoint("LEFT", foot, "LEFT", 10, 0)
	foot.name = Text(foot, 13, C.text)
	foot.name:SetPoint("TOPLEFT", foot.portrait, "TOPRIGHT", 8, 1)
	foot.sub = Text(foot, 11, C.text3)
	foot.sub:SetPoint("BOTTOMLEFT", foot.portrait, "BOTTOMRIGHT", 8, 0)
	foot.reload = FootButton(foot, "Reload", "Reload the interface", function() ReloadUI() end)
	foot.reload:SetPoint("RIGHT", foot, "RIGHT", -8, 0)
	foot.settings = FootButton(foot, "Settings", "Launchpad's settings: minimap buttons, pins, keys, windows, gear and talents",
		function() menu:Hide(); L.OpenOptions() end)
	foot.settings:SetPoint("RIGHT", foot.reload, "LEFT", -2, 0)
	menu.foot = foot

	-- drag the menu by its footer or any empty part of it: it opens there from then on
	-- (/launchpad reset puts it back at the minimap button)
	menu:SetMovable(true)
	menu:RegisterForDrag("LeftButton")
	menu:SetScript("OnDragStart", function(self)
		-- the game windows' tiles are laid over the menu by position: out of the way while it moves
		HideSecure()
		HideJump()
		self:StartMoving()
	end)
	menu:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local left, top = self:GetLeft(), self:GetTop()
		if left and top and L.db then
			L.db.menuPos = { x = left, y = top }
			-- anchored by its top left corner, so it stays put as its size changes
			self:ClearAllPoints()
			self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
			self.tipLeft = left + (self:GetWidth() or W) / 2 > (UIParent:GetWidth() or 0) / 2
		end
		LayoutSecure()
	end)

	menu:EnableMouseWheel(true)
	menu:SetScript("OnMouseWheel", function(_, delta)
		offset = offset - delta * 3
		Render()
	end)
	-- a click anywhere else closes it, like the Start menu
	menu:SetScript("OnEvent", function(self, event)
		if event == "GLOBAL_MOUSE_DOWN" then
			local start = L.StartButton()
			-- a long jump list hangs outside the menu: a click on it is still a click inside
			local onJump = flyout and flyout:IsShown() and flyout:IsMouseOver()
			-- a shift-click elsewhere is a link on its way to the search box: the menu stays for it
			local linking = IsShiftKeyDown()
			-- with a chat box open the menu stays too: you're linking from it, and clicking into chat
			local chatting = ChatOpen()
			if not self:IsMouseOver() and not onJump and not linking and not chatting and not (start and start:IsMouseOver()) then
				self:Hide()
			end
		elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
			fighting = event == "PLAYER_REGEN_DISABLED"
			-- the secure buttons hide themselves as a fight starts (a state driver), and the
			-- search drops the game's windows; both come back when it ends
			Refresh()
		end
	end)
	menu:SetScript("OnHide", function(self)
		if self.tipOwner then
			if self.tipHow == "action" then GameTooltip:Hide() else L.HideTip(self.tipItem, self.tipOwner, self.tipHow) end
			self.tipItem, self.tipOwner, self.tipHow = nil, nil, nil
		end
		StopTyping()
		if not InCombatLockdown() and self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(false) end
		HideSecure()
		HideJump()
		for _, e in ipairs({ "GLOBAL_MOUSE_DOWN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
			pcall(self.UnregisterEvent, self, e)
		end
	end)
	if UISpecialFrames then table.insert(UISpecialFrames, "LaunchpadMenu") end
	HookLinks()
	menu:Hide()
	L.menu = menu
end

-- ---------------------------------------------------------------------------
-- The secure layer: buttons that click the game's own micro menu buttons (or
-- run a /click macro for a character tab), so the game's windows open as if
-- you'd clicked the game's buttons. On WoW Forever, opening them from addon
-- code taints them and secret values then break Blizzard's own code.
--   tiles:     the GAME grid at the top of the right-hand column
--   overlays:  invisible, over each game window the search found (the row under one draws it)
--   key proxy: Enter on a game window binds Enter to it for that one press and passes the key on,
--              so the game itself clicks it (a plain key handler can't run a secure action)
-- They live in their own secure frame on UIParent, placed over the menu by position,
-- never anchored to it: a secure child or anchor would make the menu protected, and then
-- it couldn't open or close in combat. A state driver hides them (and drops the Enter
-- binding) as a fight starts; secure frames can't be changed from addon code in combat.
-- ---------------------------------------------------------------------------
local root

local function Root()
	if root or InCombatLockdown() then return root end
	root = CreateFrame("Frame", "LaunchpadGameWindows", UIParent, "SecureHandlerStateTemplate")
	root:SetFrameStrata("DIALOG")
	root:SetSize(1, 1)
	root.tiles, root.overlays = {}, {}
	root:SetAttribute("_onstate-combat", [[ if newstate == "combat" then self:ClearBindings() self:Hide() end ]])
	if RegisterStateDriver then RegisterStateDriver(root, "combat", "[combat] combat; nocombat") end
	L.tiles = root
	return root
end

-- point a secure button at a window (out of combat): a click on its micro button, a tab macro, or nothing
-- (plain-call windows run from PostClick)
local function Configure(b, w)
	b.window = w
	if w.mode == "click" then
		b:SetAttribute("*type1", "click")
		b:SetAttribute("*clickbutton1", w.frame)
	elseif w.mode == "tab" then
		b:SetAttribute("*type1", "macro")
		b:SetAttribute("*macrotext1", L.TabMacro(w))
	else
		b:SetAttribute("*type1", nil)
	end
end

local function SecureButton(name, parent)
	local b = CreateFrame("Button", name, parent, "SecureActionButtonTemplate")
	b:RegisterForClicks("AnyUp")
	-- the ActionButtonUseKeyDown setting would otherwise make it act on key-down only and miss these clicks
	b:SetAttribute("useOnKeyDown", false)
	-- a character tab's macro follows the window's state: open it on the tab, switch to it, or close it
	b:SetScript("PreClick", function(self)
		local w = self.window
		if w and w.mode == "tab" and not InCombatLockdown() then self:SetAttribute("*macrotext1", L.TabMacro(w)) end
	end)
	b:SetScript("PostClick", function(self, mouseButton)
		local w = self.window
		GameTooltip:Hide()
		if w and w.mode == "call" and mouseButton == "LeftButton" then L.CallWindow(w) end
		L.HideMenu()
	end)
	return b
end

local function TileTip(b)
	local w = b.window
	if not w then return end
	local left, menuLeft, menuRight = b:GetLeft(), menu:GetLeft(), menu:GetRight()
	if menu.tipLeft and left and menuLeft then
		WindowTip(w, b, "TOPRIGHT", "TOPLEFT", -(left - menuLeft + 6))
	elseif left and menuRight then
		WindowTip(w, b, "TOPLEFT", "TOPRIGHT", menuRight - left - TILE_W + 6)
	else
		WindowTip(w, b, "BOTTOM", "TOP", 0)
	end
end

local function Tile(i)
	local b = root.tiles[i]
	if b then return b end
	b = SecureButton("LaunchpadGameWindow" .. i, root)
	b:SetSize(TILE_W, TILE_H)
	b.bg = Fill(b, "BACKGROUND", { 1, 1, 1, 0.035 })
	b.bg:SetAllPoints()
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.09)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetSize(24, 24)
	b.icon:SetPoint("TOP", b, "TOP", 0, -7)
	b.label = Text(b, 10, C.text2)
	b.label:SetJustifyH("CENTER")
	b.label:SetPoint("TOP", b.icon, "BOTTOM", 0, -4)
	b.label:SetWidth(TILE_W - 2)
	b:SetScript("OnEnter", TileTip)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	root.tiles[i] = b
	return b
end

-- an invisible secure button over a left-column row holding a game window: the row draws it,
-- this takes the click and passes the hover on to the row
local function Overlay(i)
	local b = root.overlays[i]
	if b then return b end
	b = SecureButton("LaunchpadWindowResult" .. i, root)
	b:SetScript("OnEnter", function(self) if self.row then RowEnter(self.row) end end)
	b:SetScript("OnLeave", function(self) if self.row then RowLeave(self.row) end end)
	root.overlays[i] = b
	return b
end

local function KeyProxy()
	local b = _G[PROXY]
	if b then return b end
	b = SecureButton(PROXY, root)
	-- driven by the Enter key's binding: act as the key goes down, then let go of the binding
	b:RegisterForClicks("AnyDown", "AnyUp")
	b:SetAttribute("useOnKeyDown", true)
	b:SetSize(1, 1)
	b:EnableMouse(false)
	b:SetScript("PostClick", function(self, _, down)
		if down == false then return end
		if not InCombatLockdown() and ClearOverrideBindings then ClearOverrideBindings(root) end
		L.HideMenu()
	end)
	root.proxy = b
	return b
end

-- open a game window from the keyboard: a plain call runs now; a secure one gets the key proxy,
-- Enter bound to it, and the key passed on to the game, which clicks it
RunWindow = function(w, key)
	if InFight() then
		L.Print(w.label .. " opens out of combat")
		return
	end
	if w.mode == "call" then
		menu:Hide()
		L.CallWindow(w)
		return
	end
	if not (Root() and SetOverrideBindingClick and menu.SetPropagateKeyboardInput) then return end
	local proxy = KeyProxy()
	Configure(proxy, w)
	SetOverrideBindingClick(root, true, key or "ENTER", PROXY, "LeftButton")
	menu:SetPropagateKeyboardInput(true)
end

-- the absolute spot of a frame's top-left corner, in UIParent's coordinates
local function Spot(f)
	local left, top = f:GetLeft(), f:GetTop()
	if not (left and top) then return nil end
	local scale = (f:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
	return left * scale, top * scale
end

-- (re)build and place the secure buttons over the menu: out of combat only
LayoutSecure = function()
	if InFight() or not (menu and menu:IsShown()) then return end
	local hasOverlay = false
	for i = 1, SLOTS do
		local it = slots[i]:IsShown() and slots[i].item
		if it and it.window then hasOverlay = true end
	end
	if #windows == 0 and not hasOverlay then
		if root then root:Hide() end
		return
	end
	if not Root() then return end
	-- the tiles, under the GAME heading
	for i, w in ipairs(windows) do
		local b = Tile(i)
		Configure(b, w)
		WindowIcon(b.icon, w)
		b.label:SetText(w.label)
		b:Show()
	end
	for i = #windows + 1, #root.tiles do root.tiles[i]:Hide() end
	local sx, sy = Spot(menu.side)
	if sx then
		local x0 = sx + (SIDE_W - TILE_COLS * TILE_W) / 2
		for i = 1, #windows do
			local b = root.tiles[i]
			local col, row = (i - 1) % TILE_COLS, math.floor((i - 1) / TILE_COLS)
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x0 + col * TILE_W, sy - 4 - TILE_HEAD - row * TILE_H)
		end
	end
	-- one over each game window in the search results
	local used = 0
	for i = 1, SLOTS do
		local row = slots[i]
		local it = row:IsShown() and row.item
		if it and it.window then
			local x, y = Spot(row)
			if x then
				used = used + 1
				local b = Overlay(used)
				Configure(b, it.window)
				b.row = row
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
				b:SetSize(row:GetWidth() or (W - 9), ROW_H)
				b:Show()
			end
		end
	end
	for i = used + 1, #root.overlays do
		root.overlays[i]:Hide()
		root.overlays[i].row = nil
	end
	root:SetFrameLevel((menu:GetFrameLevel() or 1) + 20)
	root:Show()
end

HideSecure = function()
	if root and not InCombatLockdown() then
		if ClearOverrideBindings then ClearOverrideBindings(root) end
		root:Hide()
	end
end

-- where you dragged the menu to (its top left corner, from the screen's bottom left), or nil
local function SavedPlace()
	local pos = L.db and L.db.menuPos
	if type(pos) == "table" and tonumber(pos.x) and tonumber(pos.y) then return pos.x, pos.y end
end

-- open towards the middle of the screen from the button, its edge in line with the button's;
-- or where you last dragged it to
local function Place(anchor)
	menu:ClearAllPoints()
	local px, py = SavedPlace()
	if px then
		menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", px, py)
		menu.tipLeft = px + (W + SIDE_W) / 2 > (UIParent:GetWidth() or 0) / 2
		return
	end
	local x, y = anchor and anchor.GetCenter and anchor:GetCenter()
	local w, h = UIParent:GetWidth(), UIParent:GetHeight()
	if anchor and type(x) == "number" and type(y) == "number" and w and h and w > 0 then
		local scale = (anchor:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
		x, y = x * scale, y * scale
		local right, top = x > w / 2, y > h / 2
		local point = (top and "TOP" or "BOTTOM") .. (right and "RIGHT" or "LEFT")
		local rel = (top and "BOTTOM" or "TOP") .. (right and "RIGHT" or "LEFT")
		menu:SetPoint(point, anchor, rel, 0, top and -4 or 4)
		menu.tipLeft = right
	else
		menu:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
		menu.tipLeft = false
	end
end

-- how: "click" (the minimap button), "key" (binding or Windows key: you can type straight away),
-- "command"; anchor: the frame to open from (Launchpad's minimap button by default)
function L.ShowMenu(how, anchor)
	if not L.db then return end
	if not menu then CreateMenu() end
	-- hand-made buttons found since the last look get tidied away too
	L.ApplyButtons()
	-- the slash commands links run: read again when an addon has loaded since the last look
	if L.slashStale then L.SlashMap(true) end
	offset, selected, query, swallowChar = 0, nil, "", false
	cursor, anchor, scroll = 0, nil, 0
	-- other addons' results may have changed since the menu was last open
	providerCache, providerMore, pendingQuery = {}, {}, nil
	fighting = InCombatLockdown() and true or false
	StopTyping()
	Place(anchor or L.StartButton())
	UpdateFooter()
	menu:Show()
	for _, e in ipairs({ "GLOBAL_MOUSE_DOWN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
		pcall(menu.RegisterEvent, menu, e)
	end
	Refresh()
	-- the secure buttons go over the menu again a frame later, when its position has settled
	C_Timer.After(0, function() if menu:IsShown() then LayoutSecure() end end)
	if how == "key" then
		-- next frame, so the key that opened the menu isn't typed into the search
		C_Timer.After(0, function() if menu:IsShown() then StartTyping() end end)
	end
end

function L.ToggleMenu(how, anchor)
	if menu and menu:IsShown() then
		menu:Hide()
	else
		L.ShowMenu(how, anchor)
	end
end

function L.HideMenu()
	if menu then menu:Hide() end
end

function L.MenuShown()
	return menu ~= nil and menu:IsShown()
end

-- redraw after pins, kept buttons, new icons, gear or talents change
function L.RefreshMenu()
	if menu and menu:IsShown() then Refresh() end
end

-- the menu's drawing helpers, for Launchpad's other windows (Setup.lua)
L.UI = { Fill = Fill, Border = Border, Text = Text, C = C, accent = { AR, AG, AB } }

-- for tests and /launchpad debug
function L.MenuItems() return items, sideItems end
function L.SetQuery(q) if menu then SetQuery(q) end end
function L.SearchState() return query, cursor, Selection() end
function L.SearchClick(x) if menu then StartTyping() ClickAt(x) end end
function L.Typing() return typing end
function L.StartTyping() if menu then StartTyping() end end
