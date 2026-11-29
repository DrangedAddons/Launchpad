-- Settings in the menu's search: type "swing" and get the options that mention it, from
-- the game and from your addons, each under its own heading. A click opens that page.
--
-- Nothing here knows any one addon. Every addon is read the same way, from the places an
-- addon's options can be seen from outside it, as soon as the addon is there:
--   the game's Settings window   every category, and every setting on a page the game lays
--                                out itself (all of the game's own, and addons that use the
--                                game's layout). Opens scrolled to the setting.
--   an addon's own settings page a page under Options > AddOns that the addon draws itself:
--                                the game can't say what's on it, so Launchpad reads the text
--                                off the page (its labels, tick boxes, buttons). A page that
--                                only draws itself when first opened is read once it has
--                                been; what was read is kept (per addon version) so it's
--                                known from then on. Opens the page.
--   Ace3 (AceConfig)             every addon that registers an options table: its groups
--                                and options, by name. Opens the Ace window on that group.
--   an addon's own window        an addon that keeps its options in a window of its own shows
--                                nothing from outside. Launchpad can open that window, step
--                                through its pages and read them (Scan.lua); what it read is
--                                listed here. Opens the window on that option.
-- An addon can also add results itself with Launchpad.AddSearchProvider.
--
-- Everything is read, nothing is written and nothing of another addon's is replaced or
-- hooked. The game's Settings window doesn't open in combat.
local _, ns = ...
local L = ns.L
local Plain = L.Plain

local GEAR = "Interface\\Icons\\INV_Misc_Gear_01"
local PER_GROUP = 6      -- rows under a heading before its "+N more" row
local MORE_STEP = 20
local REREAD = 60        -- seconds before the pages are read again (one may have been drawn since)
local PAGE_TEXTS = 150   -- pieces of text kept from one page
local PAGE_OBJECTS = 4000 -- frames and regions looked at on one page
local GAME, PAGES = "Game settings", "Addon settings pages"
local UI_NAME = "Launchpad-1.0" -- the name Ace is asked under

-- entries: { label, hay (lower-case text to search), group, note, tip, icon, page, app, open }
local index
local stale, builtAt = true, 0
local counts = { game = 0, pages = 0, text = 0, ace = 0, scan = 0 }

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
-- Reading the text off a page an addon draws itself
-- ---------------------------------------------------------------------------
-- a label worth finding: a few words with a letter in them (not a number, a value or a paragraph)
local function Label(text)
	if type(text) ~= "string" then return nil end
	if issecretvalue and issecretvalue(text) then return nil end
	local ok, s = pcall(Plain, text)
	if not ok or type(s) ~= "string" then return nil end
	s = s:gsub("%s+", " ")
	if #s < 3 or #s > 60 or not s:find("%a%a") then return nil end
	return s
end

-- every piece of text on the frame and the frames inside it, in the order found
local function ReadFrame(frame, out, seen, state, depth)
	local most = state.max or PAGE_TEXTS
	if type(frame) ~= "table" or depth > 12 or state.objects > (state.maxObjects or PAGE_OBJECTS) or #out >= most then return end
	if frame.IsForbidden and frame:IsForbidden() then return end
	state.objects = state.objects + 1
	local function take(text)
		local s = Label(text)
		if s and not seen[s:lower()] and #out < most then
			seen[s:lower()] = true
			out[#out + 1] = s
		end
	end
	if type(frame.GetRegions) == "function" then
		local ok, regions = pcall(function() return { frame:GetRegions() } end)
		for _, r in ipairs(ok and regions or {}) do
			state.objects = state.objects + 1
			if type(r) == "table" and Call(r, "GetObjectType") == "FontString" then take(Call(r, "GetText")) end
		end
	end
	if type(frame.GetChildren) == "function" then
		local ok, children = pcall(function() return { frame:GetChildren() } end)
		for _, child in ipairs(ok and children or {}) do
			ReadFrame(child, out, seen, state, depth + 1)
		end
	end
end

-- the same reader for an addon's own window (Scan.lua): state = { objects = 0, max =, maxObjects = }
L.ReadFrameText = ReadFrame

-- The text of a page: what's on it now, then what was read before (this version of the addon)
-- and isn't drawn at the moment. Kept in LaunchpadDB.pageText.
local function PageText(frame, key, addon)
	local db = L.db
	local fresh, seen = {}, {}
	pcall(ReadFrame, frame, fresh, seen, { objects = 0 }, 1)
	if not db then return fresh end
	db.pageText = type(db.pageText) == "table" and db.pageText or {}
	local version = ""
	if C_AddOns and C_AddOns.GetAddOnMetadata then
		local ok, v = pcall(C_AddOns.GetAddOnMetadata, addon, "Version")
		if ok and type(v) == "string" then version = v end
	end
	local kept = db.pageText[key]
	if type(kept) ~= "table" or kept.v ~= version or type(kept.t) ~= "table" then kept = { v = version, t = {} } end
	for _, s in ipairs(kept.t) do
		if type(s) == "string" and not seen[s:lower()] and #fresh < PAGE_TEXTS then
			seen[s:lower()] = true
			fresh[#fresh + 1] = s
		end
	end
	if #fresh > 0 then db.pageText[key] = { v = version, t = fresh } else db.pageText[key] = nil end
	return fresh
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
	local layout = Call(panel, "GetLayout", cat)
	if type(layout) == "table" and Call(layout, "IsVerticalLayout") and type(layout.EnumerateInitializers) == "function" then
		-- its settings, where the game lays the page out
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
	elseif type(layout) == "table" then
		-- a page its addon draws itself: the text on it
		local frame = Call(layout, "GetFrame")
		if type(frame) == "table" then
			local lowerName = name:lower()
			for _, text in ipairs(PageText(frame, where, top)) do
				if text:lower() ~= lowerName then
					index[#index + 1] = {
						label = text, hay = Lower(text, where), icon = GEAR, app = top,
						group = (addon and top or "Game") .. " settings", note = where,
						open = function() OpenCategory(id) end,
					}
					counts.text = counts.text + 1
				end
			end
		end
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
							app = app, page = true, open = function() OpenAce(app, subPath) end }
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
	index, stale, builtAt = {}, false, GetTime()
	counts.game, counts.pages, counts.text, counts.ace, counts.scan = 0, 0, 0, 0, 0
	pcall(ReadGame)
	pcall(ReadAce)
	-- options read off addons' own windows (Scan.lua)
	if L.ScanIndex then
		local ok, n = pcall(L.ScanIndex, function(e)
			index[#index + 1] = { label = e.label, hay = Lower(e.label, e.tip, e.where), tip = e.tip, group = e.group,
				note = e.where, app = e.app, page = e.page, open = e.open }
		end)
		counts.scan = ok and tonumber(n) or 0
	end
end

function L.SettingsStale() stale = true end

-- read again after an addon has loaded, and every so often: a page may have been drawn since
local function Fresh()
	if not index or stale or GetTime() - builtAt > REREAD then BuildIndex() end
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
	if group == PAGES then return "9" end
	return "5" .. group:lower()
end

local function Search(query, more)
	Fresh()
	local q = Plain(query):lower()
	local words = {}
	for w in q:gmatch("%S+") do words[#words + 1] = w end
	if #words == 0 then return {} end

	local found = {}
	for _, e in ipairs(index) do
		local score = Score(e.label:lower(), e.hay, q, words)
		if score then
			found[#found + 1] = { label = e.label, note = e.note, tip = e.tip, group = e.group, open = e.open,
				icon = e.icon or GEAR, addon = e.app,
				-- by heading, then how well it matches, a whole page before the options on it, then A-Z
				key = GroupRank(e.group) .. "\1" .. score .. "\1" .. (e.page and "0" or "1") .. "\1" .. e.label:lower() }
		end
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
	-- headings in their order (the game, each addon, addon pages), each one's rows as sorted, its "more" row last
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
	tt:AddLine("|cffffd100Click|r to open that page (out of combat)", 0.8, 0.8, 0.8)
end

L.AddSearchProvider({
	name = "Settings", label = "game and addon settings", order = 10,
	tip = "Options by name: the game's Settings window, the text on each addon's own settings page, addons built on Ace3,"
		.. " and addons whose own window Launchpad has read. A result opens that page.",
	Search = Search,
	Open = function(r) if r.open then r.open() end end,
	Icon = Icon, Tip = Tip,
})

-- how much is known, for /launchpad debug: the game's settings, addon pages, text read off pages, Ace3 options
function L.SettingsCounts()
	Fresh()
	return counts.game, counts.pages, counts.text, counts.ace, counts.scan
end

-- an addon that has just loaded may bring settings: read them again at the next search
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function() stale = true end)
