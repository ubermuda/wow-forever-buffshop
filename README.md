# BuffShop

Know which consumables are worth buying for your spec at your level, then find them on the Auction House in one click.

BuffShop reads your class, level and talents, and lists the elixirs, flasks, food, scrolls, weapon oils, armor kits and enchants that help your spec right now. It drops the ones that don't, and folds duplicates of the same buff into one row.

## Install

Unzip into `World of Warcraft/_forever_/Interface/AddOns/` so you get `AddOns/BuffShop/BuffShop.toc`, then `/reload`.

## Features

- Reads your talents to pick your spec. You can browse any class, spec and level too.
- With ForeverDB installed, covers WoW: Forever's new consumables (elixirs, buff potions, XP food, Mystic armor kits, enchant scrolls).
- Effects such as "+4 spell dmg, +5% XP" come from your client's own item text, so Forever's numbers show correctly.
- "Best only" keeps the strongest item for each stat at your level. "Next 5 levels" shows the upgrades coming soon.
- Stacking notes on rows: Active, Replaces Well Fed, Same stat as...
- One-click Auction House search and Search all (DaylightMogul, DaylightUI's Auction House or the game's own). Prices show from Mogul, DaylightUI or Auctionator.
- The LF button posts "LF [item]" for enchants (you can change the text and channel).
- The Mats button on enchants lists the reagents, what you already have (bags and bank) and what the rest costs. Click it at the Auction House to search for what you're missing: all at once with DaylightMogul, one per click otherwise.
- DIY heirlooms: endgame enchants on white gear with no level requirement (Skinning Knife, Thin Cloth Armor, Linen Cloak...), one per slot for your spec, following Wowhead's WoW: Forever guide. The Base button finds the item to put each one on.
- Solo and Dungeon profiles, each with its own Stats and Show choices.
- Remembers which vendors sell what.
- Uses DaylightUI's look when DaylightUI is installed.

## Commands

- `/bshop`: open or close the window
- `/bshop profile <name>`: switch profile
- `/bshop add <item> [category] [stat]`: add any item yourself (`/bshop remove <item>` removes it)
- `/bshop mats <enchant>`: an enchant's reagents (part of the name works, e.g. `/bshop mats crusader`); at the AH it searches them
- `/bshop elixirs one|stat|auto`: set how elixirs stack
- `/bshop lf <message with {item}>`, `/bshop channel <name>`: set the LF message and channel
- `/bshop text <item>`: show an item's raw effect text, for bug reports
- `/bshop audit`: check BuffShop's built-in items against your client
- `/bshop db`: turn ForeverDB items on or off (takes a /reload)
- `/bshop minimap`: show or hide the minimap button
- `/bshop ah`: turn auto-open at the Auction House on or off
- `/bshop defaults`: reset settings (learned vendors and added items are kept)

## Optional addons

None are required.
- ForeverDB: WoW: Forever's new consumables (loaded only when BuffShop opens)
- DaylightUI: matching look
- DaylightMogul, DaylightUI's Auction House or Auctionator: search and prices

## Notes

Stacking rules follow the current WoW: Forever community guides. You get one flask, one Well Fed food and one oil or stone per weapon, and elixirs for different stats stack. If your game shows otherwise, BuffShop notices from your buffs. Buffs are read outside combat only.
