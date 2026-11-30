# Changelog

## 0.16.2
- **Fixed: a right-click opened a search result.** Any mouse button used to open a row, so a right-click, or Shift with a right-click, opened the result. Only a left click opens one now: search results, links, jump-list links, gear sets, talents and addons Launchpad lists itself. An addon listed by its own minimap button still gets its right and middle clicks, since its row does what that button does.

## 0.16.1
- **Enter has one meaning.** Ctrl+Enter no longer opens the selected result: in the search box Enter commits the search, with or without a key held, and once a chat box is open Enter is the chat's. A result opens with a click.

## 0.16.0
- **Enter no longer opens a result.** Enter in the search box now commits the search: the text and its results stay, anything still being looked up is looked up at once, and the keyboard goes back to the game. So the next Enter opens chat, as it always does, with the menu still open. A result opens with a click, or Ctrl+Enter for the selected one.
- **Shift-click a result to link it.** An item goes as a real item link and a quest as a quest link where the game has one; anything else as its name. The link goes where the game would send any shift-clicked link: the open chat box, the auction house search, a macro, a profession search. If nothing takes it, chat opens with the link in it. The menu stays open, so several can be linked in a row.
- **The menu stays open while you chat.** With a chat box open, a click outside the menu (into the chat box, say) no longer closes it, and the search gives up the keyboard as soon as a chat box or any other text box takes it. Escape closes chat first, then the menu.
- For other addons: a search provider can give a `Link(result)` function returning what a shift-click should send.

## 0.15.0
- **Every loaded addon is in the menu now, minimap icon or not.** Launchpad used to find addons only by their minimap button, so one without a button (SKTools, EscortReady, VendorPoint) was missing. Such an addon now gets an entry of Launchpad's making, with the addon's own icon, in the menu, the search and the "Your addons" table. A click opens the first of these it has: its page under Options > AddOns, its Ace3 options window, or its slash command.
  - Not listed: an addon with none of those (libraries, data packs), and an addon that's a part of one already listed (EllesmereUI's and DBM's modules, an addon's data or options folder). `/launchpad debug` names the loaded addons left out.
  - In the table their Minimap cell says "none". Their Options cell says "auto" where the addon opens a page under Options > AddOns, since the search reads that page by itself, and Read all passes over them.
  - They can be pinned like any other, and an addon that later gains a minimap button is listed by that instead.

## 0.14.1
- **A progress bar while options are read.** Read all and a single addon's scan now show a strip near the top of the screen, above the windows being opened: which addon is being read (and for EllesmereUI, which page), how many are done out of how many, the options found so far, a bar filling up, and a Stop button. It stays up a few seconds at the end with the total.
- **Fixed: Read all (and an addon's Options cell) could do nothing at all.** Looking for the window an addon opened meant asking every frame on screen whether it was shown, and a frame the game forbids addons to touch throws when asked. That stopped the pass on its first step, silently, and left it thinking it was still running. Every look at a frame is now guarded, a step that fails is passed over, and an addon that hasn't finished in ten seconds is skipped, so Read all always reaches the end. `/launchpad debug` shows the last thing that went wrong.
- Read all goes down the settings table from the top, in the order shown.
- **Read all options is a row above the addon table now**, not a button at the bottom of the window. It shows how many options are listed, reads "Stop reading" with the count while it runs, and one click stops it. Starting still takes two.
- The table's section is called "Your addons": it does more than minimap buttons now. Its help line is shorter, so it no longer runs off the edge.

## 0.14.0
- **Read all options.** A button at the bottom of Launchpad's settings (and `/launchpad read all`) goes through every addon in the menu: it opens the addon, reads its window for a moment, closes it and moves on, then says how many addons and options it read. Click it again while it runs to stop. It won't start in combat and stops if a fight starts.
  - An addon with a recipe (EllesmereUI) gets its full scan, unless its listing is already up to date.
  - It reads only what each window opens on. For an addon with tabs, its own Options cell still reads the rest as you click through them.
  - An addon's button that opens no window is clicked a second time, so one that switches something is switched back.
- Reading an addon again now adds to what was read before for the same version, so a read by hand and Read all build on each other. Right-click an Options cell to start that addon afresh.

## 0.13.0
- **Every addon in the settings table has an Options cell.** The "Your minimap icons" table now has three cells to click per addon: Menu (pin it), Minimap (keep its own button) and Options (read its options for the search). The Options cell shows "read", "reading 12" or "42 listed".
- **Reading any addon's window.** For an addon without a recipe, the Options cell opens the addon as its minimap button would and reads the window that appears. It keeps reading while the window is open, so click through its tabs and pages, then close it. What it read is kept with the addon's version and listed in the search under "<Addon> settings". A result opens the addon (it can't jump to the page: Launchpad doesn't know how that window is worked).
  - EllesmereUI's Options cell runs its full scan, which needs no clicking through.
  - Right-click an Options cell to forget what was read. `/launchpad read <addon>` does the same as the cell.
  - If the addon's button opens the game's Settings window, nothing more is needed: that page is read by itself.
- A right-click anywhere on a row still pins it, and a click on the addon's name still keeps or hides its button.

## 0.12.0
- **Launchpad can read an addon's own options window, in game.** Some addons keep their options in a window of their own, where the search can't see them from outside. Launchpad now opens that window itself, steps through its pages and reads the options off them, the way you would. What it read is saved with the addon's version and listed in the search from then on. When the addon updates, one more scan brings it up to date: no new Launchpad needed.
- **EllesmereUI is the first.** `/launchpad scan`, or "Read EllesmereUI's options" in Launchpad's settings, opens EllesmereUI, goes through every module and page for a few seconds, and closes it again where you had it. After that "swing" finds Enable Swing Timer under EllesmereUI settings, with where it lives (Resource Bars > Swing Timer > Layout), and a click opens EllesmereUI on that row. Options are found by name, by section and by tooltip.
  - Not read: the Profiles & Presets module and patch notes, options folded under "show less common", and on a page with a selector (which bar, which unit) only the one in view.
  - Nothing of EllesmereUI's is replaced or hooked. Launchpad calls what it offers and reads what it has drawn.
- **A scan only runs when you ask**, never in combat, and stops if a fight starts or you close the window. Launchpad tells you once in chat when an addon's options aren't read yet or it has updated. "Read again by itself after an update" in the settings does it for you a few seconds after login.
- **Other addons can be added without a new mechanism.** The scanner is the same for every addon; what differs is a short recipe saying how to work that addon's window (`Launchpad.AddScanner`, described in Scan.lua). An addon's author, or anyone, can supply one.

## 0.11.0
- **The search box edits like any text box.** Left and Right move the cursor, Home and End jump to the ends, and Ctrl with Left or Right moves a word at a time. Hold Shift with any of them to select. Typing goes in at the cursor and replaces a selection; Backspace and Delete remove the selection, or the character (with Ctrl, the word) before or after the cursor. A click puts the cursor there and a Shift-click selects up to it. Held arrows and Delete repeat.
  - Right with the cursor at the end of the text still opens the selected addon's jump list.
  - Text wider than the box slides to keep the cursor in view.
  - There's no copy or paste: only the game's own edit boxes can reach the clipboard.
- **The menu can be moved.** Drag it by its footer or any empty part and it opens there from then on. `/launchpad reset` sends it back to its minimap button.
- **Fixed: the Achievements tile had no icon.** Its icon isn't in this client. A tile now uses the first of its icons the client has, and failing that the art of the game's own button, so a tile is never blank.

## 0.10.0
- **Settings search reads every addon the same way, with nothing addon-specific.** The EllesmereUI listener is gone, and so is the "Search EllesmereUI for..." row that showed on every search.
- **Reads the text off each addon's own settings page.** A page under Options > AddOns that an addon draws itself used to be found by its name only. Launchpad now reads the labels on it (tick boxes, buttons, headings), so "casts" finds "Warn below five casts" on CastCount's page, and a click opens the page.
  - A page that only draws itself when first opened is read once it has been. What was read is remembered for that version of the addon, so it's known from then on, and read afresh when the addon updates.
  - Pages are read when an addon loads, and again about once a minute while you search.
- EllesmereUI's own options are no longer listed. They live in its own window, which draws nothing until you open a page, and it has no public list of them, so there's nothing for a general read to see. Its minimap entry and its Options > AddOns page are still found.

## 0.9.0
- **Shift-click into the search.** With the menu open, shift-click an item in your bags, a link in chat, a quest in the quest log, or anything else that would link to chat: its name goes into the search box and the results follow. The menu stays open for a shift-click outside it.
  - While a chat box has the keyboard, the link goes to chat as usual.
  - The click's other meaning still happens, because Launchpad only watches the link go by: a shift-clicked quest is also tracked or untracked. The split-stack box that a shift-clicked stack would open is closed again.
- **Long search text stays in the box.** Text wider than the box shows its end after two dots.
- The search box has a tooltip saying what it takes.

## 0.8.1
- **Fixed: a long note ran off the row.** The dim text at the right of a search result (where it lives) had no limit, so a long one covered the icon and the name and ran out of the menu. The name now gets the room it needs and the note is cut short with dots; hover the row for both in full.
- **EllesmereUI results say where they are.** They showed EllesmereUI's internal search words. They now read like "Unit Frames > Main Frames > Portrait".

## 0.8.0
- **Search finds settings.** Type a word such as "swing" and the results list the options that mention it, from the game and from your addons, each under its own heading: Game settings, EllesmereUI settings, a heading per addon, and Addon settings pages. A click opens that page. Nothing is listed by hand: whatever you install is read from the same three places.
  - **The game's Settings window:** every page, and every setting on a page the game lays out, found by its name, its description and the game's own search words. A click opens the page scrolled to that setting. An addon page the addon draws itself is found by its name only.
  - **Ace3 addons:** every option and group an addon registers with AceConfig, by name and description. A click opens that addon's options on the right page.
  - **EllesmereUI:** the options on the pages it has built so far this session, and a row that hands your text to EllesmereUI's own search, which then builds the rest. A click opens EllesmereUI on that row.
- Six results show under each settings heading, with a "+N more" row for the rest. A page whose name matches comes before the options on it.
- The game's settings and EllesmereUI's don't open in combat; Launchpad says so instead.
- "Search game and addon settings" in the settings window turns this off. `/launchpad debug` prints how many settings it knows from each place.
- An addon with a hand-made settings window (no Ace3, no game layout) can't be read. It can add its own results with `Launchpad.AddSearchProvider`.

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
