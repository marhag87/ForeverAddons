# Provisions
Raid consumables: what's in your bags, which buffs are on you, what's still to buy, and reminders on Upkeep's row between pulls. Built 2026-12-31.

## Files
- `Set.lua`: all logic, no windows. Sections: items (`Bags`, `UseSpell`, `Buyable`, `OnCooldown`), what's on you (`ReadAuras`, `ReadWeapons`, `OnWeapon`, `ItemEnds`, `ns.State`), learning (`OnCast`, `CheckWatch`), the set (`ns.Add`, `ns.AddAlternative`, `ns.Remove`/`Restore`, `ns.Move`, `ns.Parse`), shopping (`Mail`, `OnAlts`, `HandIns`, `ns.ToBuy`, `HookPurchases`, `ReadInbox`), reminders (`ns.Reminders`, `UpdateReminders`), events.
- `Windows.lua`: the set window (`DrawSet`, rows, `ns.DropPlace` for dragging, `OpenMenu`) and the shopping list (`DrawShopping`, `Search`). Made when first opened.
- `Minimap.lua`: the minimap icon and `/prov`.
- Test: `tests/provisions_test.lua`, run without Upkeep and Syndicator, with either, and with both.

## How it works
- `ProvisionsCharDB.lines` is the set, in priority order: `{ items = {ids}, bring, kind = "buff"|"carry", low }`. Several items in a line are alternatives: any one up will do, counts add up, and a click uses the first one carried that's off cooldown.
- `Update` runs at most every 0.2 s after a change and once a second while a window is open, in a raid, or with `remind always`. In combat nothing on you is read, and the last reading runs out by the clock.
- `ReadAuras` keeps auras of 2 min (`LONG`) or more. A reading with hidden values, or with fewer buffs than Blizzard's buff frame shows, is thrown away (as Upkeep's `AurasTrusted`).
- Weapon enchants are read from the weapon's tooltip lines, "Weighted +8 (30 min)" beside "Windfury 4 (60 min)": each enchant has its own line and time (seen in game 2026-12-31). A stone has to be on every weapon held.
- An item's buff is the aura with its use spell's id, which needs no learning. For food and stones, `OnCast` starts a 45 s watch at the first use: a new or renewed tooltip line, or a new long aura of yours that no other cast of yours in that time explains, is it (`ProvisionsDB.learned`, account-wide). If nothing comes, the item is `none`: no reminders. Food is never judged `none`, since eating may have been interrupted.
- `low` defaults to 10 min, or a third of the buff's length if that's less.
- Reminders: up to five, the first in the set that are missing or low and can be used now, sent to `Upkeep.AddReminder` with `combat = false` (its group hidden in combat) and `order`. In raids only, unless `/prov remind always`.
- To buy = bring − (bags + mail). Mail comes from Syndicator's data for this character if it's loaded, which already counts purchases. Otherwise from purchases hooked here (`ConfirmCommoditiesPurchase` + `COMMODITY_PURCHASE_SUCCEEDED`, `PlaceBid` + `AUCTION_HOUSE_PURCHASE_COMPLETED`), replaced by the real inbox when it's opened (cash on delivery left out).
- Bank counts come from the game, other characters' from Syndicator (same realm and faction). Both are only notes: they aren't taken off what's to buy.
- A click on a line in either window (`Search`; in the set, the first of the line's items that can be bought) fills Blizzard's own search box and starts its search, with no category selected. Buying stays in Blizzard's window.

## Interface
- Minimap icon: left click your set, right click the shopping list, drag to move. `/prov`, `/prov shop`, `/prov add <ids or links>` (`13452x4` brings four, `12662/20520` is either of two), `/prov carry ...`, `/prov remind raid|always`, `/prov minimap`.
- Set window: drag a line to order it or to move it between Keep up and Carry; drop an item from the bags on a line to make it an alternative, elsewhere to add a line; the x at its end (always shown, the user's choice) removes a line, with Undo until the window closes; click to search the open auction house; right-click for the kind, when to remind, and taking off an alternative.
- `ProvisionsDB`: `learned`, `remind`, `minimap`, `setAt`, `shopAt`. `ProvisionsCharDB`: `lines`, `mail`.
- Upkeep and Syndicator are optional. Without Upkeep there are no reminders; the user didn't want a bar of its own.

## Decisions (keep)
- No consumables built in (the user: "don't hardcode anything"), except the rules for the five Blasted Lands items in `SPECIAL`, which the user allowed as "special". Item ids, parts and aura ids are from a Classic database; a Forever guide agrees on the parts. They're unique and bind when picked up, so the list shows the parts, and what you have counts hand-ins you hold the parts for: one in the bags and parts for one more is 2. Only one of the five can be up, so none is reminded while any is.
- Out of combat only, nothing on ready checks, no boss sets, nothing added to the auction house window, and the character that needs the items buys them (all the user's).
- Five reminders at most, in the set's order (the user). Read as the first five that need attention, so the next moves up as one is used.
- Bring 0 stops buying an item but still reminds while there are some in the bags.
- No count of what was used in a raid. It was planned and built as a column, and the user had it taken out the same day: "We already have the numbers" (bags against bring).
- Shaman imbues and Rogue poisons stay with Upkeep.
- Tooltips in both windows are the item's own, with nothing added (the user, 2026-12-31). On the shopping list, a right click on a line with alternatives searches for the second one.

## Gotchas
- `DefaultPanelFlatTemplate` needs some height: at 64 its side borders stick out above and below the window (the empty shopping list), at 136 it's fine (four rows; both seen in game 2026-12-31). By those pictures the limit is about 90; `Fit` keeps `MIN_HEIGHT` (110).
- The search uses Blizzard's auction house frame from addon code. That shouldn't stop purchases: they need a click, not untouched code, as Auctionator's own buying shows.
- Unlisted alternatives in a line with a Blasted Lands item: if one can be bought, the list shows that rather than the parts.
- An item used for the first time in combat isn't learned from.

## Open
- Seen in game (2026-12-31): the set window, adding items, amounts, removing with Undo, the shopping list with what's on other characters, an elixir's time left, and with `/prov remind always` the first five missing on Upkeep's row in the set's order, the next moving up as one is used. The user also reported working: the row hiding in combat, the sweep (on a sharpening stone, so learning its enchant too), and searching and buying at the auction house. Not tried or not mentioned: a click on a line in the set, buffs being readable between pulls in a raid, learning food, dragging lines, and running without Upkeep or Syndicator.
- Ideas for later: cost per raid from Auctionator's prices, another character buying.
