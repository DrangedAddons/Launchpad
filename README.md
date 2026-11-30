# Launchpad

A World of Warcraft addon for WoW Forever. It's a start menu for your addons: one minimap button (or a key) opens a menu of every addon's minimap icon with its name, the game's own windows, your gear sets and your dual spec talents, with a search box over all of them.

Written by Matt. Continued by Dranged from 0.6.0.

## Features
- **Every addon in one menu:** pinned ones first, then A-Z. An addon with no minimap button is listed too, and a click opens its settings page, its Ace3 options or its slash command. A row does what that addon's own minimap button does: left, right and middle click, and its tooltip on hover. Addons that draw their own button (no LibDBIcon) are found too.
- **Search:** type to find addons, game windows, links, gear sets and talent groups. Results come under a heading per kind, with a count. Enter commits the search and gives the keyboard back to the game (so the next Enter opens chat); a click opens a result, or Ctrl+Enter the selected one. Shift-click an item or quest result to link it to chat or wherever links go. The box edits like any text box: arrows, Home and End, Shift to select, Ctrl for a word at a time, click to place the cursor.
- **Hides the other minimap buttons (on by default):** every addon is still in the menu. Keep any button you want on the minimap, or turn hiding off. The addons' own settings aren't changed, so disabling Launchpad brings every button back.
- **Game windows:** character, reputation, skills, PvP, spellbook, talents, professions, quests, map, friends, guild, groups and the rest as tiles. They click the game's own buttons, so they work out of combat only. Each tile can be turned off.
- **Gear sets:** click one to put it on. In combat it goes on when the fight ends. New sets, updates and deletes from the settings window.
- **Talents:** with dual spec learned, click a talent group to switch. A talent group can have a gear set that goes on whenever you switch to it.
- **Links:** pages inside addons, run through the addon's own slash command. Found by the search, or from the arrow on an addon's row. Add your own in the settings as `Name = /command`.
- **Shift-click into the search:** with the menu open, shift-click an item in your bags, a link in chat or a quest in the quest log and its name goes into the search box.
- **Settings search:** three or more letters also search settings by name: the game's Settings window, the text on each addon's own page under Options > AddOns, and addons built on Ace3. Each addon gets its own heading, and a click opens that page (out of combat). Nothing is addon-specific: any addon is read as soon as it's there. An addon that keeps its options in a window of its own can't be read this way; see the next point.
- **Reads an addon's own options window:** for an addon that keeps its options in its own window, Launchpad opens the window, steps through its pages and reads the options off them. `/launchpad scan` (or the row in the settings) does it; the listing is kept until the addon updates, then one more scan refreshes it. EllesmereUI is covered by a recipe that needs no clicking. For any other addon, the Options cell in the settings table (or `/launchpad read <addon>`) opens it and reads its window while you click through its tabs.
- **ItemTree search:** with ItemTree installed, three or more letters also search its items, recipes, NPCs, quests, vendors, zones, nodes and sets, each under its own heading. A "+N more" row lists more of that kind. A result opens in ItemTree. Without ItemTree the results say so.

## Using it
- Click the minimap button, or press your key. The first run asks for the key in a setup window; `/launchpad key` opens that window again. The binding is also under Options > Keybindings > AddOns > Launchpad. Right-click the minimap button for the settings.
- `/launchpad` (or `/lpad`) opens the menu. `/launchpad options` opens the settings.
- `/launchpad <addon>` does that addon's left-click.
- `/launchpad pin <addon>`, `/launchpad unpin <addon>`, `/launchpad keep <addon>` (keeps or hides its own minimap button).
- `/launchpad gear <set>` puts a gear set on. `/launchpad spec [1|2]` switches talents; with no number, to the other group. Both work in macros.
- `/launchpad buttons` hides or shows the other minimap buttons. `/launchpad minimap` hides or shows Launchpad's own.
- `/launchpad scan [addon]` reads an addon's own options window so the search can list its options. `/launchpad read <addon>` opens any addon and reads what's on its window. `/launchpad read all` (or the Read all options row above the addon table in the settings) does every addon in turn, with a progress bar.
- `/launchpad winkey` opens the menu on the Windows key, if the game sees that key. `/launchpad keytest` names every key you press for 15 seconds so you can check.
- Drag the menu by its footer or an empty part to move it; it opens there from then on.
- `/launchpad reset` puts the settings window back and sends the menu back to its minimap button. `/launchpad debug` prints what it found.

Settings are account-wide, except which gear set each talent group wears: that's per character.

## Other addons
Launchpad needs no other addon. It works without any of these and does more with them:

- **ItemTree:** the search finds items, recipes, NPCs, quests, vendors and zones through it.
- **Ace3 addons:** their options show in the search (read from AceConfigRegistry).
- **EllesmereUI:** `/launchpad scan` reads its options into the search, its Minimap module is told which buttons Launchpad hides, the Spellbook and Talents tiles use its classic windows when those are on, and the menu uses its Expressway font when LibSharedMedia has it.
- **DrangedHub 0.2.4 or later:** its minimap switches read and change what Launchpad hides.
- **Satchel:** gets to re-hide its own addons' buttons when Launchpad hands buttons back.
- **Built-in links** exist for Bazaar, Chronicle, DropTracker, FarmLog, HookAndCook, Whereabouts, Errand, Sweep, Chime, Bloom, LingoMute, Herald, Satchel, FojjiCore, Questie and Nova Instance Tracker. A link only shows while its addon's command exists.

## For other addons
```lua
-- links in your addon's jump list and in the search
Launchpad.AddLinks("MyAddon", {
    { label = "Options", command = "/myaddon config", words = "settings" },
    { label = "Reset", run = function() MyAddon.Reset() end },
})

-- for an addon that manages minimap buttons itself, by LibDBIcon name
Launchpad.HidesButton("MyAddon")        -- true while Launchpad is hiding that button
Launchpad.KeepButton("MyAddon", true)   -- keep it on the minimap (false: collect it again)

-- for an addon with its own options window: how to work it, so Launchpad can read its options in game.
-- Every function is described at the top of Scan.lua, with EllesmereUI's recipe at the bottom as the example.
Launchpad.AddScanner({
    addon = "MyAddon", label = "My Addon",
    Available = function() return MyAddon ~= nil end,
    Open = function() MyAddon:Show() end,
    Ready = function() return MyAddon:IsShown() end,
    Sections = function() return { { key = "main", title = "My Addon" } } end,
    Enter = function(section) return true end,
    Pages = function(section) return { { name = "general", title = "General" } } end,
    Select = function(section, page) MyAddon:SelectTab(page.name) end,
    Read = function(section, page) return { { "Option name", "Section", "Tooltip" } } end,
    End = function() MyAddon:Hide() end,
    OpenAt = function(section, page, row) MyAddon:Show(); MyAddon:SelectTab(page.p) end,
})

-- results from your own search (asked after three letters)
Launchpad.AddSearchProvider({
    name = "MyAddon", label = "My Addon",
    Ready = function() return true end,
    -- group: the heading a result goes under. A result with more = "kind" and moreCount is a
    -- "+N more" row: clicking it calls Search(query, { kind = 20 }) for a longer list.
    Search = function(query, more) return { { label = "A result", note = "Thing", group = "Things" } } end,
    Open = function(result) end,
    Link = function(result) return "text or a |H link" end,   -- optional: what a shift-click sends to chat
    Icon = function(result, texture) end,   -- optional
    Tip = function(result, tooltip) end,    -- optional
})
```

## Development
- `python tools/test/run.py <folder holding lupa>` loads the addon against a small mock of the game's API and runs `tools/test/smoke.lua` (`pip install lupa --target <folder>`). It proves the Lua runs and the logic holds; layout and keys need checking in game.
- `tools/check.sh` lints both files and runs `tools/test-launchpad.lua`, a scenario test against a mock of the game's API. Both need Matt's AddonDevTools folder (`lint.sh`, `luarun.ps1`, `wowmock.lua`), which isn't in this repo, and the test has his paths written in. It also still presses Enter to open results, which stopped in 0.16.0, so it needs updating before it can pass.
- `tools/make_icon.py` builds `icon.ico` for the DrangedAddons manager.

Includes LibStub, CallbackHandler, LibDataBroker, LibDBIcon and Matt's LibSummaryPanel (see Libs).

Icon: inv_misc_rune_06, the game's own 64x64 file (ID 134419).
