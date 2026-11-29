-- Launchpad under the mock: python tools/test/run.py <folder holding lupa>
dofile(TEST_DIR .. "/mock.lua")
dofile(TEST_DIR .. "/env.lua")

local function section(name) Say("== " .. name) end

-- Bazaar's button exists before Launchpad loads, and its command is known
Launcher("Bazaar")
local bazaarCalls = {}
SLASH_BAZAAR1, SLASH_BAZAAR2 = "/bazaar", "/baz"
SlashCmdList.BAZAAR = function(msg) bazaarCalls[#bazaarCalls + 1] = msg end

-- an account that linked a gear set to the Secondary talents before links were per character
LaunchpadDB = { gearFor = { [2] = "Healing" } }
LaunchpadCharDB = nil
-- F already moves you forward
BINDINGS.F = "MOVEFORWARD"
BINDING_NAME_MOVEFORWARD = "Move Forward"

LoadAddon(ADDON_DIR, "Launchpad", { "Launchpad.lua", "Menu.lua", "Setup.lua" })
local L = Launchpad
FireEvent("ADDON_LOADED", "Launchpad")
FireEvent("PLAYER_LOGIN")
FireEvent("PLAYER_ENTERING_WORLD", true, false)
FlushTimers()
local db, cdb = LaunchpadDB, LaunchpadCharDB
check(L and db and cdb, "loads and makes both saved tables")

section("first run: pick the key in the setup window")
local setup = LaunchpadSetup
check(setup and setup:IsShown(), "with no key set, the setup window opens by itself")
check(setup.keyBox.text:GetText() == "Click here, then press a key", "asking for a key", setup.keyBox.text:GetText())
check(setup.searchText:IsShown() and setup.searchText:GetText():find("install ItemTree"), "and saying ItemTree is missing")
local function ClickBox(button) setup.keyBox._scripts.OnClick(setup.keyBox, button or "LeftButton") end
local function Press(key) setup._scripts.OnKeyDown(setup, key) end
Press("F6")
check(not BINDINGS.F6, "a key pressed before clicking the box does nothing")
ClickBox()
check(L.SetupCapturing() and setup.keyBox.text:GetText() == "Press a key...", "clicking the box listens for a key")
Press("LSHIFT")
check(L.SetupCapturing(), "Shift on its own isn't a key")
Press("F")
check(BINDINGS.F == "MOVEFORWARD" and setup.status:GetText():find("F is used for Move Forward"),
    "a key something else uses isn't taken on the first press", setup.status:GetText())
Press("F6")
check(BINDINGS.F6 == "LAUNCHPAD_TOGGLE" and BINDINGS.F == "MOVEFORWARD" and SAVED_BINDINGS == 1,
    "a free key is bound and saved")
check(not L.SetupCapturing() and setup.keyBox.text:GetText() == "F6" and setup.status:GetText():find("F6 opens the menu"),
    "and the window says so", setup.status:GetText())
ClickBox()
Press("F")
Press("F")
check(BINDINGS.F == "LAUNCHPAD_TOGGLE" and BINDINGS.F6 == nil, "the second press of a used key takes it, and the old key is let go")
ClickBox()
MODS.shift = true
ClickBox("Button4")
MODS.shift = false
check(BINDINGS["SHIFT-BUTTON4"] == "LAUNCHPAD_TOGGLE" and BINDINGS.F == nil, "a mouse button with Shift held works too")
ClickBox()
Press("ESCAPE")
check(not L.SetupCapturing() and BINDINGS["SHIFT-BUTTON4"] == "LAUNCHPAD_TOGGLE", "Escape stops listening and changes nothing")
COMBAT = true
ClickBox()
check(not L.SetupCapturing() and setup.status:GetText():find("combat"), "in combat it says keys can't change")
COMBAT = false
ClickBox()
Press("LMETA")
check(db.winKey == true and not L.SetupCapturing() and setup.winRow.state:GetText() == "on",
    "the Windows key, if the game reports it, turns on Launchpad's own listener")
setup.winRow._scripts.OnClick(setup.winRow)
check(db.winKey == false and setup.winRow.state:GetText() == "off", "the switch turns it off again")
setup.clear._scripts.OnClick(setup.clear)
check(#L.BoundKeys() == 0 and setup.keyBox.text:GetText() == "Click here, then press a key", "Remove the key unbinds it")
setup.done._scripts.OnClick(setup.done)
check(not setup:IsShown() and db.welcomed == true, "Done closes it, for good")
FireEvent("PLAYER_ENTERING_WORLD", false, true)
FlushTimers()
check(not setup:IsShown(), "it doesn't open by itself again")
SlashCmdList.LAUNCHPAD("key")
check(setup:IsShown(), "/launchpad key opens it")
setup:Hide()

section("links: slash commands the game won't list")
local n = 0
for _ in pairs(SlashCmdList) do n = n + 1 end
check(n == 0, "the mock's SlashCmdList can't be walked, like the game's", n)
local function LinkLabels(owner)
    local t = {}
    for _, l in ipairs(L.Links()) do if l.owner == owner then t[#t + 1] = l.label end end
    return table.concat(t, ", ")
end
check(LinkLabels("Bazaar") == "Your items, What sells, Crafting, Deals, Movers, Guild sellers, Settings",
    "Bazaar's links are found through its SLASH_ globals", LinkLabels("Bazaar"))
check(LinkLabels("Launchpad") == "Settings", "and Launchpad's own")
check(LinkLabels("FojjiCore") == "", "none for an addon whose command isn't there")
local craft
for _, l in ipairs(L.Links()) do if l.owner == "Bazaar" and l.label == "Crafting" then craft = l end end
check(craft and L.RunLink(craft) and bazaarCalls[1] == "craft", "a link runs its command's handler", bazaarCalls[1])
-- a command added later, by an addon that loads on demand
SLASH_TSMX1 = "/tsm"
local tsmCalls = {}
SlashCmdList.TSMX = function(msg) tsmCalls[#tsmCalls + 1] = msg end
L.AddCustomLink("Shop = /tsm shop")
check(not printed("no such command yet"), "a new link finds a command added since the last look")
SLASH_LATE1 = "/late"
SlashCmdList.LATE = function() end
db.links[#db.links + 1] = { label = "Late", command = "/late" }
check(LinkLabels(nil) == "Shop", "a command nobody has announced isn't looked for", LinkLabels(nil))
FireEvent("ADDON_LOADED", "LateAddon")
L.ToggleMenu("click")
check(LinkLabels(nil) == "Shop, Late", "until an addon loads: the menu reads the commands again", LinkLabels(nil))
L.HideMenu()

section("jump list: a click outside the menu's rectangle")
L.ToggleMenu("click")
local menu = LaunchpadMenu
local function Slot(label)
    for _, s in ipairs(menu.slots) do
        if s:IsShown() and s.text:IsShown() and s.text:GetText() == label then return s end
    end
end
local row = Slot("Bazaar")
check(row and row.jump:IsShown(), "Bazaar's row has a jump list arrow")
row.jump._scripts.OnEnter(row.jump)
local jump = LaunchpadJumpList
check(jump and jump:IsShown(), "which opens its jump list")
jump._over = true
FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
check(menu:IsShown() and jump:IsShown(), "a mouse press on the jump list, outside the menu, keeps both open")
jump.rows[3]._scripts.OnClick(jump.rows[3], "LeftButton")
check(bazaarCalls[#bazaarCalls] == "craft" and not menu:IsShown(), "so the click runs the link", bazaarCalls[#bazaarCalls])
L.ToggleMenu("click")
jump._over = false
FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
check(not menu:IsShown(), "a press anywhere else still closes the menu")

section("minimap buttons: in step with the addons' own settings")
local bazaar = DBI:GetMinimapButton("Bazaar")
check(not bazaar:IsShown() and L.HidesButton("Bazaar"), "Bazaar's button is hidden, and Launchpad says so")
DBI:Show("Bazaar")
check(not bazaar:IsShown(), "its addon redrawing the button doesn't bring it back")
bazaar.db.hide = true
DBI:Hide("Bazaar")
bazaar.db.hide = false
DBI:Show("Bazaar")
check(bazaar:IsShown() and db.keep["dbi:Bazaar"] and not L.HidesButton("Bazaar"),
    "turning it off and on in its own settings keeps it on the minimap")
local questieSV = Launcher("Questie", true)
local questie = DBI:GetMinimapButton("Questie")
check(not questie:IsShown(), "a button its addon hides stays hidden")
questieSV.hide = false
DBI:Show("Questie")
check(questie:IsShown() and db.keep["dbi:Questie"], "turning that one on (a hub's switch) shows and keeps it")
L.KeepButton("Questie", false)
check(not questie:IsShown() and L.HidesButton("Questie"), "KeepButton(name, false) collects it again")
L.KeepButton("Questie", true)
check(questie:IsShown() and not L.HidesButton("Questie"), "KeepButton(name, true) puts it back")
check(DBI:GetMinimapButton("Launchpad"):IsShown() and not L.HidesButton("Launchpad"), "Launchpad's own button is never hidden")

section("talent gear links: this character's")
check(cdb.gearFor[2] == "Healing", "the account's old links are copied to the character")
cdb.gearFor[1] = "Tank"
check(db.gearFor[1] == nil, "a new link is saved for this character only")
SETS[1] = { name = "Healing gear" }
ACTIVE_GROUP = 2
FireEvent("ACTIVE_TALENT_GROUP_CHANGED", 2, 1)
check(#USED == 0, "a linked set that's gone doesn't put on one with a similar name", USED[1])
SETS[2] = { name = "Healing" }
ACTIVE_GROUP = 1
FireEvent("ACTIVE_TALENT_GROUP_CHANGED", 1, 2)
ACTIVE_GROUP = 2
FireEvent("ACTIVE_TALENT_GROUP_CHANGED", 2, 1)
check(USED[#USED] == "Healing", "switching talents puts on the set linked to them", USED[#USED])
L.panel:Toggle()
local wears
for _, e in ipairs(L.panel.entries) do if e.label and e.label:find("^Secondary") then wears = e end end
check(wears and wears.choice == "Healing", "the settings window shows this character's link", wears and wears.choice)
L.panel:Hide()

section("search: what's missing, and results by kind")
local function Results()
    local t = {}
    for _, it in ipairs((L.MenuItems())) do
        if it.header then
            t[#t + 1] = "#" .. it.header .. (it.count and (" [" .. it.count .. "]") or "")
        else
            local x = it.entry or it.action or it.window
            t[#t + 1] = x.label .. ((it.action and x.note) and (" (" .. x.note .. ")") or "")
        end
    end
    return table.concat(t, ", ")
end
local function Search(text)
    L.HideMenu()
    L.ToggleMenu("click")
    L.StartTyping()
    L.SetQuery(text)
    FlushTimers()
end
Search("linen")
check(Results() == "#Nothing called \"linen\", #Install ItemTree to search items, NPCs and quests",
    "without ItemTree the results end by saying so", Results())
Search("li")
check(not Results():find("ItemTree"), "not before three letters", Results())

-- ItemTree, as Launchpad calls it: rows by kind, "+N more" rows, and a quick look at an item's class
local asked, opened = {}, nil
local CLASS = { [2589] = 7, [2996] = 7, [6270] = 9, [4306] = 12 }
ItemTree = {
    UI = { Frame = {
        SearchAll = function(text, limit, everything, more)
            asked[#asked + 1] = { text = text, everything = everything, more = more }
            return { text = text, more = more }
        end,
        SearchModel = function(res)
            if res.text ~= "linen" then return {} end
            local rows = {
                { id = 2589, key = "item:2589", name = "Linen Cloth", quality = 1, group = "item" },
                { id = 6270, key = "item:6270", name = "Pattern: Blue Linen Vest", quality = 2, group = "item" },
                { id = 2996, key = "item:2996", name = "Bolt of Linen Cloth", quality = 1, group = "item" },
                { id = 4306, key = "item:4306", name = "Linen Parcel", quality = 1, group = "item", questItem = true },
                { more = "item", moreCount = 5, group = "item", name = "+5 more items", asset = "ICON_ZOOMIN" },
                { key = "npc:1", creature = true, name = "Linen Thief", idText = "Humanoid, 8 to 9", group = "creature" },
            }
            if res.more and res.more.creature then
                rows[#rows + 1] = { key = "npc:2", creature = true, name = "Linen Bandit", idText = "Humanoid, 10", group = "creature" }
                rows[#rows + 1] = { more = "creature", moreCount = 3, group = "creature", name = "+3 more creatures" }
            else
                rows[#rows + 1] = { more = "creature", moreCount = 23, group = "creature", name = "+23 more creatures" }
            end
            rows[#rows + 1] = { key = "quest:9", kind = "quest", name = "Linen Requests", idText = "Quest, Westfall", group = "quest" }
            rows[#rows + 1] = { hint = true, name = "Try t: for trainers", group = "hint" }
            return rows
        end,
        OpenPicked = function(key) opened = key end,
    } },
    Data = { ItemGlance = function(_, id) return { id = id, class = CLASS[id] } end },
}
Search("linen")
check(Results() == "#ITEMS [3 of 8], Linen Cloth (Trade goods), Bolt of Linen Cloth (Trade goods), Linen Parcel (Quest item), "
    .. "+5 more items, #RECIPES [1], Pattern: Blue Linen Vest (Recipe), #NPCS [1 of 24], Linen Thief (Humanoid, 8 to 9), "
    .. "+23 more creatures, #QUESTS [1], Linen Requests (Quest, Westfall)",
    "ItemTree's results come under a heading per kind, recipes apart from items, each with its count", Results())
check(asked[#asked].everything == true and asked[#asked].more == nil, "asked once, for everything")
local function Slot(label)
    for _, s in ipairs(LaunchpadMenu.slots) do
        if s:IsShown() and s.text:IsShown() and s.text:GetText() == label then return s end
    end
end
local head
for _, s in ipairs(LaunchpadMenu.slots) do
    if s:IsShown() and s.head:IsShown() and s.head:GetText() == "RECIPES" then head = s end
end
check(head and head.count:IsShown() and head.count:GetText() == "1" and head.rule:IsShown(), "a heading row shows its count and a line")
local moreRow = Slot("+23 more creatures")
moreRow._scripts.OnClick(moreRow, "LeftButton")
check(LaunchpadMenu:IsShown() and asked[#asked].more and asked[#asked].more.creature == 20, "a +N more row asks ItemTree for 20 more of that kind")
check(Results():find("#NPCS %[2 of 5%], Linen Thief %(Humanoid, 8 to 9%), Linen Bandit %(Humanoid, 10%), %+3 more creatures"),
    "and the menu stays open on the longer list", Results())
check(opened == nil, "without opening anything")
local cloth = Slot("|cffffffffLinen Cloth|r") or Slot("Linen Cloth")
cloth._scripts.OnClick(cloth, "LeftButton")
check(opened == "item:2589" and not LaunchpadMenu:IsShown(), "a result opens in ItemTree and closes the menu", opened)
Search("bazaar")
check(Results():find("^#LINKS %[7%]") and Results():find("#ADDONS %[1%], Bazaar$"), "Launchpad's own kinds are counted the same way", Results())
L.HideMenu()

Say(FAILS == 0 and "ALL PASSED" or (FAILS .. " FAILED"))
