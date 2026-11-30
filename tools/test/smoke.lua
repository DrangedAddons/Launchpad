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
-- chat: CHAT_ACTIVE says a chat box is open, CHAT_TAKES that something took the link
CHAT_ACTIVE, CHAT_TAKES, CHAT_LINKS, CHAT_OPENED = nil, false, {}, nil
ChatFrameUtil = {
    InsertLink = function(link) CHAT_LINKS[#CHAT_LINKS + 1] = link; return CHAT_TAKES end,
    OpenChat = function(text) CHAT_OPENED = text end,
    GetActiveWindow = function() return CHAT_ACTIVE end,
}
StackSplitFrame = NewObj("Frame", "StackSplitFrame", UIParent)
StackSplitFrame._shown = false

LaunchpadDB = { gearFor = { [2] = "Healing" } }
LaunchpadCharDB = nil
-- F already moves you forward
BINDINGS.F = "MOVEFORWARD"
BINDING_NAME_MOVEFORWARD = "Move Forward"

LoadAddon(ADDON_DIR, "Launchpad", { "Launchpad.lua", "Menu.lua", "Setup.lua", "SettingsSearch.lua", "Scan.lua" })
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
-- an addon's own settings page (the addon draws it): Launchpad reads the text off it
local page = NewObj("Frame", nil, UIParent)
local function Says(parent, text)
    local fs = NewObj("FontString", nil, parent, true)
    fs._text = text
    return fs
end
Says(page, "CastCount")                                     -- the page's own title: not a result
Says(page, "|cffffd100Show casts left on the mana bar|r")
Says(page, "12")                                            -- a value
Says(page, "x")                                             -- too short to be a label
local tick = NewObj("CheckButton", nil, page)
Says(tick, "Warn below five casts")
local castcount = Category(50, "CastCount", 2)
castcount.layout = { IsVerticalLayout = function() return false end, GetFrame = function() return page end }
rawset(SettingsPanel, "GetAllCategories", function() return { combat, wim, canvas, plates, castcount } end)
FireEvent("ADDON_LOADED", "CastCount")
Search("casts")
check(Results():find("#CASTCOUNT SETTINGS [2], Show casts left on the mana bar (CastCount), Warn below five casts (CastCount)", 1, true) ~= nil,
    "the labels on a page an addon draws itself are found, colour codes and values left out", Results())
Pick("Warn below five casts")
check(openedTo == "50:nil", "and open that page", openedTo)
check(db.pageText.CastCount and db.pageText.CastCount.v == "test" and #db.pageText.CastCount.t == 3, "what was read is kept, with the addon's version")
-- the next session, before the page has been drawn again
page._regions, page._children = {}, {}
FireEvent("ADDON_LOADED", "Whatever")
Search("casts")
check(Results():find("#CASTCOUNT SETTINGS %[2%]"), "a page not drawn yet is still known from last time", Results())
-- drawn later, with something new on it: read again after a while, with no event to say so
Says(page, "Show casts as a number")
NOW = NOW + 61
Search("casts")
check(Results():find("#CASTCOUNT SETTINGS %[3%]") and Results():find("Show casts as a number"), "pages are read again every minute or so", Results())
-- the addon updates: what was read from the old version is forgotten
page._regions = {}
VERSIONS = { CastCount = "2.0" }
FireEvent("ADDON_LOADED", "CastCount")
Search("casts")
check(not Results():find("CASTCOUNT") and db.pageText.CastCount == nil, "a new version of the addon starts from a fresh read", Results())
VERSIONS = nil
Search("swing")
check(not Results():find("EllesmereUI"), "nothing is offered for an addon that shows no settings to read", Results())
db.providerOff.Settings = true
Search("swing")
check(not Results():find("SETTINGS"), "the settings search can be switched off", Results())
db.providerOff.Settings = nil
L.HideMenu()
PRINTED = {}
SlashCmdList.LAUNCHPAD("debug")
check(printed("settings search: game %d+, addon pages %d+, text read off pages %d+, Ace3 options 3"), "debug says how much it knows")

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
L.HideMenu()

section("the search box edits like a text box")
L.ToggleMenu("click")
L.StartTyping()
local sb = LaunchpadMenu.search
local function Key(k) LaunchpadMenu._scripts.OnKeyDown(LaunchpadMenu, k) end
local function Type(text) for ch in text:gmatch(".") do LaunchpadMenu._scripts.OnChar(LaunchpadMenu, ch) end end
local function With(mod, fn) MODS[mod] = true; fn(); MODS[mod] = false end
local function State()
    local q, c, a, b = L.SearchState()
    return q .. "|" .. c .. "|" .. tostring(a) .. "-" .. tostring(b)
end
Type("swing timer")
check(State() == "swing timer|11|nil-nil", "typing leaves the cursor at the end", State())
Key("LEFT") Key("LEFT")
check(State() == "swing timer|9|nil-nil", "Left moves the cursor", State())
Type("X")
check(State() == "swing timXer|10|nil-nil", "typing goes in at the cursor", State())
Key("BACKSPACE")
check(State() == "swing timer|9|nil-nil", "Backspace removes the character before it", State())
Key("DELETE")
check(State() == "swing timr|9|nil-nil", "Delete the one after", State())
Type("e")
Key("HOME")
check(State() == "swing timer|0|nil-nil", "Home goes to the start", State())
With("ctrl", function() Key("RIGHT") end)
check(State() == "swing timer|6|nil-nil", "Ctrl+Right to the next word", State())
With("shift", function() Key("END") end)
check(State() == "swing timer|11|6-11" and sb.selection:IsShown() and not sb.caret:IsShown(), "Shift+End selects to the end", State())
check(sb.selection:GetWidth() == 5 * 7 + 2 and sb.selection._points[1][4] == 6 * 7 - 1, "the highlight covers just those letters",
    sb.selection:GetWidth())
Type("bar")
check(State() == "swing bar|9|nil-nil" and not sb.selection:IsShown(), "typing replaces the selection", State())
With("shift", function() Key("HOME") end)
check(State() == "swing bar|0|0-9", "Shift+Home selects back to the start", State())
Key("RIGHT")
check(State() == "swing bar|9|nil-nil" and not (LaunchpadJumpList and LaunchpadJumpList:IsShown()),
    "Right with a selection goes to its end, and opens no jump list", State())
With("shift", function() Key("LEFT") Key("LEFT") end)
check(State() == "swing bar|7|7-9", "Shift+Left selects a character at a time", State())
With("shift", function() Key("RIGHT") end)
check(State() == "swing bar|8|8-9", "and Shift+Right gives one back", State())
Key("LEFT")
check(State() == "swing bar|8|nil-nil", "Left with a selection goes to its start", State())
With("shift", function() With("ctrl", function() Key("LEFT") end) end)
check(State() == "swing bar|6|6-8", "Ctrl+Shift+Left selects back to the start of the word", State())
Key("DELETE")
check(State() == "swing r|6|nil-nil", "Delete removes the selection", State())
With("ctrl", function() Key("BACKSPACE") end)
check(State() == "r|0|nil-nil", "Ctrl+Backspace removes the word before the cursor", State())
With("ctrl", function() Key("A") end)
Type("abcdef")
check(State() == "abcdef|6|nil-nil", "Ctrl+A then typing replaces it all", State())
L.SearchClick(21)
check(State() == "abcdef|3|nil-nil", "a click puts the cursor at that spot", State())
With("shift", function() L.SearchClick(36) end)
check(State() == "abcdef|5|3-5", "a Shift-click selects up to it", State())
L.SetQuery("\195\169!")
Key("LEFT")
check(State() == "\195\169!|2|nil-nil", "a letter of more than one byte is one step", State())
Key("LEFT") Key("DELETE")
check(State() == "!|0|nil-nil", "and one Delete", State())
L.SetQuery(string.rep("x", 38))
Type("abcdef")
check(#(L.SearchState()) == 40, "the text stops at the search's length", #(L.SearchState()))
-- text wider than the box slides, so the cursor is always inside it
local function Box() return sb.text:GetText() end
L.SetQuery(string.rep("the quick brown fox jumps over ", 4) .. "the lazy dog")
local room = sb:GetWidth() - 36
check(Box():sub(-8) == "lazy dog" and #Box() * 7 <= room and sb.text:GetWidth() == room,
    "text wider than the box shows the end, where the cursor is, inside the box", Box())
Key("HOME")
check(Box():sub(1, 9) == "the quick" and sb.caret._points[1][4] == 1, "Home slides it back to the start", Box())
L.SetQuery("fox")
check(Box() == "fox", "short text is shown whole")
-- Right at the end of the text still opens the selected addon's jump list
L.SetQuery("baz")
Key("RIGHT")
check(LaunchpadJumpList:IsShown(), "Right at the end of the text opens the selected addon's jump list")
Key("LEFT")
check(not LaunchpadJumpList:IsShown() and State() == "baz|3|nil-nil", "Left closes it, the text untouched", State())
L.HideMenu()

section("the menu moves and stays where it's put")
local menu = LaunchpadMenu
L.ToggleMenu("click")
menu._scripts.OnDragStart(menu)
menu:ClearAllPoints()
menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 300, 900) -- where the drag left it
menu._scripts.OnDragStop(menu)
check(db.menuPos and db.menuPos.x == 300 and db.menuPos.y == 900, "dragging the menu saves its place")
L.HideMenu()
L.ToggleMenu("click")
local at = menu._points[1]
check(at[1] == "TOPLEFT" and at[2] == UIParent and at[4] == 300 and at[5] == 900, "it opens there the next time", at[1])
L.HideMenu()
SlashCmdList.LAUNCHPAD("reset")
L.ToggleMenu("click")
check(db.menuPos == nil and menu._points[1][1] ~= "TOPLEFT", "/launchpad reset sends it back to its button", menu._points[1][1])
L.HideMenu()

section("a tile's icon when the client hasn't got the art")
local GENERAL, LEVEL = "Interface\\Icons\\Achievement_General", "Interface\\Icons\\Achievement_Level_60"
check(L.FirstIcon(GENERAL, { LEVEL }) == GENERAL, "a client that can't say which icons exist gets the first, as before")
function GetFileIDFromPath(path) return path == LEVEL and 236000 or nil end
check(L.FirstIcon(GENERAL, { LEVEL }) == LEVEL, "the first icon the client has is used")
check(L.FirstIcon(GENERAL) == nil, "none when it has none of them")
local drawn = {}
local tex = { SetAtlas = function(_, a) drawn.atlas = a end, SetTexCoord = function() end, SetTexture = function(_, t) drawn.file = t end }
local micro = { GetNormalTexture = function() return { GetAtlas = function() return "UI-HUD-MicroMenu-Achievements-Up" end } end }
check(L.ButtonArt(tex, { frame = micro }) and drawn.atlas == "UI-HUD-MicroMenu-Achievements-Up",
    "then the tile takes the art of the game's own button")
check(L.ButtonArt(tex, {}) == false, "or Launchpad's icon when there's no button either")
GetFileIDFromPath = nil


section("reading an addon's own options window (EllesmereUI)")
-- a stand-in for EllesmereUI's window: modules, page tabs, and the marks it leaves on the rows it draws
local eModules = {
    _EUIGlobal = { title = "Global Settings", pages = { "General" } },
    EllesmereUIResourceBars = { title = "Resource Bars", pages = { "Bar Display", "Window Mover", "Swing Timer" } },
    EllesmereUIQoL = { title = "Quality of Life", pages = { "Shifter" } },
    _EUIProfiles = { title = "Profiles & Presets", pages = { "Profiles", "Presets" } },
    _EUIPatchNotes = { title = "Patch Notes", pages = { "Patch Notes" } },
}
local eShown, eModule, ePage, eVisited, eNav = false, "EllesmereUIQoL", "Shifter", {}, nil
local eContent, eIdle = NewObj("Frame", nil, UIParent), {}
local function ERow(parent, header, label, slots)
    local f = NewObj("Frame", nil, parent)
    f._isOptionRow, f._labelText, f._sectionHeader = true, label, header
    if slots then
        f._leftRegion = { _cfg = slots[1] }
        f._rightRegion = slots[2] and { _cfg = slots[2] } or nil
    end
    return f
end
local function EDraw(page)
    for _, c in ipairs(eContent._children) do c._shown = false end -- pages kept from before are hidden
    local w = NewObj("Frame", nil, eContent)
    local head = NewObj("Frame", nil, w)
    head._isSectionHeader, head._sectionName = true, "LAYOUT"
    if page == "Swing Timer" then
        ERow(w, head, "Enable Swing Timer Frame Strata", {
            { type = "toggle", text = "Enable Swing Timer", tooltip = "One bar per weapon that can swing." },
            { type = "dropdown", text = "Frame Strata" } })
        ERow(w, head, "Row Height")
        eIdle[ERow(w, head, "Left over from another page")] = true
        ERow(w, head, "Hidden by a style")._searchIgnore = true
        ERow(NewObj("Frame", nil, w), nil, "In a column")
    else
        ERow(w, head, page .. " option")
    end
end
local function ETabs(key)
    local tabs = {}
    for i, page in ipairs(eModules[key].pages) do tabs[i] = { _name = page, _label = { GetText = function() return page end } } end
    tabs[#tabs + 1] = { _name = "Greyed Out", _disabled = true, _label = { GetText = function() return "Greyed Out" end } }
    return tabs
end
EllesmereUI = {
    GLOBAL_KEY = "_EUIGlobal",
    ADDON_ROSTER = { { folder = "EllesmereUIResourceBars" }, { folder = "EllesmereUIQoL" }, { folder = "EllesmereUINotInstalled" } },
    _tabBar = { _tabButtons = {} },
    _scrollFrame = { GetScrollChild = function() return eContent end },
    _Pool = { IsIdle = function(f) return eIdle[f] or false end },
    Show = function() eShown = true end,
    Hide = function() eShown = false end,
    IsShown = function() return eShown end,
    GetModuleTitle = function(_, key) return eModules[key] and eModules[key].title end,
    GetActiveModule = function() return eModule end,
    GetActivePage = function() return ePage end,
    NavigateToElementSettings = function(_, m, p, s, _, glow) eNav = m .. "/" .. p .. "/" .. tostring(s) .. "/" .. tostring(glow) end,
}
function EllesmereUI:SelectModule(key)
    if not eModules[key] then return end
    eModule = key
    self._tabBar._tabButtons = ETabs(key)
    self:SelectPage(eModules[key].pages[1])
end
function EllesmereUI:SelectPage(page)
    if page == "Window Mover" then -- a tab that is a link into another module
        eModule, page = "EllesmereUIQoL", "Shifter"
        self._tabBar._tabButtons = ETabs(eModule)
    end
    ePage = page
    eVisited[#eVisited + 1] = eModule .. "/" .. page
    EDraw(page)
end
VERSIONS = { EllesmereUI = "9.9.6" }
local function RunTimers()
    for _ = 1, 50 do
        FlushTimers()
        if not L.ScanRunning() then break end
    end
end
check(L.ScanState("EllesmereUI") == "none", "nothing is known of EllesmereUI's options before a scan")
COMBAT = true
SlashCmdList.LAUNCHPAD("scan")
check(not L.ScanRunning() and printed("has to wait until you're out of combat"), "a scan won't start in combat")
COMBAT = false
PRINTED = {}
SlashCmdList.LAUNCHPAD("scan")
check(L.ScanRunning() == "EllesmereUI" and eShown, "/launchpad scan opens its window and starts reading")
COMBAT = true
RunTimers()
check(not L.ScanRunning() and not eShown and printed("stopped reading EllesmereUI's options: a fight started") and db.scans == nil,
    "a fight starting stops the scan, closes the window and keeps nothing half-read")
COMBAT = false
eVisited, PRINTED = {}, {}
SlashCmdList.LAUNCHPAD("scan ellesmere")
RunTimers()
local seenPages = table.concat(eVisited, ", ")
check(not L.ScanRunning() and printed("of EllesmereUI's options read from 4 pages"), "a scan runs through to the end", PRINTED[#PRINTED])
check(not seenPages:find("Profiles") and not seenPages:find("Patch Notes") and not seenPages:find("Greyed Out"),
    "without going near Profiles, patch notes or a greyed-out tab", seenPages)
check(not eShown and eModule == "EllesmereUIQoL" and ePage == "Shifter", "then puts the window back where it was and closes it",
    eModule .. "/" .. tostring(ePage))
local kept = db.scans and db.scans.EllesmereUI
check(kept and kept.v == "9.9.6" and kept.n == 7 and L.ScanState("EllesmereUI") == "current", "what it read is kept with the version", kept and kept.n)
Search("swing")
check(Results():find("#ELLESMEREUI SETTINGS %[5%], Swing Timer %(Resource Bars%), Enable Swing Timer %(Resource Bars > Swing Timer > Layout%)"),
    "and the search lists it: the page first, then its options with where they are", Results())
check(not Results():find("Left over") and not Results():find("Hidden by a style") and Results():find("In a column"),
    "rows parked for reuse and rows it hides are left out; a row inside a column is found", Results())
check(not Results():find("Window Mover"), "a tab that links into another module isn't listed under this one", Results())
local eRow
for _, s in ipairs(LaunchpadMenu.slots) do
    if s:IsShown() and s.text:IsShown() and s.text:GetText() == "Enable Swing Timer" and s.note:GetText():find("Resource Bars") then eRow = s end
end
eRow._scripts.OnClick(eRow, "LeftButton")
check(eNav == "EllesmereUIResourceBars/Swing Timer/LAYOUT/Enable Swing Timer", "a click opens EllesmereUI on that row", eNav)
Search("one bar per weapon")
check(Results():find("Enable Swing Timer"), "an option is found by its tooltip too", Results())
L.HideMenu()
L.panel:Toggle()
local scanRow
for _, e in ipairs(L.panel.entries) do if e.label == "Read EllesmereUI's options" then scanRow = e end end
check(scanRow and scanRow.value == "7 listed" and scanRow.confirm, "the settings window has a row to read them again", scanRow and scanRow.value)
VERSIONS.EllesmereUI = "9.9.7"
L.panel:Refresh()
for _, e in ipairs(L.panel.entries) do if e.label == "Read EllesmereUI's options" then scanRow = e end end
check(L.ScanState("EllesmereUI") == "old" and scanRow.value:find("7 listed, from 9.9.6"), "and says when EllesmereUI has updated since", scanRow.value)
L.panel:Hide()
Search("swing")
check(Results():find("ELLESMEREUI SETTINGS"), "the old listing still serves until it's read again")
L.HideMenu()
EllesmereUI = nil
FireEvent("ADDON_LOADED", "Whatever")
Search("swing")
check(not Results():find("ELLESMEREUI"), "with EllesmereUI not loaded its options aren't offered", Results())
L.HideMenu()
VERSIONS = nil

section("any other addon: open it and read its window")
-- DBM's button toggles its own options window; the window has two tabs' worth of text
local dbmWin = NewObj("Frame", "DBMOptionsFrame", UIParent)
dbmWin._shown, dbmWin._w, dbmWin._h = false, 600, 400
Says(dbmWin, "DBM")
Says(dbmWin, "Show boss timers")
DBI:Register("DBM", LDB:NewDataObject("DBM", { type = "launcher", icon = "Interface\\Icons\\INV_Misc_Bomb_01", label = "DBM",
    OnClick = function() if dbmWin:IsShown() then dbmWin:Hide() else dbmWin:Show() end end }), { hide = false })
-- a button that only opens a small menu
local tiny = NewObj("Frame", "TinyMenu", UIParent)
tiny._shown, tiny._w, tiny._h = false, 120, 60
Says(tiny, "A menu line")
DBI:Register("Tiny", LDB:NewDataObject("Tiny", { type = "launcher", icon = "Interface\\Icons\\INV_Misc_Bomb_01", label = "Tiny",
    OnClick = function() tiny:Show() end }), { hide = false })
local dbm = L.Find("dbm")
check(dbm and select(1, L.OptionsState(dbm)) == "none", "nothing is known of DBM's options yet")
PRINTED = {}
L.ReadOptions(dbm)
check(dbmWin:IsShown(), "reading an addon's options opens it, as its minimap button would")
FlushTimers()
local wKey, wCount = L.Watching()
check(wKey == "dbi:DBM" and wCount == 2 and printed("Click through its tabs and pages"), "the window that appeared is being read", wCount)
check(select(1, L.OptionsState(dbm)) == "reading", "and its row says so")
local tab2 = NewObj("Frame", nil, dbmWin)
Says(tab2, "Warn before pulls")
FlushTimers()
check(select(2, L.Watching()) == 3, "what shows up as you click through its tabs is noted too", select(2, L.Watching()))
dbmWin:Hide()
FlushTimers()
local read = db.windows and db.windows["dbi:DBM"]
check(not L.Watching() and read and #read.t == 2 and printed("2 labels read from DBM's window"),
    "closing the window keeps what was read (its own name left out)", read and #read.t)
check(select(1, L.OptionsState(dbm)) == "current" and select(2, L.OptionsState(dbm)) == 2, "its row shows how many")
Search("pulls")
check(Results() == "#DBM SETTINGS [1], Warn before pulls (in DBM's window)", "and the search lists them under the addon", Results())
Pick("Warn before pulls")
check(dbmWin:IsShown(), "a result opens the addon")
-- its window already open: the first click closes it, so it's clicked once more
L.ReadOptions(dbm)
FlushTimers()
check(dbmWin:IsShown() and L.Watching() == "dbi:DBM", "an addon whose window was already open is opened again and read")
L.ReadOptions(dbm)
check(not L.Watching(), "its Options cell again stops the reading")
dbmWin:Hide()
PRINTED = {}
L.ReadOptions(L.Find("tiny"))
FlushTimers()
FlushTimers()
check(not L.Watching() and printed("didn't open a window Launchpad can read"), "a button that opens no window says so", PRINTED[#PRINTED])
tiny:Hide()
L.ForgetOptions(dbm)
check(db.windows["dbi:DBM"] == nil and select(1, L.OptionsState(dbm)) == "none", "what was read can be forgotten")

section("the addon table: a click does what its column says")
L.panel:Toggle()
local function TableRow(name)
    L.panel:Refresh()
    for _, e in ipairs(L.panel.entries) do
        if e.cells and e.cells[1]:find(name, 1, true) then return e end
    end
end
local col
local realColumn = L.ClickedColumn
L.ClickedColumn = function() return col end
local row = TableRow("DBM")
check(row and #row.cells == 4 and row.cells[4]:find("read"), "each addon has an Options cell", row and row.cells[4])
col = 2
row.onClick(row, L.panel, "LeftButton")
check(L.IsPinned(dbm) and TableRow("DBM").cells[2]:find("pinned"), "the Menu cell pins it")
col = 3
row.onClick(row, L.panel, "LeftButton")
check(db.keep["dbi:DBM"], "the Minimap cell keeps its button")
col = 4
row.onClick(row, L.panel, "LeftButton")
FlushTimers()
check(L.Watching() == "dbi:DBM" and TableRow("DBM").cells[4]:find("reading"), "the Options cell reads its options", TableRow("DBM").cells[4])
dbmWin:Hide()
FlushTimers()
check(TableRow("DBM").cells[4]:find("2 listed"), "and then shows how many", TableRow("DBM").cells[4])
row.onClick(row, L.panel, "RightButton")
check(TableRow("DBM").cells[4]:find("read") and db.windows["dbi:DBM"] == nil, "a right-click on it forgets them")
col = nil
row.onClick(row, L.panel, "RightButton")
check(not L.IsPinned(dbm), "where the client won't say which cell, a right-click still pins and unpins")
row.onClick(row, L.panel, "LeftButton")
check(not db.keep["dbi:DBM"], "and a click still keeps or hides the button")
-- an addon with a recipe gets the full scan from its Options cell
L.AddScanner({ addon = "Questie", label = "Questie", Available = function() return true end, Open = function() end,
    Ready = function() return true end, Sections = function() return {} end, Enter = function() end, Pages = function() return {} end,
    Select = function() end, Read = function() return {} end, End = function() end, OpenAt = function() end })
col = 4
local questRow = TableRow("Questie")
questRow.onClick(questRow, L.panel, "LeftButton")
check(L.ScanRunning() == "Questie", "an addon Launchpad has a recipe for gets its full scan instead")
FlushTimers()
L.ClickedColumn = realColumn
check(L.ClickedColumn(nil) == nil, "(no table, no column)")
L.panel:Hide()

section("read all: every addon in turn")
db.windows, CLICKS, PRINTED = {}, {}, {}
SlashCmdList.LAUNCHPAD("read all")
check(L.ReadingAll() and printed("reading every addon's options"), "Read all starts and says what it's doing")
local pOn, pTitle, pDetail, pNote, pPart = L.ScanProgress()
check(pOn and LaunchpadProgress:IsShown() and pTitle == "Reading every addon's options" and pDetail == "Bazaar" and pNote == "1 of 4, 0 options",
    "a progress bar comes up, naming the addon being read and how far along it is", tostring(pDetail) .. " / " .. tostring(pNote))
check(pPart == 0 and LaunchpadProgress.stop:IsShown(), "empty to begin with, with a Stop button")
local function ReadAllRow()
    L.panel:Refresh()
    for _, e in ipairs(L.panel.entries) do
        if e.label == "Read all options" or e.label == "Stop reading" then return e end
    end
end
check(ReadAllRow().label == "Stop reading" and ReadAllRow().confirm == false and ReadAllRow().value:find("1 of 4"),
    "the row above the table now stops it, in one click, and says how far along it is", ReadAllRow().value)
local mostNote, mostPart = "", 0
local realShow = LaunchpadProgress.note.SetText
LaunchpadProgress.note.SetText = function(self, text)
    if text:find("options") then mostNote = text end
    return realShow(self, text)
end
for _ = 1, 40 do
    FlushTimers()
    if not L.ReadingAll() then break end
end
check(mostNote == "4 of 4, 2 options", "the bar counts the addons and the options as it goes", mostNote)
check(select(2, L.ScanProgress()) == "Read all done: 1 addon, 2 options" and not LaunchpadProgress:IsShown() and not L.ScanProgress(),
    "ends on the total, then goes away", select(2, L.ScanProgress()))
check(ReadAllRow().label == "Read all options" and ReadAllRow().confirm == true and ReadAllRow().value == "2 options listed",
    "and the row is back to starting it, showing what's listed", ReadAllRow().value)
local headed
for i, e in ipairs(L.panel.entries) do if e.header == "Your addons" then headed = L.panel.entries[i + 1] end end
check(headed and headed.label == "Read all options", "the row sits right under the Your addons heading")
check(not L.ReadingAll() and printed("Read all done: 1 addon read, 2 options listed"), "it goes through every addon and sums up",
    PRINTED[#PRINTED])
check(db.windows["dbi:DBM"] and #db.windows["dbi:DBM"].t == 2 and not dbmWin:IsShown(), "DBM's window was opened, read and closed again")
check(printed("No window to read for Bazaar, Questie, Tiny"), "and it names the addons that opened no window", PRINTED[#PRINTED])
local bazaarClicks = 0
for _, c in ipairs(CLICKS) do if c:find("^Bazaar:") then bazaarClicks = bazaarClicks + 1 end end
check(bazaarClicks == 2, "a button that opens no window is clicked twice, so a switch ends as it began", bazaarClicks)
check(not L.Watching() and not L.ScanRunning(), "nothing is left running")
-- a read by hand adds to what Read all found
Says(NewObj("Frame", nil, dbmWin), "A setting on its second tab")
L.ReadOptions(dbm)
FlushTimers()
dbmWin:Hide()
FlushTimers()
check(#db.windows["dbi:DBM"].t == 3, "a read by hand afterwards adds to it", #db.windows["dbi:DBM"].t)
-- stopping part way, and combat
PRINTED = {}
L.ReadAll()
L.ReadAll()
check(not L.ReadingAll() and printed("Read all stopped %(you stopped it%)"), "Read all again stops it")
FlushTimers()
dbmWin:Hide()
tiny:Hide()
COMBAT = true
PRINTED = {}
L.ReadAll()
check(not L.ReadingAll() and printed("has to wait until you're out of combat"), "and it won't start in combat")
COMBAT = false

section("read all never stalls")
-- a frame the game forbids addons to touch: any call on it throws
local forbidden = NewObj("Frame", "ForbiddenThing", UIParent)
forbidden.IsForbidden = function() return true end
forbidden.IsShown = function() error("attempted to access a forbidden object") end
-- a frame that's simply broken
local broken = NewObj("Frame", "BrokenThing", UIParent)
broken.IsShown = function() error("broken") end
-- and an addon whose button throws
DBI:Register("Angry", LDB:NewDataObject("Angry", { type = "launcher", icon = "Interface\\Icons\\INV_Misc_Bomb_01", label = "Angry",
    OnClick = function() error("its button is broken") end }), { hide = false })
db.windows, PRINTED, L.scanError = {}, {}, nil
L.ReadAll()
for _ = 1, 40 do
    FlushTimers()
    if not L.ReadingAll() then break end
end
check(not L.ReadingAll() and printed("Read all done: 1 addon read, 3 options listed"), "frames that throw and a button that throws don't stop the pass",
    PRINTED[#PRINTED])
check(db.windows["dbi:DBM"] ~= nil and tostring(L.scanError):find("Angry's button"), "DBM was still read, and the trouble is remembered",
    tostring(L.scanError))
forbidden._shown, broken._shown = false, false
forbidden.IsShown, broken.IsShown = nil, nil

section("addons with no minimap icon")
local function Made()
    local t = {}
    for _, e in ipairs(L.Entries()) do if e.kind == "addon" then t[#t + 1] = e.label end end
    return table.concat(t, ", ")
end
check(Made() == "", "an addon with nothing to open isn't listed", Made())
-- SKTools has a page under Options > AddOns, PlainCmd a slash command, AceThing an Ace3 options table;
-- Unloaded has a page too but isn't loaded
local skPage = Category(60, "|cff00E5EESKTools|r", 2)
local offPage = Category(61, "Unloaded", 2)
rawset(SettingsPanel, "GetAllCategories", function() return { combat, skPage, offPage } end)
SLASH_PLAINCMD1 = "/plaincmd"
local plainRuns = 0
SlashCmdList.PLAINCMD = function() plainRuns = plainRuns + 1 end
LIBS["AceConfigRegistry-3.0"].IterateOptionsTables = function() return pairs({ AceThing = true }) end
FireEvent("ADDON_LOADED", "SKTools")
check(Made() == "Ace Thing, PlainCmd, SKTools", "every loaded addon with something to open is listed, by its title", Made())
check(table.concat(L.leftOut, ", ") == "NothingHere", "a part of a listed addon is left out quietly; one with nothing to open is noted",
    table.concat(L.leftOut, ", "))
local sk, plainE, aceE = L.Find("sktools"), L.Find("plaincmd"), L.Find("ace thing")
check(sk and sk.key == "addon:SKTools" and sk.notes == "Raid helpers", "it carries the addon's notes")
openedTo, aceOpened = nil, nil
L.Launch(sk)
check(openedTo == "60:nil", "one with a page under Options > AddOns opens that page", openedTo)
L.Launch(plainE)
check(plainRuns == 1, "one with only a slash command runs it")
L.Launch(aceE)
check(aceOpened == "AceThing", "one with an Ace3 options table opens its window", aceOpened)
COMBAT = true
openedTo, PRINTED = nil, {}
L.Launch(sk)
check(openedTo == nil and printed("settings open out of combat"), "in combat the settings page waits")
COMBAT = false
Search("sktools")
check(Results():find("#ADDONS %[1%], SKTools"), "it's in the menu and the search", Results())
local skRow = Slot("SKTools")
skRow._scripts.OnEnter(skRow)
skRow._scripts.OnLeave(skRow)
skRow._scripts.OnClick(skRow, "LeftButton")
check(openedTo == "60:nil" and not LaunchpadMenu:IsShown(), "and a click on its row opens it", openedTo)
L.SetPinned(sk, true)
check(L.IsPinned(sk), "it can be pinned")
L.SetPinned(sk, false)
L.panel:Toggle()
local skTable
for _, e in ipairs(L.panel.entries) do if e.cells and e.cells[1]:find("SKTools", 1, true) then skTable = e end end
check(skTable and skTable.cells[3]:find("none") and skTable.cells[4]:find("auto") and skTable.cells[1]:find("^|T"),
    "the table shows its icon, no minimap button, and that its page is read by itself", skTable and skTable.cells[4])
local colWas = L.ClickedColumn
L.ClickedColumn = function() return 3 end
skTable.onClick(skTable, L.panel, "LeftButton")
check(db.keep["addon:SKTools"] == nil, "there's no minimap button to keep")
L.ClickedColumn = colWas
L.panel:Hide()
PRINTED = {}
L.ReadAll()
for _ = 1, 40 do
    FlushTimers()
    if not L.ReadingAll() then break end
end
check(not printed("SKTools") and openedTo == "60:nil", "Read all passes over an addon whose page is read by itself", PRINTED[#PRINTED])
-- an addon that gains a minimap button is listed by that instead
Launcher("SKTools")
local count, kind = 0, nil
for _, e in ipairs(L.Entries()) do if e.name == "SKTools" then count, kind = count + 1, e.kind end end
check(count == 1 and kind == "ldb", "once it has a minimap button it's listed by that, once", tostring(count) .. " " .. tostring(kind))
PRINTED = {}
SlashCmdList.LAUNCHPAD("debug")
check(printed("loaded addons with nothing to open %(not listed%): NothingHere") and printed("PlainCmd  %[addon PlainCmd, opens /plaincmd%]"),
    "debug names what was left out and what each made entry opens")

section("Enter commits the search; results open by click; shift-click links")
local function KeyDown(k) LaunchpadMenu._scripts.OnKeyDown(LaunchpadMenu, k) end
-- the game's quality colours, which ItemTree's rows are drawn in
ITEM_QUALITY_COLORS = { [1] = { hex = "|cffffffff" }, [2] = { hex = "|cff1eff00" } }
opened = nil
L.HideMenu()
L.ToggleMenu("click")
L.StartTyping()
L.SetQuery("linen")
check(Results() == "#Searching...", "(ItemTree hasn't been asked yet)", Results())
KeyDown("ENTER")
check(LaunchpadMenu:IsShown() and not L.Typing() and opened == nil, "Enter opens nothing: the menu stays and the keyboard is given back")
check(Results():find("#ITEMS %[3 of 8%], Linen Cloth") and select(1, L.SearchState()) == "linen",
    "the search is committed: its text stays and what was still being looked up is there at once", Results())
L.StartTyping()
MODS.ctrl = true
KeyDown("ENTER")
MODS.ctrl = false
check(opened == nil and LaunchpadMenu:IsShown() and not L.Typing(), "Enter with Ctrl held is the same Enter: it commits and opens nothing",
    tostring(opened))
-- shift-click a result: it goes where the game sends links, and the menu stays
Search("linen")
local function ShiftClick(label)
    local s = Slot(label)
    MODS.shift = true
    s._scripts.OnClick(s, "LeftButton")
    MODS.shift = false
end
opened, CHAT_LINKS, CHAT_OPENED, CHAT_TAKES = nil, {}, nil, true
ShiftClick("|cffffffffLinen Cloth|r")
check(CHAT_LINKS[1] == "|cffffffff|Hitem:2589::::::::::::::::::|h[Linen Cloth]|h|r", "a shift-click sends the item's link through the game's own link function",
    tostring(CHAT_LINKS[1]))
check(CHAT_OPENED == nil and opened == nil and LaunchpadMenu:IsShown() and select(1, L.SearchState()) == "linen",
    "what took it (chat, the auction house...) keeps it: nothing opens, the menu stays, the search is untouched")
CHAT_TAKES, CHAT_LINKS = false, {}
ShiftClick("|cffffffffLinen Cloth|r")
check(CHAT_OPENED == CHAT_LINKS[1] and CHAT_OPENED ~= nil, "with nothing to take it, chat opens with the link in it", tostring(CHAT_OPENED))
function GetQuestLink(id) return id == 9 and "|cffffff00|Hquest:9:10|h[Linen Requests]|h|r" or nil end
CHAT_LINKS = {}
ShiftClick("Linen Requests")
check(CHAT_LINKS[1] == "|cffffff00|Hquest:9:10|h[Linen Requests]|h|r", "a quest goes as its link where the game has one", tostring(CHAT_LINKS[1]))
CHAT_LINKS = {}
ShiftClick("Linen Thief")
check(CHAT_LINKS[1] == "Linen Thief", "anything else goes as its name", tostring(CHAT_LINKS[1]))
GetQuestLink = nil
-- a plain click still opens
local plainRow = Slot("|cffffffffLinen Cloth|r")
plainRow._scripts.OnClick(plainRow, "LeftButton")
check(opened == "item:2589" and not LaunchpadMenu:IsShown(), "a plain click opens the result")
-- the menu and an open chat box
Search("linen")
CHAT_ACTIVE = {}
FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
check(LaunchpadMenu:IsShown(), "with a chat box open, a click outside the menu doesn't close it")
CHAT_ACTIVE = nil
L.StartTyping()
function GetCurrentKeyBoardFocus() return {} end
LaunchpadMenu.search._scripts.OnUpdate(LaunchpadMenu.search, 0.1)
check(not L.Typing(), "when a chat box takes the keyboard the search lets go of it")
GetCurrentKeyBoardFocus = nil
FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
check(not LaunchpadMenu:IsShown(), "with chat closed again a click outside closes the menu")
-- the jump list follows the same rule
L.ToggleMenu("click")
L.StartTyping()
L.SetQuery("baz")
KeyDown("RIGHT")
local callsBefore = #bazaarCalls
KeyDown("ENTER")
check(#bazaarCalls == callsBefore and LaunchpadMenu:IsShown(), "Enter in a jump list opens nothing either")
L.StartTyping()
KeyDown("RIGHT")
LaunchpadJumpList.rows[1]._scripts.OnClick(LaunchpadJumpList.rows[1], "LeftButton")
check(#bazaarCalls == callsBefore + 1 and not LaunchpadMenu:IsShown(), "a click on a jump-list link runs it")

section("only a left click opens a result")
Search("linen")
opened, CHAT_LINKS, CHAT_OPENED = nil, {}, nil
local linenRow = Slot("|cffffffffLinen Cloth|r")
linenRow._scripts.OnClick(linenRow, "RightButton")
check(opened == nil and LaunchpadMenu:IsShown(), "a right-click on a result opens nothing", tostring(opened))
MODS.shift = true
linenRow._scripts.OnClick(linenRow, "RightButton")
MODS.shift = false
check(opened == nil and #CHAT_LINKS == 0 and LaunchpadMenu:IsShown(), "nor does Shift with a right-click, and it links nothing")
linenRow._scripts.OnClick(linenRow, "MiddleButton")
check(opened == nil, "nor a middle click")
linenRow._scripts.OnClick(linenRow, "LeftButton")
check(opened == "item:2589" and not LaunchpadMenu:IsShown(), "a left click opens it")
-- an addon's own minimap button keeps its other clicks
CLICKS = {}
L.ToggleMenu("click")
local bazRow2 = Slot("Bazaar")
bazRow2._scripts.OnClick(bazRow2, "RightButton")
check(CLICKS[#CLICKS] == "Bazaar:RightButton", "a right-click on an addon's row is still its minimap button's right-click", tostring(CLICKS[#CLICKS]))
-- a jump-list link
L.ToggleMenu("click")
L.StartTyping()
L.SetQuery("baz")
LaunchpadMenu._scripts.OnKeyDown(LaunchpadMenu, "RIGHT")
local before2 = #bazaarCalls
LaunchpadJumpList.rows[1]._scripts.OnClick(LaunchpadJumpList.rows[1], "RightButton")
check(#bazaarCalls == before2 and LaunchpadMenu:IsShown(), "a right-click on a jump-list link runs nothing")
L.HideMenu()

Say(FAILS == 0 and "ALL PASSED" or (FAILS .. " FAILED"))
