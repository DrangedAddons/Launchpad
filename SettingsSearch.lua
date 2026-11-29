-- Settings in the menu's search: type "swing" and get the options that mention it, from
-- the game and from your addons, each under its own heading. A click opens that page.
--
-- There is no one list of every addon's options, so this reads the three places that
-- keep one. Anything new you install is picked up from the same places, with no list of
-- addons kept here:
--   the game's Settings window   every category, and every setting on a page the game lays
--                                out itself (all of the game's own, and addons that use the
--                                game's layout). A page an addon draws itself is found by
--                                its name only: the game knows nothing of what's on it.
--   Ace3 (AceConfig)             every addon that registers an options table: its groups
--                                and options, by name. Opens the Ace window on that group.
--   EllesmereUI                  it has no public list, but every option it builds goes
--                                through one function. Launchpad listens there, so it knows
--                                the pages EllesmereUI has built so far this session;
--                                EllesmereUI builds the rest when its own search box is
--                                used. One result always hands your text to that search.
-- An addon with its own hand-made settings window (no Ace, no game layout) can't be read;
-- it can add results itself with Launchpad.AddSearchProvider.
--
-- Everything is read, nothing is written: no fields are set on the game's settings, so
-- its own code isn't tainted. The game's Settings window and EllesmereUI's don't open in
-- combat.
local _, ns = ...
local L = ns.L
local Plain = L.Plain

local GEAR = "Interface\\Icons\\INV_Misc_Gear_01"
local PER_GROUP = 6 -- rows under a heading before its "+N more" row
local MORE_STEP = 20
local GAME, PAGES, EUI = "Game settings", "Addon settings pages", "EllesmereUI settings"
local UI_NAME = "Launchpad-1.0" -- the name Ace is asked under

-- the game's and Ace's entries: { label, hay (lower-case text to search), group, note, tip, icon, open }
local index
local stale = true
local counts = { game = 0, pages = 0, ace = 0 }

local function Lower(...)
	local t = {}
	for i = 1, select("#", ...) do
		local s = select(i, ...)
		if type(s) == "string" and s ~= "" then t[#t + 1] = s:lower() end
	end
	return table.concat(t, " ")
end

local function Call(obj, method, ...)
	local fn = type(obj) == "table" and obj[method]
	if type(fn) ~= "function" then return nil end
	local ok, a = pcall(fn, obj, ...)
	if ok then return a end
	return nil
end

-- ---------------------------------------------------------------------------
-- The game's Settings window
-- ---------------------------------------------------------------------------
local function OpenCategory(id, scrollTo)
	if InCombatLockdown() then
		L.Print("the game's settings open out of combat")
		return
	end
	local settings = rawget(_G, "Settings")
	if type(settings) == "table" and type(settings.OpenToCategory) == "function" then
		-- the game opens its own window, on that page and scrolled to that setting
		pcall(settings.OpenToCategory, id, scrollTo)
	end
end

local function IsAddonCategory(cat)
	local settings = rawget(_G, "Settings")
	local sets = type(settings) == "table" and settings.CategorySet
	local set = Call(cat, "GetCategorySet")
	return type(sets) == "table" and set ~= nil and set == sets.AddOns
end

local function AddCategory(panel, cat, parents, top, depth)
	if type(cat) ~= "table" or depth > 4 then return end
	local name = Call(cat, "GetName")
	local id = Call(cat, "GetID")
	if type(name) ~= "string" or name == "" or id == nil then return end
	name = Plain(name)
	local addon = IsAddonCategory(cat)
	top = top or name
	local where = parents and (parents .. " > " .. name) or name
	-- the page itself
	index[#index + 1] = {
		label = name, hay = Lower(name), group = addon and PAGES or GAME, page = true,
		note = parents or (addon and "Options > AddOns" or "Options"), icon = GEAR,
		open = function() OpenCategory(id) end,
	}
	if addon then counts.pages = counts.pages + 1 else counts.game = counts.game + 1 end
	-- its settings, where the game lays the page out (an addon's own canvas has none to read)
	local layout = Call(panel, "GetLayout", cat)
	if type(layout) == "table" and Call(layout, "IsVerticalLayout") and type(layout.EnumerateInitializers) == "function" then
		pcall(function()
			for _, init in layout:EnumerateInitializers() do
				local label = Call(init, "GetName")
				if type(label) == "string" and label ~= "" and Call(init, "ShouldShow") ~= false then
					label = Plain(label)
					local tip = Call(init, "GetTooltip")
					tip = type(tip) == "string" and tip ~= "" and Plain(tip) or nil
					local tags = type(init.searchTags) == "table" and table.concat(init.searchTags, " ") or nil
					if label ~= "" then
						index[#index + 1] = {
							label = label, hay = Lower(label, tags, tip, where), tip = tip, icon = GEAR,
							group = addon and (top .. " settings") or GAME, note = where,
							open = function() OpenCategory(id, label) end,
						}
						if addon then counts.pages = counts.pages + 1 else counts.game = counts.game + 1 end
					end
				end
			end
		end)
	end
	local subs = Call(cat, "GetSubcategories")
	for _, sub in ipairs(type(subs) == "table" and subs or {}) do
		AddCategory(panel, sub, where, top, depth + 1)
	end
end

local function ReadGame()
	local panel = rawget(_G, "SettingsPanel")
	if type(panel) ~= "table" then return end
	local list = Call(panel, "GetAllCategories")
	if type(list) ~= "table" then list = Call(Call(panel, "GetCategoryList"), "GetAllCategories") end
	for _, cat in ipairs(type(list) == "table" and list or {}) do
		AddCategory(panel, cat, nil, nil, 1)
	end
end

-- ---------------------------------------------------------------------------
-- Ace3: every options table registered with AceConfigRegistry
-- ---------------------------------------------------------------------------
local function OpenAce(app, path)
	local dialog = LibStub and LibStub("AceConfigDialog-3.0", true)
	if not dialog then return end
	if #path > 0 then pcall(dialog.SelectGroup, dialog, app, unpack(path)) end
	pcall(dialog.Open, dialog, app)
end

-- a name or description: the text itself, or a function given the option's info
local function AceText(v, info)
	if type(v) == "function" then
		local ok, r = pcall(v, info)
		v = ok and r or nil
	end
	return type(v) == "string" and Plain(v) or nil
end

-- hidden: true, a function, or the name of a method on the option's handler
local function AceHidden(opt, info)
	local v = opt.dialogHidden
	if v == nil then v = opt.guiHidden end
	if v == nil then v = opt.hidden end
	if type(v) == "string" then
		local h = info.handler
		v = type(h) == "table" and type(h[v]) == "function" and Call(h, v, info) or false
	elseif type(v) == "function" then
		local ok, r = pcall(v, info)
		v = ok and r or false
	end
	return v and true or false
end

local function AceInfo(app, root, opt, handler, path, key)
	local info = { options = root, appName = app, option = opt, type = opt.type, handler = handler, arg = opt.arg,
		uiType = "dialog", uiName = UI_NAME }
	for i, k in ipairs(path) do info[i] = k end
	info[#info + 1] = key
	return info
end

-- group: the options group being walked; path: the keys to the page it's shown on;
-- pages: those pages' names; seen: tables already walked (an options table can loop)
local function AddAceGroup(app, title, root, group, handler, keys, path, pages, seen, depth)
	if depth > 8 or seen[group] or type(group.args) ~= "table" then return end
	seen[group] = true
	for key, opt in pairs(group.args) do
		if type(opt) == "table" and opt.type ~= "header" and opt.type ~= "description" then
			local h = opt.handler or handler
			local info = AceInfo(app, root, opt, h, keys, key)
			local name = AceText(opt.name, info)
			if name and name ~= "" and not AceHidden(opt, info) then
				local subKeys = {}
				for i, k in ipairs(keys) do subKeys[i] = k end
				subKeys[#subKeys + 1] = key
				local where = #pages > 0 and table.concat(pages, " > ") or title
				if opt.type == "group" then
					-- a page of its own unless it's drawn inside its parent
					local subPath, subPages = path, pages
					if not opt.inline then
						subPath, subPages = subKeys, {}
						for i, p in ipairs(pages) do subPages[i] = p end
						subPages[#subPages + 1] = name
						index[#index + 1] = { label = name, hay = Lower(name, where), group = title .. " settings", note = where,
							app = app, open = function() OpenAce(app, subPath) end }
						counts.ace = counts.ace + 1
					end
					AddAceGroup(app, title, root, opt, h, subKeys, subPath, subPages, seen, depth + 1)
				else
					local tip = AceText(opt.desc, info)
					index[#index + 1] = { label = name, hay = Lower(name, tip, where), tip = tip, group = title .. " settings",
						note = where, app = app, open = function() OpenAce(app, path) end }
					counts.ace = counts.ace + 1
				end
			end
		end
	end
end

local function ReadAce()
	local reg = LibStub and LibStub("AceConfigRegistry-3.0", true)
	if type(reg) ~= "table" or type(reg.IterateOptionsTables) ~= "function" or type(reg.GetOptionsTable) ~= "function" then return end
	local apps = {}
	pcall(function()
		for app in reg:IterateOptionsTables() do
			if type(app) == "string" then apps[#apps + 1] = app end
		end
	end)
	table.sort(apps)
	for _, app in ipairs(apps) do
		local ok, root = pcall(reg.GetOptionsTable, reg, app, "dialog", UI_NAME)
		if ok and type(root) == "table" then
			local title = AceText(root.name, { options = root, appName = app, option = root, type = root.type,
				handler = root.handler, uiType = "dialog", uiName = UI_NAME })
			if not title or title == "" then title = app end
			pcall(AddAceGroup, app, title, root, root, root.handler, {}, {}, {}, {}, 1)
		end
	end
end

local function BuildIndex()
	index, stale = {}, false
	counts.game, counts.pages, counts.ace = 0, 0, 0
	pcall(ReadGame)
	pcall(ReadAce)
end

-- ---------------------------------------------------------------------------
-- EllesmereUI: the entries its own search registers, as they're built
-- ---------------------------------------------------------------------------
local euiEntries, euiSeen, euiWrapped = {}, {}, false

local function Ellesmere()
	local eui = rawget(_G, "EllesmereUI")
	return type(eui) == "table" and eui or nil
end

local function ListenToEllesmere()
	local eui = Ellesmere()
	if euiWrapped or not eui or type(eui._RegisterSearchEntry) ~= "function" then return end
	euiWrapped = true
	local register = eui._RegisterSearchEntry
	-- the same call, passed straight through; Launchpad only notes what comes back
	eui._RegisterSearchEntry = function(...)
		local entry = register(...)
		if type(entry) == "table" and not euiSeen[entry] and type(entry.label) == "string" then
			euiSeen[entry] = true
			euiEntries[#euiEntries + 1] = entry
		end
		return entry
	end
end

-- where an entry lives, to read: "Unit Frames > Main Frames > Portrait"
-- (its own ctx field is a run of lower-case search words, not a path)
local function TitleCase(s)
	return (tostring(s):lower():gsub("(%a)([%w']*)", function(a, rest) return a:upper() .. rest end))
end

local function EllesmerePath(eui, entry)
	local title = Call(eui, "GetModuleTitle", entry.module)
	if type(title) ~= "string" or title == "" then title = tostring(entry.module or ""):gsub("^EllesmereUI", "") end
	local parts = {}
	for _, part in ipairs({ title, entry.page, entry.section and TitleCase(entry.section) }) do
		if type(part) == "string" and part ~= "" then parts[#parts + 1] = Plain(part) end
	end
	return table.concat(parts, " > ")
end

local function OpenEllesmere(entry)
	local eui = Ellesmere()
	if not eui then return end
	if InCombatLockdown() then
		L.Print("EllesmereUI's settings open out of combat")
		return
	end
	if entry.section and type(eui.NavigateToElementSettings) == "function" then
		-- as its own search jumps: the page, its selector put back, the row glowing
		local preSelect
		if type(entry.selectorSetter) == "function" and entry.selectorKey ~= nil then
			preSelect = function() entry.selectorSetter(entry.selectorKey) end
		end
		local glow = entry.label
		if entry.host or entry.cogTitle then glow = (entry.host ~= "" and entry.host) or nil end
		pcall(eui.NavigateToElementSettings, eui, entry.module, entry.page, entry.section, preSelect, glow)
	elseif type(eui.ShowModule) == "function" then
		pcall(eui.ShowModule, eui, entry.module)
		C_Timer.After(0.2, function()
			if type(eui.SelectPage) == "function" then pcall(eui.SelectPage, eui, entry.page) end
		end)
	end
end

-- hand the text to EllesmereUI's own search box: it builds its whole index for that
local function SearchInEllesmere(text)
	local eui = Ellesmere()
	if not eui or type(eui.Show) ~= "function" then return end
	if InCombatLockdown() then
		L.Print("EllesmereUI's settings open out of combat")
		return
	end
	pcall(eui.Show, eui)
	C_Timer.After(0.3, function()
		local box = eui._sidebarSearchBox
		if type(box) == "table" and type(box.SetText) == "function" then
			if type(box.SetFocus) == "function" then pcall(box.SetFocus, box) end
			pcall(box.SetText, box, text)
		end
	end)
end

-- ---------------------------------------------------------------------------
-- The search
-- ---------------------------------------------------------------------------
-- how well a label answers the text: 0 starts with it, 1 holds it, 2 holds every word, 3 found elsewhere
local function Score(label, hay, q, words)
	for _, w in ipairs(words) do
		if not hay:find(w, 1, true) then return nil end
	end
	if label:sub(1, #q) == q then return 0 end
	if label:find(q, 1, true) then return 1 end
	for _, w in ipairs(words) do
		if not label:find(w, 1, true) then return 3 end
	end
	return 2
end

local function GroupRank(group)
	if group == GAME then return "1" end
	if group == EUI then return "2" end
	if group == PAGES then return "9" end
	return "5" .. group:lower()
end

local function Search(query, more)
	ListenToEllesmere()
	if not index or stale then BuildIndex() end
	local q = Plain(query):lower()
	local words = {}
	for w in q:gmatch("%S+") do words[#words + 1] = w end
	if #words == 0 then return {} end

	local found = {}
	local function take(e, label, hay, group, note, tip, open, icon)
		local score = Score(label:lower(), hay, q, words)
		if score then
			found[#found + 1] = { label = label, note = note, tip = tip, group = group, open = open, icon = icon or GEAR,
				addon = e and e.app,
				-- by heading, then how well it matches, a whole page before the options on it, then A-Z
				key = GroupRank(group) .. "\1" .. score .. "\1" .. ((e and e.page) and "0" or "1") .. "\1" .. label:lower() }
		end
	end
	for _, e in ipairs(index) do take(e, e.label, e.hay, e.group, e.note, e.tip, e.open, e.icon) end
	local eui = Ellesmere()
	for _, e in ipairs(euiEntries) do
		local where = EllesmerePath(eui, e)
		take(nil, e.labelLoc or e.label, Lower(e.label, e.labelLoc, e.tooltip, e.ctx, where), EUI, where, e.tooltip,
			function() OpenEllesmere(e) end)
	end
	table.sort(found, function(a, b) return a.key < b.key end)

	-- a few under each heading, the rest behind its "+N more" row
	local out, shown, held, order = {}, {}, {}, {}
	for _, r in ipairs(found) do
		local limit = PER_GROUP + ((more and tonumber(more[r.group])) or 0)
		if not shown[r.group] then
			shown[r.group], held[r.group] = 0, 0
			order[#order + 1] = r.group
		end
		if shown[r.group] < limit then
			shown[r.group] = shown[r.group] + 1
			out[#out + 1] = r
		else
			held[r.group] = held[r.group] + 1
		end
	end
	for _, group in ipairs(order) do
		if held[group] > 0 then
			out[#out + 1] = { label = "+" .. held[group] .. " more", more = group, moreCount = held[group], moreStep = MORE_STEP,
				group = group, icon = GEAR, last = true }
		end
	end
	-- EllesmereUI's own search knows pages Launchpad hasn't seen built yet
	if eui and type(eui.Show) == "function" then
		if not shown[EUI] then order[#order + 1] = EUI end
		out[#out + 1] = { label = "Search EllesmereUI for \"" .. Plain(query) .. "\"", group = EUI,
			icon = GEAR, last = true, handOff = true, open = function() SearchInEllesmere(Plain(query)) end }
	end
	-- headings in their order (game, EllesmereUI, each addon, addon pages), each one's rows as
	-- sorted, its "more" and hand-off rows last
	table.sort(order, function(a, b) return GroupRank(a) < GroupRank(b) end)
	local rank = {}
	for i, group in ipairs(order) do rank[group] = i end
	for i, r in ipairs(out) do r.seq = rank[r.group] * 100000 + (r.last and 50000 or 0) + i end
	table.sort(out, function(a, b) return a.seq < b.seq end)
	return out
end

local function Icon(r, tex)
	local icon = r.icon or GEAR
	if r.addon and C_AddOns and C_AddOns.GetAddOnMetadata then
		local ok, own = pcall(C_AddOns.GetAddOnMetadata, r.addon, "IconTexture")
		if ok and own then icon = own end
	end
	tex:SetTexture(icon)
	if type(icon) == "string" and icon:lower():find("^interface[\\/]icons[\\/]") then tex:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
end

local function Tip(r, tt)
	tt:AddLine(r.label, 1, 1, 1)
	if r.more then
		tt:AddLine("|cffffd100Click|r to list more of them here", 0.8, 0.8, 0.8)
		return
	end
	if r.note and r.note ~= "" then tt:AddLine(r.note, 0.6, 0.6, 0.6) end
	if r.tip and r.tip ~= "" then tt:AddLine(r.tip, 0.8, 0.8, 0.8, true) end
	tt:AddLine(r.handOff and "|cffffd100Click|r to open EllesmereUI and search there"
		or "|cffffd100Click|r to open that page (out of combat)", 0.8, 0.8, 0.8)
end

L.AddSearchProvider({
	name = "Settings", label = "game and addon settings", order = 10,
	tip = "Options by name, from the game's Settings window, addons built on Ace3, and EllesmereUI. A result opens that page.",
	Search = Search,
	Open = function(r) if r.open then r.open() end end,
	Icon = Icon, Tip = Tip,
})

-- how much is known, for /launchpad debug
function L.SettingsCounts()
	ListenToEllesmere()
	if not index or stale then BuildIndex() end
	return counts.game, counts.pages, counts.ace, #euiEntries, euiWrapped
end

-- an addon that has just loaded may bring settings: read them again at the next search
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(_, event)
	stale = true
	if event == "PLAYER_LOGIN" then ListenToEllesmere() end
end)
