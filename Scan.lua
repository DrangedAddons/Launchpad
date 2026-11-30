-- Reading an addon's options in game, for addons that keep them in a window of their own.
--
-- The settings search (SettingsSearch.lua) reads whatever an addon shows from outside: the
-- game's Settings window, its page under Options > AddOns, an Ace3 options table. An addon
-- with its own options window shows none of that, and its options only exist once it has
-- drawn them. So Launchpad does what you would: it opens the window, goes to each page in
-- turn, and reads the option names off the page. What it read is kept in LaunchpadDB.scans
-- with the addon's version, and the search lists it from then on. When the addon updates,
-- the listing is out of date and one more scan brings it up to date: nobody has to ship a
-- new Launchpad for it.
--
-- A scan opens that addon's window and flips through it for some seconds, so it only runs
-- when you ask (/launchpad scan, or the row in Launchpad's settings), unless you turn on
-- "read again by itself after an update". It never runs in combat and stops if a fight
-- starts or you close the window.
--
-- The scanner is the same for every addon. What differs is how to work that addon's window,
-- and that's a recipe: a table of small functions.
--   Launchpad.AddScanner({
--     addon = "MyAddon", label = "My Addon",   -- its folder (the version comes from there) and its name
--     Available = function() end,              -- it's loaded and its window can be worked
--     Begin = function() end,                  -- optional: note what to put back afterwards
--     Open = function() end,                   -- open the window (called until Ready says so)
--     Ready = function() end,                  -- the window is up
--     Sections = function() end,               -- its modules or tabs: { { key =, title = }, ... }
--     Enter = function(section) end,           -- go to one; false if that didn't work
--     Pages = function(section) end,           -- that section's pages: { { name =, title = }, ... }
--     Select = function(section, page) end,    -- go to one; false to leave it out
--     Read = function(section, page) end,      -- the options drawn now: { { label, section, tooltip }, ... }
--     End = function() end,                    -- put things back and close the window
--     OpenAt = function(section, page, row) end, -- open the window on one option (a search result's click)
--   })
-- Nothing of the addon's is replaced or hooked: a recipe only calls what the addon offers
-- and reads what it has drawn. EllesmereUI's recipe is at the bottom of this file.
local _, ns = ...
local L = ns.L
local Print, Plain = L.Print, L.Plain

local ENTER_WAIT, PAGE_WAIT, OPEN_WAIT, OPEN_TRIES = 0.05, 0.12, 0.1, 50
local TIP_LENGTH = 140 -- of a tooltip, kept for the search

local scanners, order = {}, {}
local running   -- a recipe's scan in progress
local watching  -- an addon's window being read: { e = entry, frames =, out =, seen =, started =, auto = { done = fn } }
local all       -- Read all in progress: { list = entries, i = n, read = n, labels = n, none = { names } }
local queue = {} -- addons waiting their turn

-- ---------------------------------------------------------------------------
-- The progress bar: a small strip near the top of the screen while a scan or
-- Read all runs, above the windows being opened. It says which addon (and for
-- a recipe's scan, which page) is being read, how far along it is and how many
-- options have been found, with a Stop button.
-- ---------------------------------------------------------------------------
local PROGRESS_W, PROGRESS_BAR = 400, 400 - 24 - 62
local progress = { on = false, title = "", detail = "", note = "", fraction = 0, token = 0 }

local function ProgressFrame()
	if progress.frame then return progress.frame end
	local UI = L.UI
	local Fill, Border, Text, C = UI.Fill, UI.Border, UI.Text, UI.C
	local AR, AG, AB = UI.accent[1], UI.accent[2], UI.accent[3]
	local f = CreateFrame("Frame", "LaunchpadProgress", UIParent)
	f:SetFrameStrata("FULLSCREEN_DIALOG")
	f:SetSize(PROGRESS_W, 68)
	f:SetPoint("TOP", UIParent, "TOP", 0, -140)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	Fill(f, "BACKGROUND", C.bg):SetAllPoints()
	Border(f, C.edge)
	f.title = Text(f, 13, C.text)
	f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -10)
	f.title:SetWidth(PROGRESS_W - 24 - 130)
	f.note = Text(f, 11, C.text2)
	f.note:SetJustifyH("RIGHT")
	f.note:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -11)
	f.note:SetWidth(126)
	f.detail = Text(f, 11, C.text2)
	f.detail:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -29)
	f.detail:SetWidth(PROGRESS_BAR)
	f.track = Fill(f, "ARTWORK", C.line)
	f.track:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 12)
	f.track:SetSize(PROGRESS_BAR, 6)
	f.fill = f:CreateTexture(nil, "OVERLAY")
	f.fill:SetColorTexture(AR, AG, AB, 1)
	f.fill:SetPoint("LEFT", f.track, "LEFT", 0, 0)
	f.fill:SetHeight(6)
	local stop = CreateFrame("Button", nil, f)
	stop:SetSize(50, 22)
	stop:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 8)
	Fill(stop, "BACKGROUND", C.hover):SetAllPoints()
	Border(stop, C.line)
	stop.text = Text(stop, 12, C.text)
	stop.text:SetPoint("CENTER")
	stop.text:SetText("Stop")
	stop:SetScript("OnEnter", function(self) self.text:SetTextColor(AR, AG, AB) end)
	stop:SetScript("OnLeave", function(self) self.text:SetTextColor(C.text[1], C.text[2], C.text[3]) end)
	stop:SetScript("OnClick", function() L.StopReading() end)
	f.stop = stop
	f:Hide()
	progress.frame = f
	return f
end

local function ShowProgress(title, detail, note, fraction)
	local f = ProgressFrame()
	progress.on, progress.title, progress.detail, progress.note = true, title, detail or "", note or ""
	progress.fraction = math.max(0, math.min(1, tonumber(fraction) or 0))
	progress.token = progress.token + 1
	f.title:SetText(progress.title)
	f.detail:SetText(progress.detail)
	f.note:SetText(progress.note)
	f.fill:SetWidth(math.max(1, PROGRESS_BAR * progress.fraction))
	f.stop:Show()
	f:Show()
end

-- the last word, left up for a few seconds
local function EndProgress(text)
	local f = ProgressFrame()
	progress.on, progress.title, progress.detail, progress.note, progress.fraction = false, text, "", "", 1
	progress.token = progress.token + 1
	local token = progress.token
	f.title:SetText(text)
	f.detail:SetText("")
	f.note:SetText("")
	f.fill:SetWidth(PROGRESS_BAR)
	f.stop:Hide()
	f:Show()
	C_Timer.After(5, function()
		if progress.token == token then f:Hide() end
	end)
end

-- where a recipe's scan has got to: 0 to 1, and the page it's on
local function ScanPart(run)
	local sections = run.sections and #run.sections or 0
	if sections == 0 or not run.si or run.si < 1 then return 0, "opening its window" end
	local pages = run.list and #run.list or 0
	local sec, page = run.sections[run.si], run.list and run.list[run.pi]
	local part = ((run.si - 1) + (pages > 0 and math.min(run.pi or 0, pages) / pages or 0)) / sections
	return math.min(1, part), tostring(sec and sec.title or "") .. (page and (" > " .. tostring(page.title or page.name)) or "")
end

local function UpdateProgress()
	if all then
		local e = all.list[all.i]
		local part, where = 0, nil
		if running then part, where = ScanPart(running) elseif watching then part = 0.5 end
		local found = all.labels + (running and running.count or 0) + (watching and #watching.out or 0)
		ShowProgress("Reading every addon's options", (e and e.label or "") .. (where and (": " .. where) or ""),
			all.i .. " of " .. #all.list .. ", " .. found .. " options", ((all.i - 1) + part) / math.max(1, #all.list))
	elseif running then
		local part, where = ScanPart(running)
		ShowProgress("Reading " .. (running.r.label or running.r.addon) .. "'s options", where, running.count .. " options", part)
	end
end

-- whether the bar is up, and what it says (for tests and /launchpad debug)
function L.ScanProgress()
	return progress.on, progress.title, progress.detail, progress.note, progress.fraction
end

function L.AddScanner(r)
	if type(r) ~= "table" or type(r.addon) ~= "string" then return end
	for _, fn in ipairs({ "Available", "Open", "Ready", "Sections", "Enter", "Pages", "Select", "Read", "End", "OpenAt" }) do
		if type(r[fn]) ~= "function" then return end
	end
	if not scanners[r.addon] then order[#order + 1] = r.addon end
	scanners[r.addon] = r
end

function L.Scanners()
	local list = {}
	for _, addon in ipairs(order) do list[#list + 1] = scanners[addon] end
	return list
end

local function Version(addon)
	if C_AddOns and C_AddOns.GetAddOnMetadata then
		local ok, v = pcall(C_AddOns.GetAddOnMetadata, addon, "Version")
		if ok and type(v) == "string" then return v end
	end
	return ""
end

local function Can(r)
	local ok, yes = pcall(r.Available)
	return ok and yes and true or false
end

-- "none" (never read), "old" (read from another version of the addon) or "current";
-- then how many options are listed and the version they were read from
function L.ScanState(addon)
	local kept = L.db and type(L.db.scans) == "table" and L.db.scans[addon]
	if type(kept) ~= "table" or type(kept.pages) ~= "table" then return "none", 0, nil end
	return kept.v == Version(addon) and "current" or "old", tonumber(kept.n) or 0, kept.v
end

function L.ScanRunning()
	return running and running.r.addon or nil
end

-- ---------------------------------------------------------------------------
-- The scan: a walk through the window, a step at a time with a pause for the
-- addon to draw each page
-- ---------------------------------------------------------------------------
local Finish, NextSection, NextPage

local function Later(run, delay, fn)
	C_Timer.After(delay, function()
		if running == run then fn() end
	end)
end

-- a fight started, or the window was closed under the scan
local function Stopped(run)
	if InCombatLockdown() then
		Finish(run, false, "a fight started")
		return true
	end
	if run.opened then
		local ok, ready = pcall(run.r.Ready)
		if not (ok and ready) then
			Finish(run, false, "its window was closed")
			return true
		end
	end
	return false
end

Finish = function(run, done, why)
	if running ~= run then return end
	running = nil
	pcall(run.r.End)
	local name = run.r.label or run.r.addon
	if done then
		L.db.scans = type(L.db.scans) == "table" and L.db.scans or {}
		L.db.scans[run.r.addon] = { v = Version(run.r.addon), at = time and time() or 0, n = run.count, pages = run.pages }
		if L.SettingsStale then L.SettingsStale() end
		Print(run.count .. " of " .. name .. "'s options read from " .. #run.pages .. " pages. They're in the search now.")
	else
		Print("stopped reading " .. name .. "'s options: " .. tostring(why) .. ". What was listed before is kept; /launchpad scan tries again.")
	end
	L.Changed()
	if all then
		UpdateProgress()
	else
		EndProgress(done and (run.count .. " of " .. name .. "'s options read") or ("Stopped reading " .. name .. "'s options"))
	end
	-- the next addon waiting, if any
	local nextAddon = table.remove(queue, 1)
	if nextAddon then C_Timer.After(0.5, function() L.RunScan(nextAddon) end) end
end

NextPage = function(run)
	if Stopped(run) then return end
	run.pi = run.pi + 1
	UpdateProgress()
	local sec, page = run.sections[run.si], run.list[run.pi]
	if not page then return NextSection(run) end
	local ok, went = pcall(run.r.Select, sec, page)
	Later(run, PAGE_WAIT, function()
		if Stopped(run) then return end
		if ok and went ~= false then
			local okRead, rows = pcall(run.r.Read, sec, page)
			local kept, seen = {}, {}
			for _, row in ipairs(okRead and type(rows) == "table" and rows or {}) do
				local label = type(row[1]) == "string" and Plain(row[1]) or ""
				local section = type(row[2]) == "string" and Plain(row[2]) or nil
				local key = label:lower() .. "\1" .. (section or "")
				if label ~= "" and #label <= 80 and not seen[key] then
					seen[key] = true
					local tip = type(row[3]) == "string" and Plain(row[3]) or nil
					if tip and #tip > TIP_LENGTH then tip = tip:sub(1, TIP_LENGTH) end
					kept[#kept + 1] = { label, section or false, tip ~= "" and tip or nil }
				end
			end
			if #kept > 0 then
				run.pages[#run.pages + 1] = { m = sec.key, mt = sec.title, p = page.name, pt = page.title, rows = kept }
				run.count = run.count + #kept
			end
		end
		NextPage(run)
	end)
end

NextSection = function(run)
	if Stopped(run) then return end
	run.si = run.si + 1
	local sec = run.sections[run.si]
	if not sec then return Finish(run, true) end
	run.list, run.pi = nil, 0
	UpdateProgress()
	local ok, went = pcall(run.r.Enter, sec)
	Later(run, ENTER_WAIT, function()
		if Stopped(run) then return end
		local list
		if ok and went ~= false then
			local okPages, pages = pcall(run.r.Pages, sec)
			list = okPages and type(pages) == "table" and pages or nil
		end
		run.list, run.pi = list or {}, 0
		NextPage(run)
	end)
end

local function TryOpen(run, tries)
	if Stopped(run) then return end
	pcall(run.r.Open)
	Later(run, OPEN_WAIT, function()
		if InCombatLockdown() then return Finish(run, false, "a fight started") end
		local ok, ready = pcall(run.r.Ready)
		if ok and ready then
			run.opened = true
			local okSections, sections = pcall(run.r.Sections)
			run.sections, run.si = okSections and type(sections) == "table" and sections or {}, 0
			NextSection(run)
		elseif tries < OPEN_TRIES then
			TryOpen(run, tries + 1)
		else
			Finish(run, false, "its window didn't open")
		end
	end)
end

-- read one addon's options now; false and why when it can't start
function L.RunScan(addon)
	local r = scanners[addon]
	if not r or not L.db then return false, "unknown" end
	local name = r.label or r.addon
	if running then
		if running.r.addon ~= addon then queue[#queue + 1] = addon end
		return false, "busy"
	end
	if not Can(r) then
		Print(name .. " isn't loaded, so its options can't be read")
		return false, "missing"
	end
	if InCombatLockdown() then
		Print("reading " .. name .. "'s options has to wait until you're out of combat: /launchpad scan")
		return false, "combat"
	end
	L.HideMenu()
	local run = { r = r, pages = {}, count = 0 }
	running = run
	UpdateProgress()
	Print("reading " .. name .. "'s options. Its window opens and steps through its pages for a few seconds: leave it until it closes.")
	if r.Begin then pcall(r.Begin) end
	TryOpen(run, 1)
	L.Changed()
	return true
end

-- every addon that can be read and isn't up to date (all: every one that can be read)
function L.ScansDue(all)
	local list = {}
	for _, r in ipairs(L.Scanners()) do
		if Can(r) and (all or L.ScanState(r.addon) ~= "current") then list[#list + 1] = r end
	end
	return list
end

-- /launchpad scan [name]: the named addon, or every one that can be read
function L.ScanCommand(rest)
	local want = Plain(rest):lower()
	local picked = {}
	for _, r in ipairs(L.Scanners()) do
		if want == "" or r.addon:lower():find(want, 1, true) or (r.label or ""):lower():find(want, 1, true) then
			picked[#picked + 1] = r
		end
	end
	if #picked == 0 then
		local names = {}
		for _, r in ipairs(L.Scanners()) do names[#names + 1] = r.label or r.addon end
		Print("/launchpad scan [addon]: reads an addon's options for the search. It can read: "
			.. (#names > 0 and table.concat(names, ", ") or "none yet"))
		return
	end
	for i, r in ipairs(picked) do
		if i == 1 then L.RunScan(r.addon) else queue[#queue + 1] = r.addon end
	end
end

-- ---------------------------------------------------------------------------
-- What was read, for the settings search: one entry per option
-- ---------------------------------------------------------------------------
local function TitleCase(s)
	return (tostring(s):lower():gsub("(%a)([%w']*)", function(a, rest) return a:upper() .. rest end))
end

function L.ScanIndex(add)
	local scans = L.db and L.db.scans
	if type(scans) ~= "table" then return 0 end
	local n = 0
	for _, r in ipairs(L.Scanners()) do
		local kept = scans[r.addon]
		if type(kept) == "table" and type(kept.pages) == "table" and Can(r) then
			local group = (r.label or r.addon) .. " settings"
			for _, page in ipairs(kept.pages) do
				local base = tostring(page.mt or page.m or "") .. " > " .. tostring(page.pt or page.p or "")
				-- the page itself
				add({ label = tostring(page.pt or page.p), where = tostring(page.mt or page.m or ""), group = group, page = true,
					app = r.addon, open = function() r.OpenAt(page, page, nil) end })
				n = n + 1
				for _, row in ipairs(type(page.rows) == "table" and page.rows or {}) do
					if type(row) == "table" and type(row[1]) == "string" then
						local section = type(row[2]) == "string" and row[2] or nil
						add({ label = row[1], tip = type(row[3]) == "string" and row[3] or nil, group = group, app = r.addon,
							where = base .. (section and (" > " .. TitleCase(section)) or ""),
							open = function() r.OpenAt(page, page, row) end })
						n = n + 1
					end
				end
			end
		end
	end
	-- what was read off other addons' windows: a result opens the addon
	local windows = L.db.windows
	if type(windows) == "table" then
		local byKey = {}
		for _, e in ipairs(L.Entries()) do byKey[e.key] = e end
		for key, kept in pairs(windows) do
			local e = byKey[key]
			if e and type(kept) == "table" and type(kept.t) == "table" then
				for _, text in ipairs(kept.t) do
					if type(text) == "string" then
						add({ label = text, where = "in " .. e.label .. "'s window", group = e.label .. " settings", app = e.name,
							open = function()
								local now = L.Find(key)
								if now then L.Launch(now, "LeftButton") end
							end })
						n = n + 1
					end
				end
			end
		end
	end
	return n
end

-- ---------------------------------------------------------------------------
-- Any other addon: open it and read what's on its window.
-- An addon with no recipe can't be stepped through by itself, but Launchpad knows
-- how to open it (it does what the addon's minimap button does), can see which
-- window appeared, and can read the text on it. Two ways:
--   by hand (an addon's Options cell): it opens the addon and keeps reading while
--     the window stays open, as you click through its tabs and pages. Close the
--     window, or click the cell again, to finish.
--   by itself (Read all): it opens the addon, reads what the window shows for a
--     moment, closes it and goes on to the next. Only what the window opens on
--     is read; a by-hand read of the same addon adds its other tabs.
-- What was read is kept in LaunchpadDB.windows with the addon's version (a later
-- read of the same version adds to it) and listed in the search under
-- "<Addon> settings". A result opens the addon; it can't jump to the page,
-- because Launchpad doesn't know how that addon's window is worked.
-- A button that opens no window is clicked a second time: one that had closed
-- an open window opens it again, and one that switched something switches it
-- back.
-- ---------------------------------------------------------------------------
local WATCH_TICK, WATCH_LIMIT = 0.5, 180 -- seconds between reads, and the longest a window is watched
local AUTO_TICKS = 2                     -- reads of a window before Read all closes it
local STUCK_AFTER = 10                   -- seconds before Read all gives up on one addon
local WINDOW_TEXTS, WINDOW_OBJECTS = 600, 12000
local MIN_W, MIN_H = 200, 120            -- smaller than this is a menu or a tooltip, not a window
-- frames that appear for other reasons, by the start of their name
local NOT_WINDOWS = { "Launchpad", "LibDBIcon10_", "GameTooltip", "DropDownList", "StaticPopup", "LibSummaryPanel" }

-- A frame the game forbids addons to touch throws on any call, and so can a broken one:
-- every look at a frame Launchpad didn't make is guarded, one frame at a time.
local function IsUp(f)
	local ok, shown = pcall(function()
		if type(f) ~= "table" or (f.IsForbidden and f:IsForbidden()) then return false end
		return f.IsShown and f:IsShown()
	end)
	return ok and shown and true or false
end

local function ShownFrames()
	local set = {}
	local ok, children = pcall(function() return { UIParent:GetChildren() } end)
	for _, f in ipairs(ok and children or {}) do
		if IsUp(f) then set[f] = true end
	end
	return set
end

-- the windows that appeared since `before`: shown now, not then, big enough, and not Launchpad's own
local function NewWindows(before)
	local list, settings = {}, false
	for f in pairs(ShownFrames()) do
		if not before[f] then
			pcall(function()
				local name = f.GetName and f:GetName()
				local skip = false
				if type(name) == "string" then
					if name == "SettingsPanel" then settings, skip = true, true end
					for _, prefix in ipairs(NOT_WINDOWS) do
						if name:sub(1, #prefix) == prefix then skip = true end
					end
				end
				local w, h = tonumber(f.GetWidth and f:GetWidth()) or 0, tonumber(f.GetHeight and f:GetHeight()) or 0
				if not skip and w >= MIN_W and h >= MIN_H then list[#list + 1] = f end
			end)
		end
	end
	return list, settings
end

local function ReadWindows()
	local w = watching
	local state = { objects = 0, max = WINDOW_TEXTS, maxObjects = WINDOW_OBJECTS }
	for _, f in ipairs(w.frames) do
		pcall(L.ReadFrameText, f, w.out, w.seen, state, 1)
	end
end

local function AnyShown(frames)
	for _, f in ipairs(frames) do
		if IsUp(f) then return true end
	end
	return false
end

-- something went wrong reading an addon: remembered for /launchpad debug, never fatal
local function Trouble(what, err)
	L.scanError = tostring(what) .. ": " .. tostring(err)
end

-- what was read from an addon's window: "none", "old" or "current", and how many labels
function L.WatchState(e)
	local kept = L.db and type(L.db.windows) == "table" and L.db.windows[e.key]
	if type(kept) ~= "table" or type(kept.t) ~= "table" then return "none", 0 end
	return kept.v == Version(e.name) and "current" or "old", #kept.t
end

-- the addon whose window is being read now (its entry's key), and how many labels so far
function L.Watching()
	if watching then return watching.e.key, #watching.out end
end

-- finish reading: keep what was read (added to what this version's earlier reads found)
function L.StopWatch(why)
	local w = watching
	if not w then return end
	watching = nil
	local name, version = w.e.label, Version(w.e.name)
	local list, seen = {}, {}
	local function take(s)
		-- its own name isn't one of its options
		if type(s) == "string" and s:lower() ~= name:lower() and not seen[s:lower()] and #list < WINDOW_TEXTS then
			seen[s:lower()] = true
			list[#list + 1] = s
		end
	end
	for _, s in ipairs(w.out) do take(s) end
	L.db.windows = type(L.db.windows) == "table" and L.db.windows or {}
	local kept = L.db.windows[w.e.key]
	if type(kept) == "table" and kept.v == version and type(kept.t) == "table" then
		for _, s in ipairs(kept.t) do take(s) end
	end
	if #list > 0 then
		L.db.windows[w.e.key] = { v = version, name = w.e.name, label = name, t = list }
		if L.SettingsStale then L.SettingsStale() end
	end
	if not w.auto then
		if #list > 0 then
			Print(#list .. " labels read from " .. name .. "'s window" .. (why and (" (" .. why .. ")") or "")
				.. ". They're in the search under " .. name .. " settings.")
		else
			Print("nothing to read on " .. name .. "'s window.")
		end
	end
	L.Changed()
	if w.auto and w.auto.done then w.auto.done(#list, why) end
end

local function WatchTick(w)
	if watching ~= w then return end
	ReadWindows()
	w.ticks = (w.ticks or 0) + 1
	if not AnyShown(w.frames) then return L.StopWatch() end
	if InCombatLockdown() then return L.StopWatch("a fight started") end
	if w.auto and w.ticks >= AUTO_TICKS then
		-- read: close what was opened and move on
		for _, f in ipairs(w.frames) do
			if IsUp(f) then pcall(f.Hide, f) end
		end
		return L.StopWatch()
	end
	if GetTime() - w.started > WATCH_LIMIT then return L.StopWatch("time's up") end
	-- the settings window and the bar show the count: redraw only when it has moved
	if w.drawn ~= #w.out then
		w.drawn = #w.out
		UpdateProgress()
		L.Changed()
	end
	C_Timer.After(WATCH_TICK, function() L.WatchStep(w) end)
end

-- one read of the window being watched; an error ends that addon's read, not everything
function L.WatchStep(w)
	local ok, err = pcall(WatchTick, w)
	if not ok and watching == w then
		Trouble(w.e.label, err)
		pcall(L.StopWatch, "something went wrong")
		if watching == w then
			watching = nil
			if w.auto and w.auto.done then w.auto.done(nil, "error") end
		end
	end
end

-- open the addon (as its minimap button would) and read the window that appears.
-- auto: { done = function(labels, why) } for Read all: read for a moment, close it, say nothing.
function L.RunWatch(e, auto)
	if not (e and L.db) then return false end
	if running then
		Print("still reading " .. (running.r.label or running.r.addon) .. "'s options: try again when its window has closed")
		return false
	end
	if watching then L.StopWatch() end
	if InCombatLockdown() then
		Print("reading " .. e.label .. "'s window has to wait until you're out of combat")
		return false
	end
	L.HideMenu()
	local function Attempt(n)
		local before = ShownFrames()
		local settingsWasUp = before[rawget(_G, "SettingsPanel") or false] == true
		-- the addon's own click: if it throws, that's the addon's, and there's no window to read
		local okLaunch, errLaunch = pcall(L.Launch, e, "LeftButton")
		if not okLaunch then Trouble(e.label .. "'s button", errLaunch) end
		C_Timer.After(0.4, function()
			if watching or running then return end
			local okLook, frames, settings = pcall(NewWindows, before)
			if not okLook then
				Trouble(e.label, frames)
				frames, settings = {}, false
			end
			if #frames > 0 then
				watching = { e = e, frames = frames, out = {}, seen = {}, started = GetTime(), auto = auto }
				if not auto then
					Print("reading " .. e.label .. "'s window. Click through its tabs and pages, then close it:"
						.. " Launchpad notes what's on each.")
				end
				L.WatchStep(watching)
			elseif settings then
				-- its page in the game's Settings window is read by itself
				if auto then
					if not settingsWasUp and HideUIPanel then pcall(HideUIPanel, rawget(_G, "SettingsPanel")) end
					auto.done(nil, "settings")
				else
					Print(e.label .. " opened the game's Settings window: its page there is read already, by itself.")
				end
			elseif n < 2 then
				Attempt(n + 1)
			elseif auto then
				auto.done(nil, "none")
			else
				Print(e.label .. "'s button didn't open a window Launchpad can read. Its options may be under Options > AddOns,"
					.. " which is read by itself.")
			end
		end)
	end
	Attempt(1)
	return true
end

-- the Options cell of an addon's row: a recipe's full scan where there is one, else open-and-read
local function RecipeFor(e)
	return scanners[e.name] or scanners[e.label]
end

function L.ReadOptions(e)
	if not e then return end
	if all then
		Print("Read all is running: click Read all again to stop it first")
		return
	end
	local r = RecipeFor(e)
	if r then return L.RunScan(r.addon) end
	if watching and watching.e.key == e.key then return L.StopWatch() end
	return L.RunWatch(e)
end

function L.ForgetOptions(e)
	if not (e and L.db) then return end
	local r = RecipeFor(e)
	if r and type(L.db.scans) == "table" then L.db.scans[r.addon] = nil end
	if type(L.db.windows) == "table" then L.db.windows[e.key] = nil end
	if L.SettingsStale then L.SettingsStale() end
	L.Changed()
end

-- what an addon's Options cell says, and whether there's anything read to forget
function L.OptionsState(e)
	local r = RecipeFor(e)
	if r then
		if L.ScanRunning() == r.addon then return "reading", 0 end
		local state, n = L.ScanState(r.addon)
		return state, n
	end
	local key, n = L.Watching()
	if key == e.key then return "reading", n end
	return L.WatchState(e)
end

-- ---------------------------------------------------------------------------
-- Read all: every addon in the menu, one after another. An addon with a recipe
-- gets its full scan (unless that's up to date already); the rest are opened,
-- read for a moment and closed again.
-- ---------------------------------------------------------------------------
local NextOfAll

function L.ReadingAll()
	return all ~= nil
end

local function FinishAll(why)
	local a = all
	if not a then return end
	all = nil
	local msg = (why and ("Read all stopped (" .. why .. "): ") or "Read all done: ")
		.. a.read .. " addon" .. (a.read == 1 and "" or "s") .. " read, " .. a.labels .. " options listed."
	if #a.none > 0 then
		local names = {}
		for i = 1, math.min(#a.none, 10) do names[i] = a.none[i] end
		msg = msg .. " No window to read for " .. table.concat(names, ", ") .. (#a.none > 10 and (" and " .. (#a.none - 10) .. " more") or "")
			.. ": options under Options > AddOns are read by themselves."
	end
	Print(msg)
	EndProgress((why and "Read all stopped: " or "Read all done: ") .. a.read .. " addon" .. (a.read == 1 and "" or "s")
		.. ", " .. a.labels .. " options")
	L.Changed()
end

-- one addon of Read all. A step that throws, or an addon that hasn't finished in ten seconds,
-- is passed over: the pass always reaches the end.
local OneOfAll
NextOfAll = function()
	local a = all
	if not a then return end
	local ok, err = pcall(OneOfAll, a)
	if not ok and all == a then
		local e = a.list[a.i]
		Trouble(e and e.label or "Read all", err)
		if e then a.none[#a.none + 1] = e.label end
		if watching then watching = nil end
		C_Timer.After(0.3, NextOfAll)
	end
end

OneOfAll = function(a)
	if InCombatLockdown() then return FinishAll("a fight started") end
	a.i = a.i + 1
	local e = a.list[a.i]
	if not e then return FinishAll() end
	UpdateProgress()
	local at, began = a.i, GetTime()
	C_Timer.After(STUCK_AFTER, function()
		if all == a and a.i == at and not running and GetTime() - began >= STUCK_AFTER then
			Trouble(e.label, "took too long")
			if watching then
				watching.auto = nil
				for _, f in ipairs(watching.frames) do
					if IsUp(f) then pcall(f.Hide, f) end
				end
				pcall(L.StopWatch)
				watching = nil
			end
			a.none[#a.none + 1] = e.label
			NextOfAll()
		end
	end)
	local function count(n)
		if n and n > 0 then
			a.read, a.labels = a.read + 1, a.labels + n
		else
			a.none[#a.none + 1] = e.label
		end
		UpdateProgress()
	end
	-- an addon listed by its page under Options > AddOns: the search reads that page by itself
	if e.page then return C_Timer.After(0, NextOfAll) end
	local r = RecipeFor(e)
	if r then
		local state, n = L.ScanState(r.addon)
		if state == "current" or not Can(r) or not L.RunScan(r.addon) then
			if state == "current" then count(n) end
			return C_Timer.After(0, NextOfAll)
		end
		-- its scan runs by itself: go on when it has finished
		local function wait()
			if all ~= a then return end
			if L.ScanRunning() then return C_Timer.After(0.5, wait) end
			count(select(2, L.ScanState(r.addon)))
			NextOfAll()
		end
		return C_Timer.After(0.5, wait)
	end
	local started = L.RunWatch(e, { done = function(n, why)
		if all ~= a then return end
		if why == "a fight started" then return FinishAll(why) end
		-- one that opened the game's Settings has its page read there: not a miss
		if why ~= "settings" then count(n) end
		C_Timer.After(0.3, NextOfAll)
	end })
	if not started then FinishAll("couldn't open " .. e.label) end
end

-- the progress bar's Stop button: whatever is being read
function L.StopReading()
	if all then return L.ReadAll() end
	if running then return Finish(running, false, "you stopped it") end
	if watching then return L.StopWatch() end
end

-- the Read all button: start, or stop when it's running
function L.ReadAll()
	if all then
		if watching then
			watching.auto = { done = function() end }
			L.StopWatch()
		end
		return FinishAll("you stopped it")
	end
	if not L.db then return end
	if running or watching then
		Print("a read is under way already: try again when it has finished")
		return
	end
	if InCombatLockdown() then
		Print("Read all has to wait until you're out of combat")
		return
	end
	all = { list = L.Entries(), i = 0, read = 0, labels = 0, none = {} }
	Print("reading every addon's options: each one opens for a moment and closes again. It takes about "
		.. math.max(5, math.floor(#all.list * 1.6 / 5 + 0.5) * 5) .. " seconds. Click Read all again to stop.")
	NextOfAll()
end

-- ---------------------------------------------------------------------------
-- At login: say once per version that an addon's options aren't read yet, or
-- read them straight away if you asked for that
-- ---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function()
	ev:UnregisterEvent("PLAYER_ENTERING_WORLD")
	C_Timer.After(8, function()
		local db = L.db
		if not db then return end
		db.scanAsked = type(db.scanAsked) == "table" and db.scanAsked or {}
		for _, r in ipairs(L.ScansDue()) do
			local name, version = r.label or r.addon, Version(r.addon)
			if db.autoScan and not InCombatLockdown() then
				L.RunScan(r.addon)
			elseif db.scanAsked[r.addon] ~= version then
				db.scanAsked[r.addon] = version
				local state = L.ScanState(r.addon)
				Print(name .. (state == "old" and " has updated, so its options in the search may be out of date."
					or "'s options aren't in the search yet.")
					.. " |cffffd100/launchpad scan|r reads them: its window opens and steps through its pages for a few seconds.")
			end
		end
	end)
end)

-- ---------------------------------------------------------------------------
-- EllesmereUI. Its options window is worked through what it offers: Show and
-- Hide, SelectModule and SelectPage, its list of modules (ADDON_ROSTER), the
-- page tabs it draws for the module in view, and the marks it leaves on every
-- option row it draws (the row's label, its section, each slot of a two- or
-- three-option row with its tooltip). Rows it has parked for reuse still carry
-- old labels, and it says which those are (its frame pool's IsIdle).
-- Not read: the Profiles and Presets pages (building them can switch profile or
-- open a web link), patch notes, options folded away under "show less common",
-- and on pages with a selector (which bar, which unit) only the one in view.
-- Visiting a page shows its preview, as it does for you; going back to where
-- you were puts that away again.
-- ---------------------------------------------------------------------------
-- Profiles & Presets is left out whole: going to a module draws the page it was last on, and
-- that module's first page is the one that can switch profile.
local SKIP_MODULES = { _EUIProfiles = true, _EUIPatchNotes = true, _EUILegends = true }
local SKIP_PAGES = { Profiles = true, Presets = true, ["Unlock Mode"] = true, ["Disable Addons"] = true }
local eWas -- where its window was before the scan, and which sidebar groups were folded

local function EUI()
	local e = rawget(_G, "EllesmereUI")
	return type(e) == "table" and e or nil
end

local function Method(e, name, ...)
	if type(e[name]) ~= "function" then return nil end
	local ok, a = pcall(e[name], e, ...)
	if ok then return a end
	return nil
end

local function Idle(e, frame)
	local pool = e._Pool
	if type(pool) ~= "table" or type(pool.IsIdle) ~= "function" then return false end
	local ok, idle = pcall(pool.IsIdle, frame)
	return ok and idle and true or false
end

-- the option rows under a frame, in the order found: { label, section, tooltip }
local function ReadRows(e, frame, out, depth)
	if type(frame) ~= "table" or depth > 6 or type(frame.GetChildren) ~= "function" then return end
	local ok, children = pcall(function() return { frame:GetChildren() } end)
	for _, c in ipairs(ok and children or {}) do
		if type(c) == "table" and not Idle(e, c) and not c._searchIgnore and (depth > 1 or not c.IsShown or c:IsShown()) then
			if c._isOptionRow then
				local header = c._sectionHeader
				local section = type(header) == "table" and type(header._sectionName) == "string" and header._sectionName or nil
				local slots = 0
				for _, key in ipairs({ "_leftRegion", "_midRegion", "_rightRegion" }) do
					local region = c[key]
					local cfg = type(region) == "table" and not Idle(e, region) and region._cfg
					if type(cfg) == "table" and type(cfg.text) == "string" and cfg.text ~= "" then
						slots = slots + 1
						out[#out + 1] = { cfg.text, section, type(cfg.tooltip) == "string" and cfg.tooltip or nil }
					end
				end
				if slots == 0 and type(c._labelText) == "string" and c._labelText ~= "" then
					out[#out + 1] = { c._labelText, section, nil }
				end
			elseif not c._isSectionHeader then
				-- a wrapper or a column of a split page: its rows are inside
				ReadRows(e, c, out, depth + 1)
			end
		end
	end
end

L.AddScanner({
	addon = "EllesmereUI", label = "EllesmereUI",
	Available = function()
		local e = EUI()
		return e ~= nil and type(e.Show) == "function" and type(e.SelectModule) == "function"
			and type(e.SelectPage) == "function" and type(e.GetModuleTitle) == "function"
			and type(e.GetActiveModule) == "function" and type(e.ADDON_ROSTER) == "table"
	end,
	Begin = function()
		local e = EUI()
		eWas = { module = Method(e, "GetActiveModule"), page = Method(e, "GetActivePage"), folded = {} }
		-- it unfolds a sidebar group when a module in it is opened: note which were folded
		local saved = rawget(_G, "EllesmereUIDB")
		local folded = type(saved) == "table" and saved.sidebarCollapsed
		for group, on in pairs(type(folded) == "table" and folded or {}) do
			if on then eWas.folded[group] = on end
		end
	end,
	Open = function() Method(EUI(), "Show") end,
	Ready = function()
		local e = EUI()
		return e ~= nil and not e._openPending and type(e._tabBar) == "table" and type(e._scrollFrame) == "table"
			and Method(e, "IsShown") and true or false
	end,
	Sections = function()
		local e = EUI()
		local keys, list = {}, {}
		if type(e.GLOBAL_KEY) == "string" then keys[#keys + 1] = e.GLOBAL_KEY end
		for _, entry in ipairs(e.ADDON_ROSTER) do
			if type(entry) == "table" and type(entry.folder) == "string" then keys[#keys + 1] = entry.folder end
		end
		for _, key in ipairs(keys) do
			local title = not SKIP_MODULES[key] and Method(e, "GetModuleTitle", key)
			if type(title) == "string" and title ~= "" then list[#list + 1] = { key = key, title = Plain(title) } end
		end
		return list
	end,
	Enter = function(section)
		local e = EUI()
		Method(e, "SelectModule", section.key)
		return Method(e, "GetActiveModule") == section.key
	end,
	Pages = function()
		local e = EUI()
		local list = {}
		for _, tab in ipairs(type(e._tabBar._tabButtons) == "table" and e._tabBar._tabButtons or {}) do
			if type(tab) == "table" and type(tab._name) == "string" and not tab._disabled and not SKIP_PAGES[tab._name] then
				local shown = type(tab._label) == "table" and tab._label.GetText and tab._label:GetText()
				list[#list + 1] = { name = tab._name, title = type(shown) == "string" and shown ~= "" and Plain(shown) or tab._name }
			end
		end
		return list
	end,
	Select = function(section, page)
		local e = EUI()
		Method(e, "SelectPage", page.name)
		-- a tab can be a link into another module: that page belongs there, so come back
		if Method(e, "GetActiveModule") ~= section.key then
			Method(e, "SelectModule", section.key)
			return false
		end
		return Method(e, "GetActivePage") == page.name
	end,
	Read = function()
		local e = EUI()
		local out = {}
		local content = type(e._scrollFrame.GetScrollChild) == "function" and e._scrollFrame:GetScrollChild()
		-- the page in view is the shown child of the scroll area; pages kept from before are hidden
		ReadRows(e, content, out, 1)
		return out
	end,
	End = function()
		local e = EUI()
		if not e then return end
		if eWas then
			-- back to the module and page you had, which also puts the last page's preview away
			local back = eWas.module or e.GLOBAL_KEY
			if back and Method(e, "IsShown") then
				Method(e, "SelectModule", back)
				if eWas.page then Method(e, "SelectPage", eWas.page) end
			end
			local saved = rawget(_G, "EllesmereUIDB")
			if type(saved) == "table" and type(saved.sidebarCollapsed) == "table" then
				for group, on in pairs(eWas.folded) do saved.sidebarCollapsed[group] = on end
			end
			eWas = nil
		end
		Method(e, "Hide")
	end,
	OpenAt = function(_, page, row)
		local e = EUI()
		if not e then return end
		if InCombatLockdown() then
			Print("EllesmereUI's settings open out of combat")
			return
		end
		local section = row and type(row[2]) == "string" and row[2] or nil
		if type(e.NavigateToElementSettings) == "function" then
			-- its own jump: the page, scrolled to the section, the row glowing
			pcall(e.NavigateToElementSettings, e, page.m, page.p, section, nil, section and row[1] or nil)
		else
			Method(e, "Show")
			C_Timer.After(0.1, function()
				Method(e, "SelectModule", page.m)
				Method(e, "SelectPage", page.p)
			end)
		end
	end,
})
