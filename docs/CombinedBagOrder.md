# CombinedBagOrder
Keeps your last bag sort at the bottom of Blizzard's combined bag so new loot fills in from the top, adds a bank button that shows any character's saved bank from Syndicator in a copy of the bank window, and puts your characters' gold on the bag's money bar.

## Files
- `CombinedBagOrder.lua`: the bag order. `IsIgnoredBySort`, `IsGamepadUI`, `GetBagSizes`, `MeasureSortedRun`, `ApplyLayout`, the sort-settle logic (`AnyItemLocked`, `SaveSortResult`, `WaitForSortToSettle`), and the event frame.
- `BankView.lua`: the bank copy. Data (`CurrentCharacter`, `GetBankData`, `HasBankData`, `BankCharacters`), labels (`CharacterName`, `RaceIconMarkup`), the grid (`AcquireItemButton`, `SetSlotItem`, `LayoutPage`, `AcquirePageTab`, `UpdatePageTabs`, `UpdateBagButtons`), `ShowOwner`, `ShowPickedCharacter`, `Refresh`, `CreateView`, `ToggleView`, `CreateBagButton`.
- `MoneyTotal.lua` (1.2.0): the gold total. `CurrentCharacter`, `ThisRealm`, `Characters`, `Groups`, `ShowTooltip`, `Refresh`, `CreateTotal`.
- Test: `tests/moneytotal_test.lua` (asserts; MoneyTotal only).

## How it works
- A `hooksecurefunc(C_Container, "SortBags")` hook catches every sort (button, bag menu, macros). There is no "sort finished" event, so `WaitForSortToSettle` restarts a timer on each BAG_UPDATE_DELAYED or ITEM_LOCK_CHANGED: 1 s at first, then 0.4 s of quiet. `SaveSortResult` waits until no item is locked.
- `MeasureSortedRun` walks from the last bag down to the backpack, skipping bags with sorting disabled, and counts the unbroken run of filled slots from slot 1. This is the slots the sort filled.
- `ApplyLayout` post-hooks `ContainerFrameCombinedBags:UpdateItemLayout` (set up once Blizzard_UIPanels_Game loads). It builds the reading order (unsorted slots first, then the sorted run reversed) and repositions the buttons with `AnchorUtil.GridLayout`, using the frame's own initial anchor and anchor layout. Only positions change; every button keeps its bag and slot.
- At PLAYER_LOGIN it forces `SetSortBagsRightToLeft(false)` and `SetInsertItemsLeftToRight(false)`, because the layout needs sorting to start in the last bag and loot to go to the backpack first.
- Bank view: the button `CombinedBagOrderBankButton` sits on the combined bag, left of the search box, drawn with the cleanup button's art. It toggles `CombinedBagOrderBankFrame`, which is created on first use. That frame is built from Forever's bank templates (`CamelotBankItemButtonTemplate`, `BankPageTabTemplate`, `BankItemButtonBagTemplate`) and mirrors Camelot/BankFrame.xml.
- The view reads `Syndicator.API.GetByCharacterFullName(key)`: `bankTabs[i].slots` (tab 1 is the bank, 2 and up are bank bags), `containerInfo.characterBank` for the bag items, plus `money` and `details`. Slots are flattened and shown 88 per page in 8 columns.
- The character picker (`BankCharacters`) lists your current character plus every character with bank data that isn't hidden in Syndicator (`details.show.inventory == false`), SyndicatorSync mirrors included. Your own character comes first.
- Money total (`MoneyTotal.lua`): `CombinedBagOrderMoneyTotal`, a `SmallMoneyFrameTemplate` parented to `ContainerFrameCombinedBags.MoneyFrame` (the bar with your gold at its right end), LEFT at the bar's LEFT + `GAP` (11 px: the user wanted the gap from the border to the digits equal to the one from your copper coin to the border, which Blizzard insets 13; the first digit sits about 2 inside the frame; measured on a screenshot 2026-12-09), two frame levels up so it's above the bar's border. `MoneyFrame_SetType(total, "STATIC")`, then its own `info` (STATIC's plus `showSmallerCoins = "Backpack"`) so every coin shows like your gold beside it; Blizzard's `MoneyTypeInfo` isn't touched. `MoneyFrame_Update` sizes it to the amount.
- `Characters` reads every Syndicator character (`money`, `details.character`, `className`, `realm`, `realmNormalized`, `faction`), skipping no gold and gold hidden in Syndicator (`details.show.gold == false`). Your own gold is `GetMoney()`, and you're added if Syndicator hasn't recorded you yet. `Groups` groups by `realmNormalized` and faction: yours first (made even when empty), the rest by total; characters by gold. Your realm comes from `ThisRealm`: your own Syndicator record's `realmNormalized`/`realm`, else the end of Syndicator's key for you.
- The bar shows your realm and faction's total. Hover (`ShowTooltip`, `ANCHOR_TOP`): your group as the title line with its total, its characters class coloured; each other group after a blank line, header in gold, characters grey; "All characters" with the total of everything when there's more than one group. A group with more than `LONG` (10) characters lists `SHORT` (8) and a "..." line (1.2.1). A left click on the total (OnMouseUp) toggles `expanded` and redraws: every character listed. OnLeave resets it, so it stays a tooltip and the next hover starts short.
- `Refresh` on the frame's OnShow, PLAYER_MONEY and Syndicator's `MailCacheUpdate` (synced characters), only while it's visible. Gated on `Syndicator.API` and the bar, not on Forever.

## Interface
- Per-character saved variable `CombinedBagOrderDB = { sortedCount[bag], bagSizes[bag] }`, rewritten whole after each sort.
- Syndicator callbacks: `BagCacheUpdate` and `MailCacheUpdate`, refreshed when the key is the shown character. The view hides on BANKFRAME_OPENED.
- OptionalDeps Syndicator. No slash commands. The money total has no settings; Syndicator's per-character "hide gold" is respected.

## Decisions (keep)
- Keep it client-agnostic: the toc lists 120105 (retail) and 16001, and retail's AddOns folder links here too. The bank view is Forever-only. It is gated on `Syndicator.API`, `CamelotBankPanelItemButtonMixin` and `ContainerFrameCombinedBags`, so on retail only the bag order runs. Guard Forever-only APIs with nil checks, as `IsGamepadUI` does.
- Keep both listeners: SyndicatorSync fires only `MailCacheUpdate` for mirrors, so dropping it stops a synced bank from refreshing.
- The bank view is display-only and never touches the real bank. Shift-click links an item and Ctrl-click previews it. The template scripts are stripped, because they act on the real bank.
- Money total asked for by the user (2026-12-09): long lists capped at 8 with "..." past 10 characters, all on a click, and the tooltip never stays up ("Don't make the popped up window stay", 2026-12-10); the bar shows this realm and faction ("defaulting to money on the faction + server"); the hover shows all gold "regardless of faction or server", with "the current server breakdown" most prominent. It lives here because it is bag UI built on Syndicator, like the bank view.
- The picker is placed at whole coordinates. The race icon is its own texture plus `OverrideText`, because an inline icon sits off-centre in the button. The pixel fixes are deliberate.

## Gotchas
- `ApplyLayout` falls back to Blizzard's order in these cases: in gamepad UI mode (Forever lays that out differently), when any bag size has changed since the sort (a swapped bag), when a button has an unknown bag ID, or when the button count doesn't match.
- Accounts without an authenticator get extra locked backpack buttons, so slot counts come from the buttons, not from `GetContainerNumSlots`.
- `C_Bank.FetchMaxNumBankTabs` can return 0; the code then falls back to 9 (the bank plus 8 bags).
- Bank tabs without slots mean the bank was never opened with Syndicator on, so the view shows `NO_DATA_TEXT`.
- `ToggleView` does nothing while the real `BankFrame` is shown.
- Realm names on Forever: names are unique per region, so Syndicator stores the ruleset ("PvE", "PvP", ...) as the realm, and the game's `GetRealmName()`/`GetNormalizedRealmName()` don't match it. The first money total used them and found no characters on "your" realm: a title of just "Horde" with 0 (seen in game 2026-12-09; the test now reproduces it).

## Open
- Only `MoneyTotal.lua` has a test. No recorded in-game check of browsing a mirrored character's bank.
- Money total confirmed in game 2026-12-09: the bar's total, both ends evenly spaced with `GAP` 11, and the tooltip (this realm and faction first in class colours, the other faction greyed, "All characters" last).
- 1.2.1's cap (8 and "..." past 10 characters, a click for all) is tested in the mock only, not yet seen in game.
