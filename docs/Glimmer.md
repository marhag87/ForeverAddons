# Glimmer
A sparkle on the herb or vein the game's soft-target interact picks (for professions you have), and the game's own quest-object sparkles switched on. Built 2026-12-03.

## Files
- `Glimmer.lua`: the whole addon. Tables: `HERBS`, `ORES` (names, from GatherReference's `Nodes.lua`, itself from GatherMate2's enUS names), `PARTS` (`nodes`, `quests`: setting name → function(current) returning the value to switch to, or nil if it will do). Functions: `SwitchOn`, `PutBack`; `NodeKind`, `CanGather`, `SoftPlate`, `Look`, `Update`, `Hide`; slash command.
- Test: `tests/glimmer_test.lua` (asserts).

## How it works
- Herbs and veins: with `softTargetInteract` (keyboard bit), `SoftTargetInteractArc` 2, `SoftTargetInteractRange` 30 and `SoftTargetIconGameObject` 1, the game picks the object the Interact Key would use and gives it a nameplate (Blizzard's `NamePlateDriverMixin` puts the cursor icon on the plate whose unit `UnitIsUnit` "softinteract"). Every 0.2 s and on `PLAYER_SOFT_INTERACT_CHANGED` / `NAME_PLATE_UNIT_ADDED` / `REMOVED`, `Update` reads `UnitName("softinteract")`; a name in `HERBS` is a herb, one in `ORES` or ending in " Vein" / " Deposit" is ore. It sparkles only if you know Find Herbs (2383) or Find Minerals (2580) for it.
- The plate: `C_NamePlate.GetNamePlateForUnit("softinteract")`, else the plate in `C_NamePlate.GetNamePlates()` whose `namePlateUnitToken` is the soft-interact unit. When the "softinteract" unit doesn't exist, `Look` falls back to the plates seen in `NAME_PLATE_UNIT_ADDED` (`activeTokens`, until `REMOVED`) whose `UnitName` is a node's. None (a plate addons may not touch) → no sparkle.
- The sparkle: Glimmer's own frame (UIParent, BACKGROUND strata) anchored to the plate's centre, texture 984391 (`world/skillactivated/tradeskillnodes/sparkle.blp`, the game's node sparkle), additive, rotating once per 8 s and pulsing alpha 0.45–1 over 0.8 s. `GlimmerDB.size` (default 56 px). Blizzard's frames are only read, never written.
- Quest objects: `outlineModeShowLootEffectWhenDisabled` 1, `graphicsOutlineMode` 0, `raidGraphicsOutlineMode` 0. The game reads them as it starts (a restart, not `/reload`, per Forever Loot Sparkles); with outlines off the hover outline is gone too, since the game shows either the sparkle or the outline. Quest givers sparkle as well (one setting for both).
- Settings switch on at every `PLAYER_LOGIN` for each part that's on (a graphics preset can turn outlines back on). The first original of each goes in `GlimmerDB.saved`; turning a part off puts its originals back. Nothing is put back at logout: the parts are meant to stay on.

## Interface
- `/glimmer` (status), `nodes on|off`, `quests on|off`, `size <pixels>` (16–200), `debug` (each step on its own: the "softinteract" unit's existence, name and GUID; Find Herbs / Find Minerals by `IsPlayerSpell` and `IsSpellKnown`; `GetNamePlateForUnit`; every plate with its token, name and whether it's the soft-interact one; counts with forbidden plates; every setting's value), `test` (the sparkle on the screen's centre for 5 s, `testUntil`), `trace` (logs every `PLAYER_SOFT_INTERACT_CHANGED` with its payload and plate counts, and every plate added or removed with its name, GUID and whether `GetNamePlateForUnit` gives it; to chat and `GlimmerDB.trace`, last 200 lines).
- SavedVariables: `GlimmerDB = { nodes, quests, size, saved = { setting → original }, trace = { lines } }`. Both parts default on.

## Decisions (keep)
- Asked for by the user ("I keep missing herbs and veins", quest object sparkles too). The mechanism is the one Node Sight Sparkles, Sparkles and Realmly Sparkles use (researched 2026-11, written fresh): soft-target interact picks the node, an addon draws the node sparkle on its nameplate. Only the one picked node sparkles.
- Profession-gated (Find Herbs / Find Minerals), so a character without the profession isn't distracted.
- Names, not object ids: GatherReference's list plus the " Vein" / " Deposit" endings, so Forever-only veins count without data. A Forever-only herb would need adding to `HERBS` (`/glimmer debug` shows the name). When GatherReference's `Nodes.lua` gains herb or ore names (after its `update_data.py` runs), add them here too; ore names without those endings (Obsidian Chunks) only count from `ORES`.
- Shares four settings with Bobber, with Bobber's exact thresholds, so Bobber finds nothing to change while Glimmer's nodes part is on and has nothing to put back after fishing. Turning Glimmer's nodes off while fishing puts the originals back under Bobber (it re-applies only when its key state changes).

## Open
- Tabled by the user on 2026-12-05 with the trace still to run; committed as it stood on 2026-12-09 (README says unfinished). Pick up from here.
- First try in game (2026-12-04): the interact icon shows over a herb, but no sparkle. `/glimmer debug` (perhaps not while the icon showed) said: "softinteract" doesn't exist (no name, no GUID), no plate for it, 0 plates listed; Find Herbs known; every setting applied. If game objects get no plate an addon can see, the icon is drawn some other way and a sparkle can't be anchored. Next: a `/glimmer trace` near a herb, read from `GlimmerDB.trace`, and whether `/glimmer test` shows the texture.
- Not yet checked in game: where a plate's centre sits on the node, the sparkle's look and size, and the quest sparkles after a restart.
