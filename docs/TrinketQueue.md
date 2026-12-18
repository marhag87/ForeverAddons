# TrinketQueue
Your two trinket slots in a frame of their own. A click or a key binding uses a trinket; hovering a slot shows an arrow above it that lists the trinkets in your bags, and the one picked is equipped as soon as you're out of combat. Dropped near an action bar, the frame hangs from that bar.

## Files
- `TrinketQueue.lua`: everything. Sections: items (`BagAndSlot`, `BagTrinkets`), swapping (`Busy`, `Swapping`, `Find`, `Equip`, `Process`), the movable holder, then where it hangs (`ANCHOR_BARS`, `Edges`, `Gap`, `NearestBar`, `Side`, `PointName`, `PointAt`, `AnchorHere`, `Place`, `SavePosition`/`ApplyPosition`, `Outline`/`ShowOutline`, `mover`, `StartMove`/`StopMove`), slots (`NewSlot`, `SlotEnter`/`SlotLeave`, `UpdateSlot`, `UpdateShown`, `UpdateHotkeys`), the flyout (`Fill`, `ShowPage`, `Pick`, `Inside`, `UpdateArrow`), events, then `/trinketqueue` (`Print`).
- `Bindings.xml`: two CLICK bindings, `TrinketQueueSlot13:Keybind` and `TrinketQueueSlot14:Keybind`.

## How it works
- The slots are `ItemButton` + `SecureActionButtonTemplate` frames named `TrinketQueueSlot13`/`14`, with `type=macro`, `macrotext=/use 13` (or 14). Left is slot 13, right is 14. The holder is exactly the two slots; no frame art round them.
- Arrows copy the totem bar (`MultiCastSlotButton_OnEnter`, `MultiCastFlyoutFrameOpenButton_Show`/`_Hide`): hidden at rest, shown on entering the slot, kept by `UpdateArrow` while the mouse is on the slot or arrow, and hidden while that slot's flyout is open. Flush against the slot so the mouse never crosses a gap. They're plain Buttons, so showing them in combat is fine.
- An open flyout sits straight above its slot, where the arrow was. Unlike the totem bar it has no close arrow on top (tried, and the user found it fine without); Escape or a click elsewhere closes it.
- `queue[invSlot] = { id, bag, slot, tries, at }`. `Pick` queues a bag trinket (taking the same bag slot out of the other slot's queue), then calls `Process` at once.
- `Process` runs from events and from an OnUpdate ticker (every `TICK`, only while the queue isn't empty). It drops entries that are satisfied, does nothing while `Busy` (combat, dead, cursor holding something, casting), and makes one `Equip` attempt per call. After `MAX_TRIES` attempts, `RETRY_AFTER` seconds apart, or once the item is gone from the bags, it drops the entry silently.
- `Equip`: `ClearCursor`, `C_Container.PickupContainerItem`, `C_PaperDollInfo.CursorCanGoInSlot`, `PickupInventoryItem`. This works deferred at PLAYER_REGEN_ENABLED, with no hardware event.
- The flyout has no background (the user removed Blizzard's EquipmentFlyout art): bare item buttons in columns of 5 growing up from the slot, spaced like the slots (`ITEM_GAP = SLOT_GAP`), 4 columns (20) per page side by side, prev/next on top. Only the slot highlight (`UI-GearManager-ItemButton-Highlight`) is Blizzard's art.
- Out of combat the frame hides when you have no trinkets at all, equipped or in your bags, unless `always` is on (`UpdateShown`). A change in combat waits for `PLAYER_REGEN_ENABLED`.
- Where it hangs (1.3): on a drop, `NearestBar` picks the shown bar in `ANCHOR_BARS` (Edit Mode's action bars: `MainActionBar`, `MultiBarBottomLeft`/`Right`, `MultiBarRight`/`Left`, `MultiBar5`-`7`) whose edges come within `SNAP_DISTANCE` (100) of the frame's.
  - `AnchorHere` turns where the frame is into an anchor on that bar. On each axis, past the bar's end, the frame's facing edge goes to that end. Alongside it, whichever of the two ends or the middle lines up best is used on both (`Side`).
  - With no bar near, the frame is pinned to UIParent by the point for the third of the screen its middle is in (corner, edge middle or centre), the same point on both, as Blizzard places frames.
  - All sizes go through `Edges`, which turns a frame's `GetRect` into the holder's units by the ratio of effective scales, so a bar Edit Mode draws at another size still gives the right offset.
  - Saved as `anchor = {frame, point, relPoint, x, y}`. With a bar, the screen anchor is saved too (`screen`), for a login where the bar doesn't exist.
- While dragging, `mover`'s OnUpdate outlines the bar the frame would hang from. The outline is a frame of TrinketQueue's own (`NineSliceCodeTemplate`), given Edit Mode's highlight with `NineSliceUtil.ApplyLayout(frame, SELECTION_LAYOUT, "editmode-actionbar-highlight")` and `SetAllPoints` on the bar. `SELECTION_LAYOUT` is a copy of `EditModeSystemSelectionLayout`, which is a local in `Blizzard_EditMode/Shared/EditModeSystemTemplates.lua`: the first build looked for it as a global, found nothing, and showed no outline (the user's report, 2026-12-18). It's made on the first drag; without that art there's no outline, and the snapping still works.

## Interface
- `/trinketqueue always on|off` (1.3): shown even without trinkets, for every character on the account. `/trinketqueue` alone, or anything else after it, prints the setting and that usage. Its replies are TrinketQueue's only chat output.
- Saved variables: `TrinketQueueCharDB` (per character, since 1.2): `anchor` and `screen` (1.3, above), written by `SavePosition`, which also clears the older `x`, `y` (the holder's BOTTOMLEFT on UIParent). A character that hasn't moved the frame since 1.3 is still placed by `x`, `y`. `TrinketQueueDB` (account-wide, made if missing): `always` (true or nil), and `x`, `y` from before 1.2. Those are only read, as the starting position for a character that hasn't moved the frame yet.
- Key bindings show in the Key Bindings menu under TrinketQueue as "Use left trinket" and "Use right trinket" (`BINDING_NAME_*` set in the Lua). The key text sits top right on the slot, styled like an action button's.

## Decisions (keep)
- Each character keeps its own position (asked for by the user, 2026-12-08); the old account-wide one stays as the start for characters without one, so nothing jumped when 1.2 came in.
- Anchoring (1.3, 2026-12-18): the user moves between solo and dual-box windows of very different sizes, and a fixed distance from the bottom left left the frame away from the bars, which stay centred. They chose snapping to the nearest bar on a drop over a percent of the window (which drifts from a centred bar of fixed size), a position per Edit Mode layout, or a real Edit Mode entry (a third-party library inside Blizzard's Edit Mode, with taint risk). The outline is the only sign of which bar was picked; there's no chat output for it.
- Shift-drag moves the frame; a plain drag does nothing. Shift-clicks on the slots and arrows are ignored (the `shift-type1` NOOP attribute), so a move never fires a trinket.
- A right-click on a slot cancels its queued swap (`*type2` NOOP plus PostClick).
- The waiting icon in a slot's top-left corner shows only while the swap waits on combat, not during an out-of-combat swap (`Swapping`), which made it flicker.
- Binding names carry no "TrinketQueue:" prefix.
- No slash command until 1.3, the user's choice. They then asked for a setting to show the frame without trinkets, for placing it on low-level alts (2026-12-18). It's account-wide, as it only matters on characters without trinkets. Settings are by slash command in this repo, so it came with `/trinketqueue`.
- The holder (slots and arrows) is in the LOW strata, under the action bars' MEDIUM, so the totem bar's flyout opens over the slots (1.1). The trinket list (`TrinketQueueFlyout`) stays HIGH.

## Gotchas
- `GetInventoryItemsForSlot` returns item links on Forever, so `BagTrinkets` reads each ID from the bag slot. Before that fix, flyout picks silently did nothing.
- Bank locations are skipped; only bags count.
- A CLICK binding with the custom button name "Keybind" gets suffix `-Keybind`, so modifier keys in the binding aren't caught by the `shift-type1` NOOP.
- The holder can't move in combat (it holds secure children): `StopMove` also runs on PLAYER_REGEN_DISABLED.

## Open
- Covered by `tests/tq_test.lua`; everything above was confirmed in game, and 1.3's anchoring with the drag outline was confirmed by the user in game on 2026-12-18. `/trinketqueue always` was made for that test on low-level alts and hasn't been reported on separately.
- The bar names come from the forever branch (`Mainline/MainActionBar.xml`, `Shared/MultiActionBars.xml`); a name that doesn't exist is skipped. Not known: whether `SNAP_DISTANCE` 100 feels right in game.
