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
-- the game's one door for shift-clicked links, and the split-stack box
ChatFrameUtil = { InsertLink = function() return false end }
StackSplitFrame = NewObj("Frame", "StackSplitFrame", UIParent)
StackSplitFrame._shown = false

LaunchpadDB = { gearFor = { [2] = "Healing" } }
LaunchpadCharDB = nil
-- F already moves you forward
BINDINGS.F = "MOVEFORWARD"
BINDING_NAME_MOVEFORWARD = "Move Forward"

LoadAddon(ADDON_DIR, "Launchpad", { "Launchpad.lua", "Menu.lua", "Setup.lua", "SettingsSearch.lua" })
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
            if not res.text:find("linen", 1, true) then return {} end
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

section("search: settings from the game, Ace3 addons and EllesmereUI")
-- the game's Settings window: a page the game lays out, a subpage, and an addon's own canvas
local openedTo
local function Category(id, name, set, inits, subs)
    return {
        GetID = function() return id end, GetName = function() return name end,
        GetCategorySet = function() return set end, GetSubcategories = function() return subs or {} end,
        layout = inits and {
            IsVerticalLayout = function() return true end,
            EnumerateInitializers = function() return ipairs(inits) end,
        } or { IsVerticalLayout = function() return false end },
    }
end
local function Init(name, tip, tags, shown)
    return { GetName = function() return name end, GetTooltip = function() return tip end, searchTags = tags,
        ShouldShow = function() return shown ~= false end }
end
Settings.CategorySet = { Game = 1, AddOns = 2 }
Settings.OpenToCategory = function(id, scrollTo) openedTo = tostring(id) .. ":" .. tostring(scrollTo) end
local advanced = Category(7, "Advanced", 1, {
    Init("Enable Swing Timer", "Shows a bar for your next weapon swing.", { "SWING", "TIMER" }),
    Init("Hidden Swing Thing", nil, nil, false),
    Init("Raid Frames", "Nothing to do with it."),
})
local combat = Category(3, "Combat", 1, { Init("Auto Self Cast", "Casts on you.") }, { advanced })
local wim = Category(40, "WIM", 2, { Init("Swing the window open on a whisper", "Pops the window.") })
local canvas = Category(41, "SwingThing", 2)
rawset(SettingsPanel, "GetAllCategories", function() return { combat, wim, canvas } end)
rawset(SettingsPanel, "GetLayout", function(_, cat) return cat.layout end)
-- an Ace3 addon: a tree with a page, an inline group, a hidden option and names that are functions
local aceOpened, aceSelected
local attune = {
    type = "group", name = "|cff00ff00Attune|r", handler = { IsOff = function() return true end },
    args = {
        general = { type = "group", name = "General", args = {
            swing = { type = "toggle", name = "Show swing sound", desc = "Plays a sound on each swing." },
            secret = { type = "toggle", name = "Swing secret", hidden = "IsOff" },
            title = { type = "header", name = "Swing header" },
            box = { type = "group", inline = true, name = "Timers", args = {
                bar = { type = "range", name = function() return "Swing bar width" end },
            } },
        } },
        broken = { type = "toggle", name = function() error("boom") end },
    },
}
LIBS["AceConfigRegistry-3.0"] = {
    IterateOptionsTables = function() return pairs({ Attune = true }) end,
    GetOptionsTable = function(_, app) return app == "Attune" and attune or nil end,
}
LIBS["AceConfigDialog-3.0"] = {
    Open = function(_, app) aceOpened = app end,
    SelectGroup = function(_, app, ...) aceSelected = table.concat({ ... }, "/") end,
}
FireEvent("ADDON_LOADED", "Attune")
Search("swing")
check(Results() == "#GAME SETTINGS [1], Enable Swing Timer (Combat > Advanced), "
    .. "#ATTUNE SETTINGS [2], Swing bar width (General), Show swing sound (General), "
    .. "#WIM SETTINGS [1], Swing the window open on a whisper (WIM), "
    .. "#ADDON SETTINGS PAGES [1], SwingThing (Options > AddOns)",
    "settings that mention the word, under a heading per source: hidden ones and section titles left out", Results())
local function Pick(label)
    local s = Slot(label)
    s._scripts.OnClick(s, "LeftButton")
end
Pick("Enable Swing Timer")
check(openedTo == "7:Enable Swing Timer" and not LaunchpadMenu:IsShown(), "a game setting opens its page, scrolled to it", openedTo)
Search("swing")
Pick("Swing bar width")
check(aceOpened == "Attune" and aceSelected == "general", "an Ace3 option opens that addon's window on its page", aceSelected)
Search("swing")
Pick("SwingThing")
check(openedTo == "41:nil", "an addon's own page is found by its name and opened", openedTo)
COMBAT = true
openedTo = nil
Search("auto self")
Pick("Auto Self Cast")
check(openedTo == nil and printed("settings open out of combat"), "in combat the game's settings stay shut, with a line saying so")
COMBAT = false
Search("timer")
check(Results():find("#GAME SETTINGS %[1%], Enable Swing Timer") ~= nil, "a setting is found by its search tags too", Results())
-- lots of matches: a few shown, the rest behind a +N more row
local many = {}
for i = 1, 9 do many[i] = Init("Nameplate option " .. i) end
local plates = Category(8, "Nameplates", 1, many)
rawset(SettingsPanel, "GetAllCategories", function() return { combat, wim, canvas, plates } end)
FireEvent("ADDON_LOADED", "Whatever")
Search("nameplate")
check(Results():find("^#GAME SETTINGS %[6 of 10%], Nameplates %(Options%), Nameplate option 1 ") and Results():find("Nameplate option 5 %(Nameplates%), %+4 more$"),
    "six to a heading, the page itself first, then a +N more row", Results())
Pick("+4 more")
check(LaunchpadMenu:IsShown() and Results():find("#GAME SETTINGS %[10%]") and Results():find("Nameplate option 9"),
    "which lists the rest", Results())
-- EllesmereUI: the options it registers with its own search, as its pages are built
local euiNav, euiShown, euiBoxText
EllesmereUI = {
    _RegisterSearchEntry = function(label, labelLoc, tooltip, module, page, section)
        if not label or label == "" then return end
        -- ctx as EllesmereUI makes it: a run of lower-case search words, not something to show
        return { label = label, tooltip = tooltip, module = module, page = page, section = section,
            ctx = "resource bars swing timer layout row height bars weapon main hand off hand ranged" }
    end,
    GetModuleTitle = function(_, module) return module == "EllesmereUIResourceBars" and "Resource Bars" or nil end,
    NavigateToElementSettings = function(_, module, page, section, _, glow)
        euiNav = module .. "/" .. page .. "/" .. tostring(section) .. "/" .. tostring(glow)
    end,
    Show = function() euiShown = true end,
    _sidebarSearchBox = { SetText = function(_, t) euiBoxText = t end },
}
Search("swing")
check(Results():find("#ELLESMEREUI SETTINGS %[1%], Search EllesmereUI for \"swing\", #ATTUNE"),
    "with EllesmereUI loaded there's a row that hands the text to its own search", Results())
Pick("Search EllesmereUI for \"swing\"")
FlushTimers()
check(euiShown and euiBoxText == "swing", "which opens EllesmereUI and types it there", euiBoxText)
-- its pages being built (it calls its register function for each option)
EllesmereUI._RegisterSearchEntry("Enable Swing Timer", nil, "Shows the bars.", "EllesmereUIResourceBars", "Swing Timer", "LAYOUT")
EllesmereUI._RegisterSearchEntry("Row Height", nil, nil, "EllesmereUIResourceBars", "Swing Timer", "LAYOUT")
EllesmereUI._RegisterSearchEntry("", nil, nil, "EllesmereUIResourceBars", "Swing Timer", "LAYOUT")
Search("swing")
check(Results():find("#GAME SETTINGS %[1%], Enable Swing Timer %(Combat > Advanced%), #ELLESMEREUI SETTINGS %[3%], "
    .. "Enable Swing Timer %(Resource Bars > Swing Timer > Layout%), Row Height %(Resource Bars > Swing Timer > Layout%), Search EllesmereUI"),
    "options EllesmereUI has built are listed, right after the game's, with the page they're on", Results())
-- a long note never crowds the name out of the row or runs past it
check(LaunchpadMenu.slots[1]:GetWidth() > 200, "(the mock knows how wide a row is)", LaunchpadMenu.slots[1]:GetWidth())
for _, s in ipairs(LaunchpadMenu.slots) do
    if s:IsShown() and s.note:IsShown() then
        local room = s:GetWidth() - 73
        local name = math.min(#s.text:GetText() * 7, room)
        check(s.note:GetWidth() <= math.max(room - name, room * 0.4) + 0.5 and s.note:GetWidth() <= room,
            "the note beside " .. s.text:GetText() .. " leaves the name its room", s.note:GetWidth() .. " of " .. room)
    end
end
local euiRow
for _, s in ipairs(LaunchpadMenu.slots) do
    if s:IsShown() and s.text:IsShown() and s.text:GetText() == "Enable Swing Timer" and s.note:GetText():find("Resource Bars") then euiRow = s end
end
euiRow._scripts.OnClick(euiRow, "LeftButton")
check(euiNav == "EllesmereUIResourceBars/Swing Timer/LAYOUT/Enable Swing Timer", "and open EllesmereUI on that row", euiNav)
db.providerOff.Settings = true
Search("swing")
check(not Results():find("SETTINGS"), "the settings search can be switched off", Results())
db.providerOff.Settings = nil
L.HideMenu()
PRINTED = {}
SlashCmdList.LAUNCHPAD("debug")
check(printed("settings search: game %d+, addon pages %d+, Ace3 options 3, EllesmereUI 2 built so far"), "debug says how much it knows")

section("shift-click into the search")
local function Box() return LaunchpadMenu.search.text:GetText() end
local CLOTH = "|cffffffff|Hitem:2589::::::::60:::::|h[Linen Cloth]|h|r"
ChatFrameUtil.InsertLink(CLOTH)
check(not LaunchpadMenu:IsShown(), "with the menu shut a shift-click is none of Launchpad's business")
L.ToggleMenu("click")
MODS.shift = true
FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
check(LaunchpadMenu:IsShown(), "a shift-click outside the menu leaves it open")
ChatFrameUtil.InsertLink(CLOTH)
MODS.shift = false
check(Box() == "Linen Cloth" and L.Typing(), "the item's name lands in the search box, ready to edit", Box())
StackSplitFrame:Show()
check(not StackSplitFrame:IsShown(), "the split-stack box that click would open is closed again")
NOW = NOW + 1
StackSplitFrame:Show()
check(StackSplitFrame:IsShown(), "a later shift-click on a stack splits as normal")
StackSplitFrame:Hide()
FlushTimers()
check(Results():find("#ITEMS %[3 of 8%], Linen Cloth"), "and the results follow", Results())
ChatFrameUtil.InsertLink("|cffffff00|Hquest:155:18|h[The Defias Brotherhood]|h|r")
check(Box() == "The Defias Brotherhood", "a quest from the quest log replaces it", Box())
ChatFrameUtil.InsertLink("|cffa335ee|Hitem:1::::::::60:::::|h[Monstrous Glaive of the Extremely Long and Winding Name]|h|r")
check(Box() == "Monstrous Glaive of the Extremely Long", "a very long name is cut at a word", Box())
function GetCurrentKeyBoardFocus() return {} end
ChatFrameUtil.InsertLink(CLOTH)
check(Box() == "Monstrous Glaive of the Extremely Long", "while a chat box has the keyboard the link is left to it", Box())
GetCurrentKeyBoardFocus = nil
FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
check(not LaunchpadMenu:IsShown(), "a plain click outside still closes the menu")
-- text wider than the box shows its end
L.ToggleMenu("click")
L.StartTyping()
L.SetQuery(string.rep("the quick brown fox jumps over ", 4) .. "the lazy dog")
local drawn = Box()
check(drawn:sub(1, 2) == ".." and drawn:sub(-8) == "lazy dog" and #drawn * 7 <= LaunchpadMenu.search:GetWidth() - 36,
    "search text wider than the box shows its end, inside the box", drawn)
L.SetQuery("fox")
check(Box() == "fox", "and short text is shown whole")
L.HideMenu()

Say(FAILS == 0 and "ALL PASSED" or (FAILS .. " FAILED"))
