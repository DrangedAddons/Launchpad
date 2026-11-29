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
LaunchpadDB = { gearFor = { [2] = "Healing" }, keyPrompted = true }
LaunchpadCharDB = nil

LoadAddon(ADDON_DIR, "Launchpad", { "Launchpad.lua", "Menu.lua" })
local L = Launchpad
FireEvent("ADDON_LOADED", "Launchpad")
FireEvent("PLAYER_LOGIN")
FireEvent("PLAYER_ENTERING_WORLD", true, false)
FlushTimers()
local db, cdb = LaunchpadDB, LaunchpadCharDB
check(L and db and cdb, "loads and makes both saved tables")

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

Say(FAILS == 0 and "ALL PASSED" or (FAILS .. " FAILED"))
