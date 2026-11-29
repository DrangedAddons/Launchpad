# Changelog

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
