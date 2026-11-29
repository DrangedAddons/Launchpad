# Changelog

## 0.7.0
- **Pick the key in a window.** The first time Launchpad runs with no key set, a setup window opens: click the box and press a key, with Shift, Ctrl or Alt held if you like. Mouse buttons 3 to 5 work too. The key is bound and saved there and then, with no trip to the game's key bindings. A key something else uses asks for a second press before it's taken. `/launchpad key` or the "Key to open it" row in the settings opens the window again.
- **The Windows key from the same window.** It explains why the Windows key can't be a normal binding, has the switch for Launchpad's own listener, and turns the listener on by itself if you press the Windows key in the box and the game reports it.
- **Search results by kind.** Every kind of result has its own heading with a count: Game, Links, Talents, Gear sets, Addons, and from ItemTree: Items, Recipes, NPCs, Quests, Vendors, Zones, Nodes, Sets and Trainers, in that order. Recipes are split from other items. Each item says what it is at the right: Weapon, Armour, Consumable, Trade goods, Quest item and so on.
- **"+N more" rows.** Where ItemTree holds results back, its "+23 more creatures" row is now in the list. Click it for 20 more of that kind; the heading shows "4 of 27".
- **Says when ItemTree is missing.** The setup window and the end of the search results tell you ItemTree isn't installed (or is switched off), since items, NPCs and quests come from it. Turning "Search ItemTree" off in the settings stops the line in the results.

## 0.6.2
- **Fixed: links and jump lists.** Links into addons (Bazaar's Crafting, your own `Name = /command` links, the arrow on an addon's row) depend on finding each addon's slash command, and the way Launchpad looked finds none on WoW Forever. It now reads them the way the game stores them.
- **Fixed: clicking a link in a long jump list.** A jump list that reached past the menu's edge closed before the click landed. A click on the jump list now counts as a click inside the menu.
- **Minimap buttons stay in step with their addons.** Turn an addon's minimap button on in its own settings (or with a DrangedHub switch) and Launchpad now leaves it on the minimap and lists it as kept. Before, it hid the button again straight away. DrangedHub 0.2.4 reads Launchpad's hiding, so its switches say what's really on the minimap.
- **The gear set a talent group wears is saved per character.** It was account-wide, so an alt with a set of the same name got it put on. Each character starts with a copy of the old links. A link to a set that's been renamed or deleted no longer picks another set with a similar name.
- For other addons: `Launchpad.HidesButton(name)` and `Launchpad.KeepButton(name, on)`, by LibDBIcon name.

## 0.6.1
- Launchpad now lives at DrangedAddons and installs through the DrangedAddons manager. It's listed for WoW Forever. No changes in game.

## 0.6.0
- Matt's version as handed over: the start menu with pins and search, hiding of the other minimap buttons, game window tiles, gear sets, dual spec talents with a gear set each, links into addons with jump lists, your own links, and ItemTree search.
