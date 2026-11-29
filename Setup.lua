-- Launchpad's setup window: pick the key that opens the menu, right here.
--
-- It opens by itself the first time Launchpad runs with no key set (once per account),
-- and again from /launchpad key or the "Key to open it" row in the settings. Click the
-- big box and press a key: that key (with Shift, Ctrl or Alt if held) is bound to
-- Launchpad's own binding, the one under Options > Keybindings > AddOns, and saved.
-- A key another binding uses asks for a second press before it's taken.
--
-- The Windows key can't be a game binding. Pressing it in the box, or the switch under
-- it, turns on Launchpad's own listener for it (see "The Windows key" in Launchpad.lua).
--
-- The window also says when ItemTree is missing, since the search leans on it.
-- It's drawn like the menu (Menu.lua's colours and helpers), not with LibSummaryPanel:
-- that library has no key-capture row.
local _, ns = ...
local L = ns.L
local UI = L.UI
local Fill, Border, Text, C = UI.Fill, UI.Border, UI.Text, UI.C
local AR, AG, AB = UI.accent[1], UI.accent[2], UI.accent[3]

local ACTION = "LAUNCHPAD_TOGGLE"
local W, PAD = 480, 18
-- keys that are held with another key, not bound on their own
local MODIFIER = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true, UNKNOWN = true }
local MOUSE = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }

local frame
local capturing, pending = false, nil -- pending: a key in use elsewhere, waiting for its second press
local note                             -- what the last press did, shown until the next one

local function KeyName(key)
	return (GetBindingText and GetBindingText(key)) or key
end

local function ActionName(action)
	local name = (GetBindingName and GetBindingName(action)) or _G["BINDING_NAME_" .. action]
	return (type(name) == "string" and name ~= "") and name or action
end

local function Save()
	local save = SaveBindings or AttemptToSaveBindings
	if save then pcall(save, (GetCurrentBindingSet and GetCurrentBindingSet()) or 1) end
end

-- Launchpad's keys, as the game has them
function L.BoundKeys()
	if not GetBindingKey then return {} end
	return { GetBindingKey(ACTION) }
end

-- Bind a key ("F6", "CTRL-SPACE", "BUTTON4") to the menu, replacing the key it had.
-- Returns true, or false and why: "combat", "taken" (and what has it, unless force), "refused".
function L.BindKey(combo, force)
	if InCombatLockdown() then return false, "combat" end
	if not SetBinding then return false, "refused" end
	local action = (GetBindingAction and GetBindingAction(combo)) or ""
	if action ~= "" and action ~= ACTION and not force then return false, "taken", ActionName(action) end
	for _, old in ipairs(L.BoundKeys()) do
		if old ~= combo then SetBinding(old) end
	end
	if not SetBinding(combo, ACTION) then return false, "refused" end
	Save()
	L.Changed()
	return true
end

function L.ClearKey()
	if InCombatLockdown() or not SetBinding then return false end
	for _, old in ipairs(L.BoundKeys()) do SetBinding(old) end
	Save()
	L.Changed()
	return true
end

-- ---------------------------------------------------------------------------
-- The window
-- ---------------------------------------------------------------------------
local Refresh

local function StopCapture()
	capturing, pending = false, nil
	if frame then frame:EnableKeyboard(false) end
	Refresh()
end

local function StartCapture()
	if InCombatLockdown() then
		note = "Keys can't be changed in combat. Try again after the fight."
		Refresh()
		return
	end
	capturing, pending, note = true, nil, nil
	frame:EnableKeyboard(true)
	if frame.SetPropagateKeyboardInput then frame:SetPropagateKeyboardInput(false) end
	Refresh()
end

-- a key (or BUTTON3..5) pressed while the box is listening
local function Take(key)
	if MODIFIER[key] then return end
	if key == "ESCAPE" then
		StopCapture()
		return
	end
	if L.WIN_KEYS[key] then
		L.SetWinKey(true)
		note = "The game sees your Windows key, so it opens the menu from now on."
		StopCapture()
		return
	end
	local combo = (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "")
		.. (IsShiftKeyDown() and "SHIFT-" or "") .. key
	local ok, why, other = L.BindKey(combo, pending == combo)
	if ok then
		note = nil
		StopCapture()
	elseif why == "taken" then
		pending = combo
		note = KeyName(combo) .. " is used for " .. tostring(other) .. ". Press it again to give it to Launchpad instead."
		Refresh()
	elseif why == "combat" then
		note = "Keys can't be changed in combat. Try again after the fight."
		StopCapture()
	else
		note = "The game wouldn't take " .. KeyName(combo) .. ". Try another key."
		Refresh()
	end
end

-- stack the window's pieces top to bottom; text heights are only known once drawn
local function Layout()
	local y = -PAD
	for _, e in ipairs(frame.stack) do
		local r = e.region
		if r:IsShown() then
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, y)
			local h = e.h
			if not h then
				r:SetWidth(W - PAD * 2)
				h = math.max(tonumber(r:GetStringHeight()) or 0, e.size or 12)
			else
				r:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, y)
				r:SetHeight(h)
			end
			y = y - h - (e.gap or 8)
		end
	end
	frame:SetHeight(-y + PAD - 8)
end

Refresh = function()
	if not frame then return end
	local keys = L.BoundKeys()
	local key = keys[1]
	local kb = frame.keyBox
	if capturing then
		kb.text:SetText("Press a key...")
		kb.text:SetTextColor(AR, AG, AB)
		kb.edge:Show()
	else
		kb.text:SetText(key and KeyName(key) or "Click here, then press a key")
		kb.text:SetTextColor(C.text[1], C.text[2], C.text[3])
		kb.edge:Hide()
	end
	local status
	if note then
		status = note
	elseif capturing then
		status = "Shift, Ctrl and Alt can be held with it. Mouse buttons 3 to 5 work too. Escape cancels."
	elseif key then
		status = KeyName(key) .. " opens the menu. Click the box to change it."
	else
		status = "No key yet. The minimap button and /launchpad open the menu too."
	end
	frame.status:SetText(status)
	frame.clear:SetShown(key ~= nil and not capturing)

	local win = L.db and L.db.winKey
	frame.winRow.state:SetText(win and "on" or "off")
	if win then frame.winRow.state:SetTextColor(AR, AG, AB) else frame.winRow.state:SetTextColor(C.text3[1], C.text3[2], C.text3[3]) end

	-- ItemTree: the search finds items, NPCs and quests through it
	local it = L.ItemTreeState()
	frame.searchHead:SetShown(it ~= "on")
	frame.searchText:SetShown(it ~= "on")
	if it == "missing" then
		frame.searchText:SetText("For the full search, install ItemTree. With it the search box also finds items, recipes, NPCs,"
			.. " quests, vendors and zones. Without it, it finds your addons, game windows, links, gear sets and talents.")
	elseif it == "off" then
		frame.searchText:SetText("ItemTree is installed but switched off. Turn it on in the addon list for the full search:"
			.. " items, recipes, NPCs, quests, vendors and zones.")
	end
	Layout()
end

local function FlatButton(parent, label, onClick)
	local b = CreateFrame("Button", nil, parent)
	b.bg = Fill(b, "BACKGROUND", C.hover)
	b.bg:SetAllPoints()
	Border(b, C.line)
	b.text = Text(b, 13, C.text)
	b.text:SetPoint("CENTER")
	b.text:SetText(label)
	b:SetScript("OnEnter", function(self) self.text:SetTextColor(AR, AG, AB) end)
	b:SetScript("OnLeave", function(self) self.text:SetTextColor(C.text[1], C.text[2], C.text[3]) end)
	b:SetScript("OnClick", onClick)
	return b
end

local function Build()
	frame = CreateFrame("Frame", "LaunchpadSetup", UIParent)
	frame:SetFrameStrata("DIALOG")
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:SetSize(W, 300)
	frame:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
	local bg = Fill(frame, "BACKGROUND", C.bg)
	bg:SetAllPoints()
	Border(frame, C.edge)
	local accent = frame:CreateTexture(nil, "ARTWORK")
	accent:SetColorTexture(AR, AG, AB, 1)
	accent:SetPoint("TOPLEFT", 1, -1)
	accent:SetPoint("TOPRIGHT", -1, -1)
	accent:SetHeight(2)

	local stack = {}
	frame.stack = stack
	local function Para(size, color, gap)
		local fs = Text(frame, size, color)
		fs:SetWordWrap(true)
		fs:SetJustifyV("TOP")
		stack[#stack + 1] = { region = fs, size = size, gap = gap }
		return fs
	end
	local function Head(text)
		local fs = Para(10, C.text3, 6)
		fs:SetText(text)
		return fs
	end

	local title = Para(18, C.text, 6)
	title:SetText("Launchpad")
	local sub = Para(13, C.text2, 14)
	sub:SetText("A start menu for your addons. It opens from its minimap button, or from a key: pick the key here.")

	-- the key box: click, then press the key
	local kb = CreateFrame("Button", "LaunchpadSetupKey", frame)
	kb:RegisterForClicks("AnyUp")
	local field = Fill(kb, "BACKGROUND", C.field)
	field:SetAllPoints()
	Border(kb, C.edge)
	kb.edge = kb:CreateTexture(nil, "ARTWORK")
	kb.edge:SetColorTexture(AR, AG, AB, 1)
	kb.edge:SetPoint("BOTTOMLEFT", 1, 1)
	kb.edge:SetPoint("BOTTOMRIGHT", -1, 1)
	kb.edge:SetHeight(2)
	kb.text = Text(kb, 16, C.text)
	kb.text:SetJustifyH("CENTER")
	kb.text:SetPoint("CENTER")
	kb:SetScript("OnClick", function(_, mouseButton)
		if mouseButton == "LeftButton" then
			if capturing then StopCapture() else StartCapture() end
		elseif capturing and MOUSE[mouseButton] then
			Take(MOUSE[mouseButton])
		end
	end)
	frame.keyBox = kb
	stack[#stack + 1] = { region = kb, h = 46, gap = 8 }

	frame.status = Para(12, C.text2, 8)
	frame.clear = FlatButton(frame, "Remove the key", function()
		note = L.ClearKey() and "Key removed." or "Keys can't be changed in combat."
		Refresh()
	end)
	stack[#stack + 1] = { region = frame.clear, h = 22, gap = 16 }

	Head("THE WINDOWS KEY")
	local winText = Para(12, C.text2, 8)
	winText:SetText("A game key binding can't hold the Windows key, so Launchpad listens for it itself. Switch it on below"
		.. " (or press it in the box above), then press the Windows key. If the menu doesn't open, Windows is keeping"
		.. " that key and the game never sees it: pick another key. /launchpad keytest names every key the game does see.")
	local row = CreateFrame("Button", nil, frame)
	row.bg = Fill(row, "BACKGROUND", C.hover)
	row.bg:SetAllPoints()
	row.label = Text(row, 13, C.text)
	row.label:SetPoint("LEFT", row, "LEFT", 10, 0)
	row.label:SetText("Open with the Windows key")
	row.state = Text(row, 13, C.text3)
	row.state:SetJustifyH("RIGHT")
	row.state:SetPoint("RIGHT", row, "RIGHT", -10, 0)
	row:SetScript("OnClick", function()
		L.SetWinKey(not L.db.winKey)
		note = nil
		Refresh()
	end)
	frame.winRow = row
	stack[#stack + 1] = { region = row, h = 26, gap = 16 }

	frame.searchHead = Head("SEARCH")
	frame.searchText = Para(12, C.text2, 16)

	frame.done = FlatButton(frame, "Done", function() frame:Hide() end)
	stack[#stack + 1] = { region = frame.done, h = 28, gap = 8 }

	frame:SetScript("OnKeyDown", function(_, key)
		if capturing then Take(key) end
	end)
	frame:SetScript("OnShow", function()
		Refresh()
		-- once more when the text has been drawn and its heights are known
		C_Timer.After(0, function() if frame:IsShown() then Layout() end end)
	end)
	frame:SetScript("OnHide", function()
		capturing, pending, note = false, nil, nil
		frame:EnableKeyboard(false)
		-- seen: it doesn't open by itself again
		if L.db then L.db.welcomed = true end
	end)
	if UISpecialFrames then table.insert(UISpecialFrames, "LaunchpadSetup") end
	frame:Hide()
	L.setup = frame
end

function L.ShowSetup()
	if not L.db then return end
	if not frame then Build() end
	if frame:IsShown() then Refresh() else frame:Show() end
end

-- for tests
function L.SetupPress(key) if frame and capturing then Take(key) end end
function L.SetupCapturing() return capturing end

-- ---------------------------------------------------------------------------
-- First run: no key, no Windows key, never shown on this account
-- ---------------------------------------------------------------------------
local waiting = false
local function Welcome()
	local db = L.db
	if not db or db.welcomed then return end
	if #L.BoundKeys() > 0 or db.winKey then
		db.welcomed = true
		return
	end
	if InCombatLockdown() then
		waiting = true
		return
	end
	waiting = false
	L.ShowSetup()
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_ENTERING_WORLD" then
		-- a moment after the loading screen, when the key bindings are in
		C_Timer.After(2, Welcome)
	elseif waiting then
		Welcome()
	end
end)
