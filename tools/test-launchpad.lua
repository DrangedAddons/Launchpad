-- Scenario test for Launchpad under the WoW mock. Run: luarun.ps1 -Script <this file>
local M = dofile("D:/Games/World of Warcraft/AddonDevTools/wowmock.lua")
local check, log, fire, advance = M.check, M.log, M.fire, M.advance
local DIR = "D:/Games/World of Warcraft/_forever_/Interface/AddOns/Launchpad"

M.forever()
log("== Launchpad scenario test")

-- secure frames: attributes are kept, state drivers recorded (the mock has neither)
local realCreateFrame = CreateFrame
function CreateFrame(...)
	local f = realCreateFrame(...)
	f._attrs = {}
	f.SetAttribute = function(self, k, v) self._attrs[k] = v end
	f.GetAttribute = function(self, k) return self._attrs[k] end
	f.EnableKeyboard = function(self, v) self._keyboard = v end
	f.SetPropagateKeyboardInput = function(self, v) self._propagate = v end
	f.SetFrameStrata = function(self, s) self._strata = s end
	f.GetFrameStrata = function(self) return self._strata end
	return f
end
local drivers = {}
function RegisterStateDriver(f, state, cond) drivers[#drivers + 1] = { f = f, state = state, cond = cond } end
function ToggleFrame(f) if f:IsShown() then f:Hide() else f:Show() end end
-- override bindings, and modifier keys a test can hold down
local overrides = {}
function SetOverrideBindingClick(owner, _, key, name, button) overrides[key] = { owner = owner, name = name, button = button } end
function ClearOverrideBindings(owner) for k, v in pairs(overrides) do if v.owner == owner then overrides[k] = nil end end end
local mods = {}
function IsShiftKeyDown() return mods.shift or false end
function IsControlKeyDown() return mods.ctrl or false end
function IsAltKeyDown() return mods.alt or false end
-- keys and typed characters reach the menu while it has the keyboard
local function Key(k) LaunchpadMenu._scripts.OnKeyDown(LaunchpadMenu, k) end
local function Type(s) for ch in s:gmatch(".") do LaunchpadMenu._scripts.OnChar(LaunchpadMenu, ch) end end

local function step(label, fn)
	local ok, err = pcall(fn)
	check(ok, label, err)
	return ok
end
local function chat(pat)
	for _, l in ipairs(M.chat) do if l:find(pat) then return true end end
	return false
end

-- installed addons: folder, title, notes
local INSTALLED = {
	{ "Bazaar", "Bazaar", "Auction house analysis" },
	{ "FarmLog", "FarmLog", "Logs loot, kills and gold per hour" },
	{ "FojjiCore", "|cff66b3ffFojji|r|cffff4444Core|r", "Fojji's toolkit" },
	{ "Launchpad", "Launchpad", "A start menu" },
	{ "NovaInstanceTracker", "Nova Instance Tracker", "Instance lockouts" },
	{ "Questie", "|cFF00FF00Questie|r", "Quest helper" },
	{ "SomeLongAddon", "Some Addon With A Really Very Long Title", "" },
	{ "TradeSkillMaster", "TradeSkillMaster", "Auction house addon" },
}
C_AddOns = {
	GetNumAddOns = function() return #INSTALLED end,
	GetAddOnInfo = function(i) local a = INSTALLED[i] return a[1], a[2], a[3] end,
	GetAddOnMetadata = function(_, field) if field == "Version" then return "0.1.0-test" end end,
}
local bindings = {}
function GetBindingKey(cmd) return bindings[cmd] end
function GetBindingText(key) return key end
function ReloadUI() M.reloaded = true end
-- the mock's tooltip doesn't keep its owner
local setOwner = GameTooltip.SetOwner
function GameTooltip:SetOwner(owner, ...) setOwner(self, owner, ...) self._owner = owner end
function GameTooltip:GetOwner() return self._owner end

-- WoW Forever's Equipment Manager and dual spec (filled in later: none at first)
local sets, used = {}, {}
C_EquipmentSet = {
	GetEquipmentSetIDs = function()
		local ids = {}
		for id in pairs(sets) do ids[#ids + 1] = id end
		table.sort(ids, function(a, b) return a > b end)
		return ids
	end,
	GetEquipmentSetInfo = function(id)
		local s = sets[id]
		if not s then return nil end
		return s.name, s.icon, id, s.worn, 17, 17 - s.lost, 0, s.lost, 0
	end,
	UseEquipmentSet = function(id)
		used[#used + 1] = id
		for k, s in pairs(sets) do s.worn = (k == id) end
		return true
	end,
	CreateEquipmentSet = function(name, icon)
		local id = 0
		for k in pairs(sets) do id = math.max(id, k) end
		sets[id + 1] = { name = name, icon = icon, worn = true, lost = 0 }
	end,
	SaveEquipmentSet = function(id) sets[id].saved = true end,
	DeleteEquipmentSet = function(id) sets[id] = nil end,
}
local activeGroup, numGroups, switched = 1, 1, {}
function GetNumSpecGroups() return numGroups end
C_SpecializationInfo = {
	GetActiveSpecGroup = function() return activeGroup end,
	SetActiveSpecGroup = function(g) switched[#switched + 1] = g end,
	GetCombatConfigIDForSpecGroup = function(g) return 100 + g end,
}
-- a priest: Primary 0/21/30 (Shadow leads), Secondary 31/20/0 (Discipline leads)
local BUILDS = { [101] = { 0, 21, 30 }, [102] = { 31, 20, 0 } }
C_Traits = {
	GetConfigInfo = function() return { treeIDs = { 7 } } end,
	GetGroupDisplayInfoByTreeID = function()
		return { { groupID = 12, displayName = "Holy", orderIndex = 2 }, { groupID = 11, displayName = "Discipline", orderIndex = 1 },
			{ groupID = 13, displayName = "Shadow", orderIndex = 3 } }
	end,
	GetGroupCurrencyInfo = function(cfg, ids)
		local out = {}
		for i, id in ipairs(ids) do out[i] = { traitNodeGroupID = id, currencyInfos = { { spent = BUILDS[cfg][i] } } } end
		return out
	end,
}
M.state.class, M.state.classFile = "Priest", "PRIEST"

M.loadAddon(DIR, "Launchpad", {
	"Libs/LibStub/LibStub.lua", "Libs/CallbackHandler-1.0/CallbackHandler-1.0.lua",
	"Libs/LibDataBroker-1.1/LibDataBroker-1.1.lua", "Libs/LibDBIcon-1.0/LibDBIcon-1.0.lua",
	"Libs/LibSummaryPanel-1.0/LibSummaryPanel-1.0.lua", "Launchpad.lua", "Menu.lua", "Setup.lua",
})
local L = Launchpad
local LDB, DBI = LibStub("LibDataBroker-1.1"), LibStub("LibDBIcon-1.0")
check(L and L.Entries and L.ToggleMenu, "loads")
check(BINDING_NAME_LAUNCHPAD_TOGGLE == "Open the start menu", "names its key binding")

-- other addons' launchers: clicks and tooltips are recorded
local clicks, events = {}, {}
local function Launcher(name, icon, extra)
	extra = extra or {}
	local obj = { type = "launcher", icon = icon, label = extra.label or name,
		OnClick = function(frame, mouseButton) clicks[#clicks + 1] = { name = name, button = mouseButton, frame = frame } end }
	if extra.enter then
		obj.OnEnter = function(frame) events[#events + 1] = name .. " enter" ; GameTooltip:SetOwner(frame) GameTooltip:AddLine(name .. " qtip") end
		obj.OnLeave = function() events[#events + 1] = name .. " leave" end
	else
		obj.OnTooltipShow = function(tt) tt:AddLine(name .. " tooltip") end
	end
	obj = LDB:NewDataObject(name, obj)
	local sv = { hide = extra.hide or false }
	DBI:Register(name, obj, sv)
	return obj, sv
end

-- Bazaar loads before Launchpad (A-Z), so its button already exists at Launchpad's ADDON_LOADED
Launcher("Bazaar", "Interface\\Icons\\INV_Misc_Spyglass_02")
-- EllesmereUI Minimap already tracks Bazaar's button as shown
_G._EBS_AddonVisible = { [DBI:GetMinimapButton("Bazaar")] = true }
LaunchpadDB, LaunchpadCharDB = nil, nil
fire("ADDON_LOADED", "Launchpad")
local db = LaunchpadDB
local cdb = LaunchpadCharDB
db.welcomed = true -- the setup window has its own test (tools/test/smoke.lua)
check(db and db.hideButtons == true and db.winKey == false, "defaults: hide the other buttons, no Windows key")
check(not DBI:GetMinimapButton("Bazaar"):IsShown(), "a button made before Launchpad loaded is hidden at its ADDON_LOADED")
check(_G._EBS_AddonVisible[DBI:GetMinimapButton("Bazaar")] == false, "and EllesmereUI Minimap is told it's hidden")

-- addons loading after Launchpad
Launcher("Questie", "Interface\\Icons\\INV_Misc_Book_08")
Launcher("TradeSkillMaster", "Interface\\Addons\\TradeSkillMaster\\Media\\TSM_Icon")
Launcher("FojjiCore", "Interface\\AddOns\\FojjiCore\\textures\\F_icon.png")
Launcher("NovaInstanceTracker", "Interface\\Icons\\INV_Misc_Map_01", { enter = true })
Launcher("SomeLongAddon", "Interface\\Icons\\INV_Misc_Gem_01", { label = "Long One" })
local _, hiddenSV = Launcher("Hushed", "Interface\\Icons\\INV_Misc_Bone_01", { hide = true })
check(not DBI:GetMinimapButton("Questie"):IsShown(), "a button made later is hidden as it's made")

-- a hand-made minimap button (FarmLog's), and one of Blizzard's
local farm = CreateFrame("Button", "FarmLog_MinimapButton", Minimap)
farm.icon = farm:CreateTexture(nil, "ARTWORK")
function farm.icon:GetTexture() return "Interface\\AddOns\\FarmLog\\assets\\FarmLogIconON" end
local farmClicks, farmEnter = {}, 0
farm:SetScript("OnClick", function(self, mouseButton) farmClicks[#farmClicks + 1] = { self = self, button = mouseButton } end)
farm:SetScript("OnEnter", function(self)
	farmEnter = farmEnter + 1
	GameTooltip:SetOwner(self)
	GameTooltip:AddLine("FarmLog own tooltip")
	GameTooltip:Show()
end)
farm:SetScript("OnLeave", function() farmEnter = farmEnter - 1 end)
local queue = CreateFrame("Button", "QueueStatusMinimapButton", Minimap)
queue:SetScript("OnClick", function() end)

fire("PLAYER_LOGIN")
advance(0.1)
fire("PLAYER_ENTERING_WORLD", true, false)
advance(13)

log("-- the entries")
local entries = L.Entries()
local labels = {}
for _, e in ipairs(entries) do labels[#labels + 1] = e.label end
local joined = table.concat(labels, ", ")
check(joined == "Bazaar, FarmLog, FojjiCore, Hushed, Long One, Nova Instance Tracker, Questie, TradeSkillMaster",
	"every minimap icon, A-Z, by its title (colour codes stripped, a too-long title gives its launcher's label)", joined)
check(not joined:find("Launchpad") and not joined:find("QueueStatus"), "not Launchpad's own, nor Blizzard's")
local function E(label) for _, e in ipairs(L.Entries()) do if e.label == label then return e end end end
check(E("FarmLog").kind == "frame" and E("FarmLog").iconRegion == farm.icon, "FarmLog's hand-made button, with its icon")
check(E("Bazaar").notes == "Auction house analysis", "with its addon's notes")

log("-- hiding the other buttons")
local function Shown(name) return DBI:GetMinimapButton(name):IsShown() end
check(not Shown("Questie") and not Shown("TradeSkillMaster") and not farm:IsShown(), "the other buttons are hidden")
check(queue:IsShown(), "Blizzard's queue button isn't touched")
check(Shown("Launchpad"), "Launchpad's own button shows")
DBI:Show("Questie")
farm:Show()
check(not Shown("Questie") and not farm:IsShown(), "an addon showing its button again doesn't bring it back")
step("keeping Questie's own button", function() L.SetKeep(E("Questie"), true) end)
check(Shown("Questie") and db.keep["dbi:Questie"], "shows it again")
step("and hiding it again", function() L.SetKeep(E("Questie"), false) end)
check(not Shown("Questie"), "hides it")
-- Satchel hides Bazaar's button itself
local satchelApplied = 0
Satchel = { ApplyButtons = function() satchelApplied = satchelApplied + 1; DBI:Hide("Bazaar") end }
step("turning hiding off", function() L.SetHideButtons(false) end)
check(Shown("Questie") and Shown("TradeSkillMaster") and farm:IsShown(), "brings every button back")
check(not Shown("Hushed"), "but not one its addon has hidden itself")
check(satchelApplied > 0 and not Shown("Bazaar"), "and Satchel hides its own addons' buttons again")
check(_G._EBS_AddonVisible[DBI:GetMinimapButton("Bazaar")] == false, "EllesmereUI Minimap is told what's shown")
step("turning it back on", function() L.SetHideButtons(true) end)
check(not Shown("Questie") and not farm:IsShown(), "hides them again")
Satchel = nil

log("-- the menu")
local menu
step("left-clicking Launchpad's button", function()
	local b = DBI:GetMinimapButton("Launchpad")
	b.dataObject.OnClick(b, "LeftButton")
	menu = LaunchpadMenu
end)
check(menu and menu:IsShown(), "opens the menu")
local slots = menu.slots
local function SlotText(i)
	local s = slots[i]
	if not s:IsShown() then return nil end
	if s.head:IsShown() then return "#" .. s.head:GetText() end
	return s.text:GetText()
end
local function Slots()
	local t = {}
	for i = 1, #slots do local x = SlotText(i) if x then t[#t + 1] = x end end
	return table.concat(t, ", ")
end
local function Slot(label) for _, s in ipairs(slots) do if s:IsShown() and s.text:IsShown() and s.text:GetText() == label then return s end end end
check(Slots() == "#ALL ADDONS, Bazaar, FarmLog, FojjiCore, Hushed, Long One, Nova Instance Tracker, Questie, TradeSkillMaster",
	"lists every icon under ALL ADDONS", Slots())
check(Slot("Questie").icon:IsShown(), "with its icon")
check(menu.foot.name:GetText() == UnitName("player"), "the footer shows you", menu.foot.name:GetText())

step("hovering Questie", function() Slot("Questie")._scripts.OnEnter(Slot("Questie")) end)
check(table.concat(GameTooltip._lines, "|"):find("Questie tooltip"), "shows Questie's own tooltip")
check(Slot("Questie").sel:IsShown(), "and highlights the row")
step("leaving it", function() Slot("Questie")._scripts.OnLeave(Slot("Questie")) end)
step("hovering Nova (an OnEnter launcher)", function() Slot("Nova Instance Tracker")._scripts.OnEnter(Slot("Nova Instance Tracker")) end)
step("and leaving", function() Slot("Nova Instance Tracker")._scripts.OnLeave(Slot("Nova Instance Tracker")) end)
check(events[1] == "NovaInstanceTracker enter" and events[2] == "NovaInstanceTracker leave", "calls its OnEnter and OnLeave",
	table.concat(events, ", "))
step("hovering FarmLog (hand-made)", function() Slot("FarmLog")._scripts.OnEnter(Slot("FarmLog")) end)
check(farmEnter == 1 and table.concat(GameTooltip._lines, "|"):find("FarmLog own tooltip"), "runs its own OnEnter")
step("leaving it", function() Slot("FarmLog")._scripts.OnLeave(Slot("FarmLog")) end)
check(farmEnter == 0, "and its OnLeave")

step("clicking Questie", function() Slot("Questie")._scripts.OnClick(Slot("Questie"), "LeftButton") end)
local last = clicks[#clicks]
check(last and last.name == "Questie" and last.button == "LeftButton", "does what Questie's button does")
check(last and last.frame == DBI:GetMinimapButton("Launchpad"), "anchored to Launchpad's button")
check(not menu:IsShown(), "and closes the menu")
step("right-clicking TradeSkillMaster", function()
	L.ToggleMenu("click")
	Slot("TradeSkillMaster")._scripts.OnClick(Slot("TradeSkillMaster"), "RightButton")
end)
check(clicks[#clicks].name == "TradeSkillMaster" and clicks[#clicks].button == "RightButton", "passes the right-click on")
step("clicking FarmLog", function()
	L.ToggleMenu("click")
	Slot("FarmLog")._scripts.OnClick(Slot("FarmLog"), "LeftButton")
end)
check(#farmClicks == 1 and farmClicks[1].self == farm and farmClicks[1].button == "LeftButton", "runs its button's own OnClick")

log("-- pins")
step("clicking Questie's star", function()
	L.ToggleMenu("click")
	Slot("Questie").star._scripts.OnClick(Slot("Questie").star)
end)
check(db.pinned[1] == "dbi:Questie", "pins it")
check(Slots():find("^#PINNED, Questie, #ALL ADDONS, Bazaar"), "pinned entries come first", Slots())
check(menu:IsShown(), "the menu stays open")
step("and pinning FojjiCore", function() L.SetPinned(E("FojjiCore"), true) end)
check(Slots():find("^#PINNED, Questie, FojjiCore, #ALL ADDONS"), "in the order pinned", Slots())
check(slots[2].star.pinned == true and slots[6].star.pinned == false, "a pinned entry's star is lit, others are dim")
step("a hand-made button whose tooltip the game won't show", function()
	local s = Slot("FarmLog")
	local enter = farm._scripts.OnEnter
	farm:SetScript("OnEnter", function(self) farmEnter = farmEnter + 1 end)
	s._scripts.OnEnter(s)
	check(table.concat(GameTooltip._lines, "|"):find("Logs loot"), "gets ours: its name and notes")
	s._scripts.OnLeave(s)
	farm:SetScript("OnEnter", enter)
end)
check(farmEnter == 0, "and its OnLeave still runs")

log("-- search and keys")
step("typing 'nova'", function() L.StartTyping() Type("nova") end)
check(Slots() == "Nova Instance Tracker", "finds Nova by its name", Slots())
check(slots[1].sel:IsShown(), "and selects it")
step("Enter", function() Key("ENTER") end)
check(clicks[#clicks].name == "NovaInstanceTracker" and not menu:IsShown(), "opens it and closes the menu")
step("typing something that isn't there", function()
	L.ToggleMenu("click")
	L.StartTyping() Type("zzz")
end)
check(Slots():find("^#Nothing called"), "says so", Slots())
step("Escape clears the search", function() Key("ESCAPE") end)
check(menu.search.text:GetText() == "" and menu:IsShown() and Slots():find("^#PINNED"), "and shows everything again")
step("Down, Down", function()
	Key("DOWN")
	Key("DOWN")
end)
check(slots[3].sel:IsShown() and SlotText(3) == "FojjiCore", "moves down the entries, past headers", Slots())
step("Down again skips the ALL ADDONS header", function() Key("DOWN") end)
check(slots[5].sel:IsShown() and SlotText(5) == "Bazaar", "to Bazaar")
step("Enter", function() Key("ENTER") end)
check(clicks[#clicks].name == "Bazaar", "opens the selected one")
step("Escape twice", function()
	L.ToggleMenu("click")
	Key("ESCAPE")
end)
check(not menu:IsShown(), "an empty search's Escape closes the menu")
step("a click elsewhere", function()
	L.ToggleMenu("click")
	fire("GLOBAL_MOUSE_DOWN", "LeftButton")
end)
check(not menu:IsShown(), "closes it")

log("-- key binding and the Windows key")
step("the key binding", function() L.ToggleMenu("key") end)
check(menu:IsShown() and not L.Typing(), "opens the menu, not typing yet")
advance(0.05)
check(L.Typing() and menu._keyboard, "then it takes your typing")
L.HideMenu()
local enabled
step("turning the Windows key on", function() L.SetWinKey(true) end)
local kf = L.keyFrame
check(kf and db.winKey, "makes a key listener")
step("pressing a letter", function() kf._scripts.OnKeyDown(kf, "W") end)
check(not menu:IsShown(), "does nothing")
step("pressing the Windows key", function() kf._scripts.OnKeyDown(kf, "LMETA") end)
check(menu:IsShown(), "opens the menu")
step("again", function() kf._scripts.OnKeyDown(kf, "LMETA") end)
check(not menu:IsShown(), "closes it")
step("turning it off", function() L.SetWinKey(false) end)
step("pressing the Windows key", function() kf._scripts.OnKeyDown(kf, "LMETA") end)
check(not menu:IsShown(), "does nothing now")
M.chat = {}
step("/launchpad keytest", function() SlashCmdList.LAUNCHPAD("keytest") end)
step("and a key", function() kf._scripts.OnKeyDown(kf, "RMETA") end)
check(chat("key: .*RMETA.*Windows key"), "names the key and says it's the Windows key")
check(not menu:IsShown(), "without opening the menu while the Windows key is off")
advance(16)
check(chat("key test over"), "ends after 15 s")

log("-- lots of icons scroll")
for i = 1, 20 do Launcher("Extra" .. i, "Interface\\Icons\\INV_Misc_Gem_0" .. (i % 5 + 1)) end
step("opening the menu", function() L.ToggleMenu("click") end)
check(menu.thumb:IsShown(), "shows a scroll thumb")
local first = Slots()
step("the mouse wheel", function() menu._scripts.OnMouseWheel(menu, -1) end)
check(Slots() ~= first and not Slots():find("^#PINNED"), "scrolls the list", Slots())
check(not Shown("Extra7"), "and the new addons' buttons were hidden as they were made")
L.HideMenu()

log("-- gear sets and talents (the right-hand column)")
db.showGame = false -- the game windows' tiles get their own section below
step("with no gear sets and no dual spec", function() L.ToggleMenu("click") end)
check(not menu.side:IsShown() and menu:GetWidth() == 290, "there's no right-hand column", menu:GetWidth())
L.HideMenu()
sets[1] = { name = "Healing", icon = 135907, worn = true, lost = 0 }
sets[2] = { name = "Tank", icon = 134952, worn = false, lost = 2 }
numGroups = 2
local sideRows = menu.sideRows
local function SideText(i)
	local s = sideRows[i]
	if not s:IsShown() then return nil end
	if s.head:IsShown() then return "#" .. s.head:GetText() end
	return s.text:GetText() .. (s.note:IsShown() and (" [" .. s.note:GetText() .. "]") or "") .. (s.check:IsShown() and " *" or "")
end
local function Side()
	local t = {}
	for i = 1, #sideRows do local x = SideText(i) if x then t[#t + 1] = x end end
	return table.concat(t, ", ")
end
local function SideRow(label) for _, s in ipairs(sideRows) do if s:IsShown() and s.text:IsShown() and s.text:GetText() == label then return s end end end
step("with two gear sets and dual spec", function() L.ToggleMenu("click") end)
check(menu.side:IsShown() and menu:GetWidth() == 526, "the menu grows a right-hand column", menu:GetWidth())
check(Side() == "#TALENTS, Shadow [0/21/30] *, Discipline [31/20/0], #GEAR SETS, Healing *, Tank [2 missing]",
	"talent groups by their leading tree with points, then gear sets; the active and worn ones ticked", Side())
check(SideRow("Shadow").icon and L.TalentGroups()[1].icon:find("ShadowWordPain"), "a talent group's icon is its leading tree's")
step("hovering Tank", function() SideRow("Tank")._scripts.OnEnter(SideRow("Tank")) end)
local tip = table.concat(GameTooltip._lines, "|")
check(tip:find("Tank") and tip:find("2 of its items aren't in your bags") and tip:find("to put it on"), "says what it is", tip)
check(SideRow("Tank").sel:IsShown(), "and highlights the row")
step("leaving it", function() SideRow("Tank")._scripts.OnLeave(SideRow("Tank")) end)
step("hovering Discipline", function() SideRow("Discipline")._scripts.OnEnter(SideRow("Discipline")) end)
tip = table.concat(GameTooltip._lines, "|")
check(tip:find("Secondary talents") and tip:find("Discipline = 31") and tip:find("to switch"), "lists the trees' points", tip)
SideRow("Discipline")._scripts.OnLeave(SideRow("Discipline"))
M.chat = {}
step("clicking Tank", function() SideRow("Tank")._scripts.OnClick(SideRow("Tank"), "LeftButton") end)
check(used[#used] == 2 and not menu:IsShown(), "puts it on and closes the menu")
check(chat("wearing Tank.*2 of its items aren't in your bags"), "and says 2 items are missing")
cdb.gearFor[2] = "Healing"
step("clicking Discipline", function()
	L.ToggleMenu("click")
	SideRow("Discipline")._scripts.OnClick(SideRow("Discipline"), "LeftButton")
end)
check(switched[#switched] == 2, "switches to the Secondary talents (the game casts it)")
step("the switch landing", function()
	activeGroup = 2
	fire("ACTIVE_TALENT_GROUP_CHANGED", 2, 1)
end)
check(used[#used] == 1 and chat("wearing Healing %(your Secondary talents%)"), "puts on the gear set those talents wear")
step("PLAYER_TALENT_UPDATE afterwards", function() fire("PLAYER_TALENT_UPDATE") end)
check(used[#used] == 1 and #used == 2, "doesn't put it on again")
step("opening the menu", function() L.ToggleMenu("click") end)
check(Side():find("Shadow %[0/21/30%], Discipline %[31/20/0%] %*") and Side():find("Healing %*"), "now ticks Discipline and Healing", Side())
L.HideMenu()

local realCombat = InCombatLockdown
InCombatLockdown = function() return true end
M.chat = {}
step("Tank in combat", function() L.EquipSet(L.FindGearSet("tank")) end)
check(#used == 2 and chat("when the fight ends"), "waits for the fight to end")
step("talents in combat", function() L.SwitchTalents(L.TalentGroups()[1]) end)
check(switched[#switched] == 2 and chat("can't change talents in combat"), "are refused")
InCombatLockdown = realCombat
step("the fight ending", function() fire("PLAYER_REGEN_ENABLED") end)
check(used[#used] == 2, "puts Tank on")

step("searching 'heal'", function()
	L.ToggleMenu("click")
	L.StartTyping() Type("heal")
end)
check(Slots() == "#GEAR SETS, Healing", "finds the gear set", Slots())
step("Enter", function() Key("ENTER") end)
check(used[#used] == 1, "puts it on")
step("searching 'shad'", function()
	L.ToggleMenu("click")
	L.StartTyping() Type("shad")
end)
check(Slots() == "#TALENTS, Shadow", "finds the talent group by its tree", Slots())
step("searching 'o'", function() L.SetQuery("o") end)
check(Slots():find("^#LINKS, Settings, #TALENTS, Shadow, Discipline, #ADDONS, FarmLog, FojjiCore"), "mixed results get a heading for each kind",
	Slots())
L.HideMenu()

M.chat = {}
step("/lpad gear tank", function() SlashCmdList.LAUNCHPAD("gear tank") end)
check(used[#used] == 2, "puts a gear set on by name")
step("/lpad gear bogus", function() SlashCmdList.LAUNCHPAD("gear bogus") end)
check(chat("your sets are Healing, Tank"), "lists the sets")
step("/lpad spec 1", function() SlashCmdList.LAUNCHPAD("spec 1") end)
check(switched[#switched] == 1, "switches to the Primary talents")
activeGroup = 1
fire("ACTIVE_TALENT_GROUP_CHANGED", 1, 2)
step("/lpad spec", function() SlashCmdList.LAUNCHPAD("spec") end)
check(switched[#switched] == 2, "with no number, the other group")
step("/launchpad debug", function() SlashCmdList.LAUNCHPAD("debug") end)
check(chat("gear sets: Healing, Tank %(worn%)") and chat("talent groups: 2, active 1: Primary Shadow 0/21/30 %(active%)"),
	"debug lists gear and talents")

db.showGear = false
step("gear sets turned off", function() L.ToggleMenu("click") end)
check(Side() == "#TALENTS, Shadow [0/21/30] *, Discipline [31/20/0]", "leaves only the talents", Side())
db.showTalents = false
L.RefreshMenu()
check(not menu.side:IsShown(), "and with talents off too, no column")
db.showGear, db.showTalents = true, true
L.HideMenu()

log("-- the game's windows (secure tiles at the top of the right-hand column)")
-- WoW Forever's micro menu buttons, and a character window with Character, Pet (hidden), Reputation, Skills and Honor tabs
local microClicks = {}
for _, n in ipairs({ "CharacterMicroButton", "SpellbookMicroButton", "TalentMicroButton", "ProfessionMicroButton",
	"QuestLogMicroButton", "GuildMicroButton", "QuickJoinToastButton", "LFDMicroButton", "LegacyMicroButton",
	"HelpMicroButton", "MainMenuMicroButton" }) do
	local b = CreateFrame("Button", n, UIParent)
	b:SetScript("OnClick", function() microClicks[#microClicks + 1] = n end)
end
CharacterFrame = CreateFrame("Frame", "CharacterFrame", UIParent)
CharacterFrame:Hide()
for i, t in ipairs({ "Character", "Pet", "Reputation", "Skills", "Honor" }) do
	CreateFrame("Button", "CharacterFrameTab" .. i, CharacterFrame):SetText(t)
end
CharacterFrameTab2:Hide()
local opened = {}
function ToggleWorldMap() opened.map = true end
function ShowMacroFrame() opened.macros = true end
AddonList = CreateFrame("Frame", "AddonList", UIParent)
AddonList:Hide()
db.showGame = true
local names = {}
for _, w in ipairs(L.GameWindows()) do names[#names + 1] = w.label end
check(table.concat(names, ", ") == "Character, Reputation, Skills, PvP, Spellbook, Talents, Professions, Quests, Map, Friends, "
	.. "Guild, Groups, Legacy, Macros, AddOns, Menu, Help",
	"every window this client has (no Currency tab, achievements or calendar here)", table.concat(names, ", "))
step("opening the menu", function() L.ToggleMenu("click") end)
local tiles = LaunchpadGameWindows
check(tiles and tiles:IsShown() and menu.side.gameHead:IsShown(), "shows the tiles under a GAME heading")
check(drivers[1] and drivers[1].f == tiles and drivers[1].cond == "[combat] combat; nocombat"
	and tiles._attrs["_onstate-combat"]:find("self:Hide%(%)"), "a secure state driver hides them in combat")
local function TileFor(label) for _, b in ipairs(tiles.tiles) do if b:IsShown() and b.label:GetText() == label then return b end end end
local char = TileFor("Character")
check(char and char._template == "SecureActionButtonTemplate" and char._attrs["*type1"] == "click"
	and char._attrs["*clickbutton1"] == CharacterMicroButton, "Character is a secure click on the game's Character button")
check(char._attrs.useOnKeyDown == false, "acting on the click's release")
local rep = TileFor("Reputation")
check(rep._attrs["*type1"] == "macro" and rep._attrs["*macrotext1"] == "/click CharacterMicroButton\n/click CharacterFrameTab3",
	"Reputation opens the character window, then its Reputation tab", rep._attrs["*macrotext1"])
CharacterFrame:Show()
CharacterFrame.selectedTab = 1
step("with the character window open on another tab", function() rep._scripts.PreClick(rep, "LeftButton") end)
check(rep._attrs["*macrotext1"] == "/click CharacterFrameTab3", "just switches tab", rep._attrs["*macrotext1"])
CharacterFrame.selectedTab = 3
step("and on Reputation already", function() rep._scripts.PreClick(rep, "LeftButton") end)
check(rep._attrs["*macrotext1"] == "/click CharacterMicroButton", "closes the window", rep._attrs["*macrotext1"])
CharacterFrame:Hide()
check(TileFor("PvP")._attrs["*macrotext1"]:find("CharacterFrameTab5"), "PvP is the Honor tab")
check(TileFor("Friends")._attrs["*clickbutton1"] == QuickJoinToastButton, "Friends clicks the game's social button")
local map = TileFor("Map")
check(map._attrs["*type1"] == nil, "Map is a plain call (the game has no map button to click)")
step("hovering Map", function() map._scripts.OnEnter(map) end)
check(table.concat(GameTooltip._lines, "|"):find("Map"), "names it")
step("clicking Map", function() map._scripts.PostClick(map, "LeftButton") end)
check(opened.map and not menu:IsShown() and not tiles:IsShown(), "opens the map, closes the menu and hides the tiles")
step("clicking Reputation", function()
	L.ToggleMenu("click")
	rep._scripts.PostClick(rep, "LeftButton")
end)
check(not menu:IsShown() and not opened.reputation, "closes the menu (the secure macro did the opening)")
local sideTop = -(4 + 22 + 5 * 50 + 4)
step("with talents and gear too", function() L.ToggleMenu("click") end)
check(menu.sideRows[1]._points[1] and menu.sideRows[1]._points[1][5] == sideTop, "their rows sit under the tiles",
	menu.sideRows[1]._points[1] and menu.sideRows[1]._points[1][5])
check(menu:GetHeight() == 42 + math.max(16 * 26, -sideTop - 4 + 6 * 26) + 6 + 46, "and the menu is as tall as both", menu:GetHeight())
L.HideMenu()
EUI_SpellbookRoute = CreateFrame("Button", "EUI_SpellbookRoute", UIParent)
step("with EllesmereUI's classic spellbook route", function() L.ToggleMenu("click") end)
check(TileFor("Spellbook")._attrs["*clickbutton1"] == EUI_SpellbookRoute, "Spellbook clicks it instead")
L.HideMenu()
db.hideGame.skills = true
step("Skills turned off in the settings", function() L.ToggleMenu("click") end)
check(not TileFor("Skills") and TileFor("PvP"), "has no tile")
L.HideMenu()
db.hideGame.skills = nil
M.state.combat = true
step("opening the menu in combat", function() L.ToggleMenu("click") end)
check(not tiles:IsShown() and menu.side.combatNote:IsShown(), "no tiles (they can't be shown in combat), a note instead")
M.state.combat = false
step("the fight ending", function() fire("PLAYER_REGEN_ENABLED") end)
check(tiles:IsShown() and not menu.side.combatNote:IsShown(), "brings the tiles back")
step("a fight starting with the menu open", function()
	M.state.combat = true
	tiles:Hide() -- what the state driver does
	fire("PLAYER_REGEN_DISABLED")
end)
check(menu.side.combatNote:IsShown(), "shows the note")
M.state.combat = false
fire("PLAYER_REGEN_ENABLED")
L.HideMenu()

log("-- typing a game window's name")
step("opening with the key and typing 'rep'", function()
	L.ToggleMenu("key")
	advance(0.05)
	Type("rep")
end)
check(Slots() == "#GAME, Reputation", "finds the Reputation window", Slots())
check(menu.search.text:GetText() == "rep" and menu.search.caret:IsShown(), "the box shows what's typed, with a caret")
local over = LaunchpadWindowResult1
check(over and over:IsShown() and over._template == "SecureActionButtonTemplate" and over._attrs["*type1"] == "macro"
	and over._attrs["*macrotext1"]:find("CharacterFrameTab3"), "a secure button lies over the result for the mouse")
step("Enter", function() Key("ENTER") end)
local proxy = LaunchpadKeyProxy
check(overrides.ENTER and overrides.ENTER.name == "LaunchpadKeyProxy" and overrides.ENTER.owner == LaunchpadGameWindows,
	"binds Enter to the secure key proxy for this press")
check(proxy._attrs["*type1"] == "macro" and proxy._attrs["*macrotext1"] == "/click CharacterMicroButton\n/click CharacterFrameTab3",
	"pointed at the Reputation tab", proxy._attrs["*macrotext1"])
check(menu._propagate == true, "and passes the key on, so the game clicks it")
step("the game clicking the proxy", function() proxy._scripts.PostClick(proxy, "LeftButton", true) end)
check(not overrides.ENTER and not menu:IsShown(), "lets go of Enter and closes the menu")
check(menu._propagate == false, "keys stop passing on")
step("typing 'quest'", function()
	L.ToggleMenu("key")
	advance(0.05)
	Type("quest")
end)
check(Slots() == "#GAME, Quests, #ADDONS, Questie", "finds the window and the addon", Slots())
check(menu.slots[2].sel:IsShown(), "the game window is picked (its name starts with what's typed)")
step("Enter", function() Key("ENTER") end)
check(proxy._attrs["*type1"] == "click" and proxy._attrs["*clickbutton1"] == QuestLogMicroButton, "clicks the quest log button")
proxy._scripts.PostClick(proxy, "LeftButton", true)
step("typing 'questie', Enter", function()
	L.ToggleMenu("key")
	advance(0.05)
	Type("questie")
	Key("ENTER")
end)
check(clicks[#clicks].name == "Questie" and not overrides.ENTER, "an addon still opens straight away")
step("typing 'wor', Enter", function()
	opened.map = nil
	L.ToggleMenu("key")
	advance(0.05)
	Type("wor")
	Key("ENTER")
end)
check(opened.map and not menu:IsShown() and not overrides.ENTER, "the map (a plain call) opens straight away, found by 'world'")
step("Backspace", function()
	L.ToggleMenu("key")
	advance(0.05)
	Type("rex")
	Key("BACKSPACE")
end)
check(menu.search.text:GetText() == "re", "deletes a character")
over = LaunchpadWindowResult1
step("hovering the result's secure button", function() over._scripts.OnEnter(over) end)
check(table.concat(GameTooltip._lines, "|"):find("Reputation"), "shows the row's tooltip")
over._scripts.OnLeave(over)
bindings.LAUNCHPAD_TOGGLE = "SHIFT-C"
step("pressing the menu's own key (Shift+C)", function()
	mods.shift = true
	Key("C")
	Type("C")
	mods.shift = false
end)
check(not menu:IsShown(), "closes the menu")
M.state.combat = true
step("searching 'rep' in combat", function()
	L.ToggleMenu("key")
	advance(0.05)
	Type("rep")
end)
check(Slots() == "#Nothing called \"rep\"", "leaves the game windows out", Slots())
M.state.combat = false
fire("PLAYER_REGEN_ENABLED")
check(Slots() == "#GAME, Reputation", "back once the fight ends", Slots())
L.HideMenu()
bindings.LAUNCHPAD_TOGGLE = nil

log("-- deep links")
-- the addons' slash commands (Questie's through AceConsole, as Ace names them)
local slashCalls = {}
SLASH_BAZAAR1, SLASH_BAZAAR2 = "/bazaar", "/baz"
SlashCmdList.BAZAAR = function(msg) slashCalls[#slashCalls + 1] = "bazaar " .. msg end
SLASH_FOJJICORE1, SLASH_FOJJICORE2 = "/fojjicore", "/fc"
SlashCmdList.FOJJICORE = function(msg) slashCalls[#slashCalls + 1] = "fc " .. msg end
SLASH_ACECONSOLE_QUESTIE1 = "/questie"
SlashCmdList.ACECONSOLE_QUESTIE = function(msg, box) slashCalls[#slashCalls + 1] = "questie " .. msg end
L.SlashMap(true)
local function LinkLabels(owner)
	local t = {}
	for _, l in ipairs(L.Links()) do if l.owner == owner then t[#t + 1] = l.label end end
	return table.concat(t, ", ")
end
check(LinkLabels("Bazaar") == "Your items, What sells, Crafting, Deals, Movers, Guild sellers, Settings",
	"Bazaar's views, its command being there", LinkLabels("Bazaar"))
check(LinkLabels("Questie") == "My Journey, Tracker, Settings", "Questie's, through its Ace command")
check(LinkLabels("DropTracker") == "" and LinkLabels("FarmLog") == "", "none for addons whose command isn't there")
step("typing 'craft'", function()
	L.ToggleMenu("key")
	advance(0.05)
	Type("craft")
end)
check(Slots() == "#GAME, Professions, #LINKS, Crafting, Guild professions", "finds Bazaar's Crafting (and the Professions window, and FojjiCore's crafters)", Slots())
check(menu.slots[4].sel:IsShown(), "Crafting is picked: its name starts with what's typed")
check(menu.slots[4].note:GetText() == "Bazaar" and menu.slots[4].note:IsShown(), "named with its addon")
step("hovering it", function() menu.slots[4]._scripts.OnEnter(menu.slots[4]) end)
check(table.concat(GameTooltip._lines, "|"):find("/bazaar craft"), "its tooltip shows the command")
menu.slots[4]._scripts.OnLeave(menu.slots[4])
step("Enter", function() Key("ENTER") end)
check(slashCalls[#slashCalls] == "bazaar craft" and not menu:IsShown(), "runs /bazaar craft and closes the menu")
step("typing 'baz deals', Enter", function()
	L.ToggleMenu("key")
	advance(0.05)
	Type("baz deals")
	Key("ENTER")
end)
check(slashCalls[#slashCalls] == "bazaar deals", "several words narrow it down", slashCalls[#slashCalls])
step("typing 'codex', Enter", function()
	L.ToggleMenu("key")
	advance(0.05)
	Type("codex")
	Key("ENTER")
end)
check(slashCalls[#slashCalls] == "fc codex", "FojjiCore's Codex")

log("-- jump lists")
step("opening the menu", function() L.ToggleMenu("click") end)
local bazRow = Slot("Bazaar")
check(bazRow.jump:IsShown() and not Slot("Extra1").jump:IsShown(), "addons with links have an arrow; others don't")
step("hovering Bazaar's arrow", function() bazRow.jump._scripts.OnEnter(bazRow.jump) end)
local jl = LaunchpadJumpList
local function JumpLabels()
	local t = {}
	for _, r in ipairs(jl.rows) do if r:IsShown() then t[#t + 1] = r.text:GetText() end end
	return table.concat(t, ", ")
end
check(jl:IsShown() and jl.head:GetText() == "BAZAAR" and JumpLabels() == "Your items, What sells, Crafting, Deals, Movers, Guild sellers, Settings",
	"opens its jump list", JumpLabels())
check(jl:GetFrameStrata() == "FULLSCREEN_DIALOG", "above the game windows' tiles")
step("clicking Movers", function() jl.rows[5]._scripts.OnClick(jl.rows[5], "LeftButton") end)
check(slashCalls[#slashCalls] == "bazaar movers" and not menu:IsShown() and not jl:IsShown(), "runs it and closes everything")
step("the mouse wandering off", function()
	L.ToggleMenu("click")
	Slot("Bazaar").jump._scripts.OnEnter(Slot("Bazaar").jump)
	jl._scripts.OnUpdate(jl, 0.5)
end)
check(not jl:IsShown(), "closes the jump list")
step("typing 'baz' and Right", function()
	L.HideMenu()
	L.ToggleMenu("key")
	advance(0.05)
	Type("baz")
	Key("RIGHT")
end)
check(jl:IsShown() and jl.rows[1].sel:IsShown(), "opens the jump list from the keyboard, its first link picked")
step("Down, Enter", function()
	Key("DOWN")
	Key("ENTER")
end)
check(slashCalls[#slashCalls] == "bazaar market" and not menu:IsShown(), "runs What sells")
step("Right, then Left", function()
	L.ToggleMenu("key")
	advance(0.05)
	Type("baz")
	Key("RIGHT")
	Key("LEFT")
end)
check(not jl:IsShown() and menu:IsShown(), "Left closes the jump list, not the menu")
L.HideMenu()

log("-- your own links, and other addons'")
M.chat = {}
step("adding 'Auction shopping = /tsm shop'", function() L.AddCustomLink("Auction shopping = /tsm shop") end)
check(db.links[1] and db.links[1].command == "/tsm shop" and chat("no such command yet"), "is kept, waiting for the command")
check(LinkLabels(nil) == "", "and doesn't show without it")
SLASH_TSMX1 = "/tsm"
SlashCmdList.TSMX = function(msg) slashCalls[#slashCalls + 1] = "tsm " .. msg end
fire("ADDON_LOADED", "TradeSkillMaster") -- the commands are read again after an addon loads
step("typing 'shop', Enter, once /tsm exists", function()
	L.ToggleMenu("key")
	advance(0.05)
	Type("shop")
end)
check(Slots() == "#LINKS, Auction shopping" and menu.slots[2].note:GetText() == "Your link", "finds it as your link", Slots())
step("Enter", function() Key("ENTER") end)
check(slashCalls[#slashCalls] == "tsm shop", "runs it")
step("a link without a name", function() L.AddCustomLink("/tsm") end)
check(#db.links == 1 and chat("a link is a name and a command"), "is refused with an example")
step("another addon adding links", function()
	L.AddLinks("Questie", { { label = "Quest search", command = "/questie search", words = "find" } })
end)
check(LinkLabels("Questie") == "My Journey, Tracker, Settings, Quest search", "joins its jump list")
M.chat = {}
step("/launchpad debug", function() SlashCmdList.LAUNCHPAD("debug") end)
check(chat("links: Bazaar 7, .*Questie 4.*yours 1"), "counts the links", table.concat(M.chat, " / "))

log("-- editing the search")
local sb = menu.search
local function Text() return sb.text:GetText() end
step("typing 'craftsman'", function()
	L.ToggleMenu("key")
	advance(0.05)
	Type("craftsman")
end)
step("Ctrl+A", function()
	mods.ctrl = true
	Key("A")
	Type("a") -- in case the game sends the character too
	mods.ctrl = false
end)
check(Text() == "craftsman" and sb.selection:IsShown() and not sb.caret:IsShown(), "selects it all, typing nothing")
step("Backspace", function() Key("BACKSPACE") end)
check(Text() == "" and not sb.selection:IsShown() and sb.caret:IsShown(), "clears the selection")
step("selecting 'deals' and typing over it", function()
	Type("deals")
	mods.ctrl = true
	Key("A")
	mods.ctrl = false
	Type("m")
end)
check(Text() == "m", "replaces it", Text())
step("Delete with nothing selected", function()
	Type("overs")
	Key("DELETE")
end)
check(Text() == "movers", "leaves the text alone", Text())
step("a double-click on the box, then Delete", function()
	sb._scripts.OnDoubleClick(sb)
	check(sb.selection:IsShown(), "selects it all")
	Key("DELETE")
end)
check(Text() == "", "clears it")
step("Ctrl+A then Left", function()
	Type("abc")
	mods.ctrl = true
	Key("A")
	mods.ctrl = false
	Key("LEFT")
end)
check(Text() == "abc" and not sb.selection:IsShown(), "drops the selection, keeps the text")
step("Ctrl+Backspace", function()
	Key("ESCAPE")
	Type("baz deals")
	mods.ctrl = true
	Key("BACKSPACE")
	mods.ctrl = false
end)
check(Text() == "baz ", "deletes the last word (keeping the space, for the next one)", Text())
local function Tick(n)
	for _ = 1, n do
		advance(0.05)
		sb._scripts.OnUpdate(sb, 0.05)
	end
end
step("holding Backspace", function()
	Key("ESCAPE")
	Type("craftsman")
	Key("BACKSPACE")
	Tick(8)
end)
check(Text() == "craftsma", "one character at first", Text())
step("past the repeat delay", function() Tick(6) end)
local afterRepeat = Text()
check(#afterRepeat <= 5 and #afterRepeat >= 2, "it keeps deleting", afterRepeat)
step("letting go", function()
	menu._scripts.OnKeyUp(menu, "BACKSPACE")
	Tick(10)
end)
check(Text() == afterRepeat, "it stops", Text())
step("holding Down", function()
	Key("ESCAPE")
	Key("DOWN")
	Tick(12)
	menu._scripts.OnKeyUp(menu, "DOWN")
end)
local picked = 0
for i, s in ipairs(menu.slots) do if s.sel:IsShown() then picked = i end end
check(picked > 3, "moves down the list while held", picked)
L.HideMenu()

log("-- searching ItemTree")
-- ItemTree's own search and open, as Launchpad calls them (ItemTree.UI.Frame), and its art (ItemTree.Assets)
local itCalls, itOpened, itIcons, itApplied, itRequested = {}, {}, {}, {}, 0
local itReady = true
local IT_ROWS = {
	linen = {
		{ id = 2589, key = "item:2589", name = "Linen Cloth", quality = 1, idText = "2589", group = "item" },
		{ id = 2996, key = "item:2996", name = "Bolt of Linen Cloth", quality = 1, idText = "2996", group = "item" },
		{ key = "quest:123", kind = "quest", name = "Linen Requests", idText = "Quest, Westfall", asset = "QUEST_AVAILABLE", group = "quest" },
		{ kind = "more", more = "item", count = 5 },
	},
	defias = {
		{ key = "npc:6866", name = "Defias Bodyguard", idText = "Humanoid, 18 to 19", creature = true, asset = "CREATURE_HUMANOID" },
		{ key = "quest:155", kind = "quest", name = "The Defias Brotherhood", idText = "Quest", asset = "QUEST_AVAILABLE" },
	},
}
ItemTree = {
	UI = { Frame = {
		SearchAll = function(text, limit, everything)
			itCalls[#itCalls + 1] = { text = text, limit = limit, everything = everything }
			if text == "boom" then error("ItemTree blew up") end
			return { text = text }
		end,
		SearchModel = function(results) return IT_ROWS[results.text] or {} end,
		OpenPicked = function(key, opts) itOpened[#itOpened + 1] = { key = key, opts = opts } end,
	} },
	Assets = {
		ItemIcon = function(id) itIcons[#itIcons + 1] = id; return 132889 end,
		Apply = function(tex, key) itApplied[#itApplied + 1] = key; return true end,
	},
}
ItemTreeAPI = { IsReady = function() return itReady end, RequestData = function() itRequested = itRequested + 1 end }
ITEM_QUALITY_COLORS = { [1] = { hex = "|cffffffff" } }
function GameTooltip:SetItemByID(id) self._lines[#self._lines + 1] = "<item " .. id .. ">" end
local function Search(text)
	L.ToggleMenu("key")
	advance(0.05)
	Type(text)
end
step("typing 'linen'", function() Search("linen") end)
check(#itCalls == 0 and Slots() == "#Searching...", "asks ItemTree a moment after the typing stops", Slots())
advance(0.2)
check(#itCalls == 1 and itCalls[1].text == "linen" and itCalls[1].everything == true,
	"once, for the whole word, searching everything", #itCalls)
check(Slots() == "#ITEMS, |cffffffffLinen Cloth|r, |cffffffffBolt of Linen Cloth|r, #QUESTS, Linen Requests",
	"lists ItemTree's results (its '+5 more' row left out), items in their quality colour", Slots())
check(menu.slots[2].note:GetText() == "Item" and menu.slots[5].note:GetText() == "Quest, Westfall", "under headings of their kind, saying what each is")
check(itIcons[1] == 2589 and itApplied[1] == "QUEST_AVAILABLE", "with ItemTree's own icons")
check(menu.slots[2].sel:IsShown(), "Linen Cloth is picked")
step("hovering Linen Cloth", function() menu.slots[2]._scripts.OnEnter(menu.slots[2]) end)
check(table.concat(GameTooltip._lines, "|"):find("<item 2589>") and table.concat(GameTooltip._lines, "|"):find("open it in ItemTree"),
	"shows the item's own tooltip", table.concat(GameTooltip._lines, "|"))
menu.slots[2]._scripts.OnLeave(menu.slots[2])
step("Enter", function() Key("ENTER") end)
check(itOpened[1] and itOpened[1].key == "item:2589" and itOpened[1].opts.restore == false and not menu:IsShown(),
	"opens it in ItemTree, as a pick from its own list")
step("typing 'defias' and clicking the quest", function()
	Search("defias")
	advance(0.2)
	Slot("The Defias Brotherhood")._scripts.OnClick(Slot("The Defias Brotherhood"), "LeftButton")
end)
check(itOpened[2] and itOpened[2].key == "quest:155", "opens the quest's page")
step("typing 'li'", function()
	local before = #itCalls
	Search("li")
	advance(0.2)
	check(#itCalls == before, "two letters don't ask ItemTree")
	L.HideMenu()
end)
step("the same text twice while the menu is open", function()
	local before = #itCalls
	Search("linen")
	advance(0.2)
	Key("BACKSPACE")
	Type("n")
	advance(0.2)
	check(#itCalls == before + 1, "asks once", #itCalls - before)
	L.HideMenu()
end)
step("ItemTree failing", function()
	Search("boom")
	advance(0.2)
end)
check(menu:IsShown() and Slots() == "#Nothing called \"boom\"", "costs nothing but its results", Slots())
L.HideMenu()
itReady = false
step("ItemTree's data not loaded yet", function()
	local before = #itCalls
	Search("linen")
	advance(0.2)
	check(#itCalls == before and itRequested == 1, "isn't asked; its data is asked for, once", itRequested)
	L.HideMenu()
	Search("linen")
	advance(0.2)
	check(itRequested == 1, "only once")
	L.HideMenu()
end)
itReady = true
db.providerOff.ItemTree = true
step("ItemTree's search turned off", function()
	local before = #itCalls
	Search("linen")
	advance(0.2)
	check(#itCalls == before, "isn't asked")
	L.HideMenu()
end)
db.providerOff.ItemTree = nil

log("-- settings window")
bindings.LAUNCHPAD_TOGGLE = "`"
step("right-clicking Launchpad's button", function()
	local b = DBI:GetMinimapButton("Launchpad")
	b.dataObject.OnClick(b, "RightButton")
end)
local panel = L.panel
check(panel and panel:IsShown(), "opens the settings window")
local function Entry(pred) for _, e in ipairs(panel.entries or {}) do if pred(e) then return e end end end
check(Entry(function(e) return e.label == "Key to open it" and tostring(e.value):find("`") end), "shows the key binding")
local row = Entry(function(e) return e.cells and e.cells[1]:find("TradeSkillMaster") end)
check(row and row.cells[1]:find("^|T"), "a table row per icon, with its icon")
step("clicking TradeSkillMaster's row", function() row.onClick(row, panel, "LeftButton") end)
check(db.keep["dbi:TradeSkillMaster"] and Shown("TradeSkillMaster"), "keeps its own minimap button")
row = Entry(function(e) return e.cells and e.cells[1]:find("TradeSkillMaster") end)
check(row.cells[3]:find("kept"), "and says so", row.cells[3])
step("right-clicking it", function() row.onClick(row, panel, "RightButton") end)
check(L.IsPinned(E("TradeSkillMaster")), "pins it")
local toggle = Entry(function(e) return e.label == "Hide the other minimap buttons" end)
check(toggle and toggle.toggle == true, "the hide switch")
local link = Entry(function(e) return e.label == "Secondary (Discipline) wears" end)
check(link and link.choice == "Healing" and table.concat(link.options, ",") == "Nothing,Healing,Tank",
	"each talent group's gear set", link and link.choice)
step("choosing Nothing", function() link.onChange("Nothing") end)
check(cdb.gearFor[2] == nil, "unlinks it")
step("choosing Tank for the Primary talents", function()
	Entry(function(e) return e.label == "Primary (Shadow) wears" end).onChange("Tank")
end)
check(cdb.gearFor[1] == "Tank", "links it")
M.chat = {}
step("a new set from what you're wearing", function()
	panel:Refresh()
	Entry(function(e) return e.input ~= nil end).onEnter("Fishing")
end)
check(sets[3] and sets[3].name == "Fishing" and chat("saved what you're wearing as Fishing"), "makes it")
step("the same name again", function() Entry(function(e) return e.input ~= nil end).onEnter("fishing") end)
check(chat("already a gear set called fishing") and not sets[4], "is refused")
panel:Refresh()
local pick = Entry(function(e) return e.label == "Gear set" end)
check(pick and pick.choice == "Fishing", "the set to change (the first, A-Z)", pick and pick.choice)
step("picking Tank", function() pick.onChange("Tank") end)
panel:Refresh()
local save = Entry(function(e) return e.label and e.label:find("Save what you're wearing") end)
local del = Entry(function(e) return e.label and e.label:find("Delete it") end)
check(save and save.confirm and del and del.confirm, "updating and deleting need a second click")
step("saving into Tank", function() save.onClick() end)
check(sets[2].saved, "updates it")
step("deleting Tank", function() del.onClick() end)
check(not sets[2] and cdb.gearFor[1] == nil, "deletes it, and the talents that wore it wear nothing now")
panel:Hide()

log("-- slash commands")
M.chat = {}
step("/launchpad unpin questie", function() SlashCmdList.LAUNCHPAD("unpin questie") end)
check(not L.IsPinned(E("Questie")) and chat("Questie unpinned"), "unpins it")
step("/launchpad keep fojji", function() SlashCmdList.LAUNCHPAD("keep fojji") end)
check(db.keep["dbi:FojjiCore"] and Shown("FojjiCore"), "keeps FojjiCore's button (found by part of its name)")
step("/launchpad tradeskill", function() SlashCmdList.LAUNCHPAD("tradeskill") end)
check(clicks[#clicks].name == "TradeSkillMaster" and clicks[#clicks].button == "LeftButton", "opens an addon by name")
step("/launchpad debug", function() SlashCmdList.LAUNCHPAD("debug") end)
check(chat("EllesmereUI Minimap yes") and chat("FarmLog  %[frame FarmLog_MinimapButton%]  button hidden, hidden by Launchpad"),
	"debug lists what it found", M.chat[#M.chat])
step("/launchpad help", function() SlashCmdList.LAUNCHPAD("help") end)
step("/launchpad", function() SlashCmdList.LAUNCHPAD("") end)
check(menu:IsShown(), "opens the menu")
step("Reload in the footer", function() menu.foot.reload._scripts.OnClick(menu.foot.reload) end)
check(M.reloaded, "reloads the interface")

log(M.failures == 0 and "ALL PASSED" or (M.failures .. " FAILED"))
M.close()
