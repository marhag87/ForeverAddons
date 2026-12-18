# ComboPlate
Your combo points on your target's nameplate, with Blizzard's own combo point gems in a row just above the mob's name. Built 2026-12-18, when the user started a rogue and a druid.

## Why an addon
- Forever's settings have no option for it. `Blizzard_NamePlates.toc` (forever branch) loads `Blizzard_ClassNameplateBar_Rogue` and `_Druid` with `[ExcludeLoadGameType camelot]`, and Forever is "camelot".
- Retail's `NamePlateDriverMixin:SetupClassNameplateBars` only ever hangs class bars on the player's own plate.
- Forever's only combo point display is `ComboFrame` (`Blizzard_UnitFrame/Camelot/ComboFrame.lua`): five `RogueComboPointTemplate` gems at scale 0.6 in a ring round the target portrait. It shows at more than 0 points and lights them from `GetComboPoints("player", "target")`.
- Forever keeps combo points on the target, Classic style. Its `TargetBoundComboPointBar` also listens to `COMBO_TARGET_CHANGED`, which fires when points move to a new target without a power event.

## Files
- `ComboPlate/ComboPlate.lua`, the whole addon:
  - The gems: `NewGemBar`, `CreateGems`, `SetLit`, `Detach`, `HealthBar`, `Attach`, `PutOut`, `ShowBars`, `Clear`.
  - Reading the points: `BuildsPoints`, `MaxPoints`, `TargetPlate`, `Update`, `SafeUpdate`.
  - Then the events and `/comboplate`.
- Test: `tests/comboplate_test.lua` (asserts).

## How it works
- **The gems.** One frame (`gems`) at scale 0.48 (80% of the portrait ring's 0.6, the user's choice) holds five `RogueComboPointTemplate` gems. Gems past `UnitPowerMax("player", ComboPoints)` (at most 5) are hidden.
- **When it's made.** Only when there's something to show, so other classes get no frames.
- **Placement.** The frame is parented to `C_NamePlate.GetNamePlateForUnit("target")` at the plate's frame level + 20.
  - The row's BOTTOM is pinned to the TOP of `UnitFrame.name`, `GAP` (2 plate units) above it. A plate without a name gets the row `NO_NAME_GAP` (14) above the health bar's TOP instead.
  - Each gem's LEFT is pinned to the row's LEFT, a gem (`POINT_SIZE`, 20) plus `SPACING` (4, Blizzard's bar spacing) further right per gem. `CreateGems` pins them once.
  - `Update` makes the row as wide as your maximum's gems and gaps, so it stays centred over the name with the empty places on the right.
  - Offsets are in the row's own units, so plate units are divided by the scale.
  - At scale 0.48 the row is about 56 plate units wide and 10 high.
  - What else sits there: see "The nameplate is full" below.
- **Following the plate.** The gems stay on the target's plate while hidden, so the first point on a new target animates.
- **Plates going away.** `NAME_PLATE_UNIT_REMOVED` lets go of the plate it's on (compared by frame, never with `UnitIsUnit`).
- **Plates reused.** Every `NAME_PLATE_UNIT_ADDED` re-checks the target's plate, so a plate reused for another mob drops the gems even if the removal was missed.
- **Readable count.** Shown when it's above 0, whatever your class or form, as `ComboFrame` does. Gems light left to right.
  - Only lit gems show (the user's choice, 2026-12-18). A gem is shown as it lights. Below its point, `PutOut` puts it out at once and hides it, so it starts from empty and animates again when it next lights.
  - Power events use `SetActive`, which plays Blizzard's slash animation from the empty look to the lit one.
  - Target change, a plate coming into view and `PLAYER_ENTERING_WORLD` use `SetActiveNoAnimation`.
  - At 0 every gem goes out and the frame hides.
- **Secret count.** `GetComboPoints` is `SecretWhenUnitPowerRestricted`. The docs (`SecretPredicatesDocumentation.lua`) say this is secret unless the power type is flagged never secret, and don't list which types are. For a secret count:
  - The gems are hidden. Each place has two StatusBars, children of the frame, centred on its gem (`NewGemBar`): the rim (`uf-roguecp-bg`, a lit gem's background) and over it the red stone (`uf-roguecp-icon-red`). Each is the atlas's own size (`C_Texture.GetAtlasInfo`) with range i-1 to i, fed the secret count. Full from i points, the two draw a lit gem without its shadow; below that they're empty and draw nothing, so empty places stay blank here too.
  - Bars past the maximum stay hidden. Frame levels are set in `Attach`: gems at the frame's level + 1, rims + 2, stones + 3.
  - `SetValue` and `SetMinMaxValues` take secrets (`AllowedWhenTainted`). `SetStatusBarTexture` takes atlas names, as Blizzard's cast bar does.
  - Nothing animates.
  - The bars are fed whenever `BuildsPoints()` holds (a rogue, or a druid with `GetShapeshiftFormID() == 1`) and the target is attackable or that's secret too; 0 shows nothing.
- **Events.**
  - Update: PLAYER_ENTERING_WORLD, PLAYER_TARGET_CHANGED, NAME_PLATE_UNIT_ADDED, COMBO_TARGET_CHANGED and UPDATE_SHAPESHIFT_FORM.
  - Update for "player" only, via `RegisterUnitEvent`: UNIT_POWER_FREQUENT, UNIT_POWER_UPDATE and UNIT_MAXPOWER. Events whose plain power token isn't "COMBO_POINTS" are skipped; a secret token updates.
  - All are registered through pcall.
- **Errors.** `Update` runs in pcall. The last error is kept for `/comboplate` and never printed unasked.

## Interface
- `/comboplate` prints what it last read: the count (or "hidden"), whether it has been readable, hidden or both since login, whether the target has a plate, whether the gems show, and the last error. No settings, no saved variables.

## Decisions (keep)
- Blizzard's own gem template, so it looks like the game's. Scale 0.48: 80% of the portrait ring's 0.6, as the user asked 2026-12-18.
- In a row just above the name, where it started. The user tried every other free-looking spot on 2026-12-18 and came back to this one:
  - Under the health bar, overlapping it by 10%: collided with the target's cast bar and its spell name.
  - A ring round the level pill (two above, one right, two below): too spread out.
  - Round the pill's top right corner (three across, two down): the crowd control timers (Gouge and the like) show right of the pill.
- Never write into Blizzard's tables. `RogueComboPointMixin:SetActive` fills in the shared `RogueComboPointTransitions.transitions` on first use. `ComboFrame:OnLoad` fills it in at login, before addons load. `SetLit` uses `SetActiveNoAnimation` (which doesn't touch the table) until it exists.
- Readable counts follow `ComboFrame` exactly (no class or form check), so the plate and the portrait ring always agree.

## The nameplate is full
Read this before putting anything else on a Forever nameplate. Every side of an enemy NPC's plate is already taken, and ComboPlate found that by trying each one. From `Blizzard_NamePlates.xml`, `Blizzard_NamePlateUnitFrame.lua`, `Blizzard_NamePlateAuras.lua` and the Camelot `Blizzard_NamePlateConstants.lua`, forever branch:
- **Above the name:**
  - ComboPlate's row, centred.
  - Your own debuffs on the mob (`AurasFrame.DebuffListFrame`), only those the game flags for nameplates. A row of 25-unit icons (`AURA_ITEM_HEIGHT`), growing right from the health bar's left end, up to 12 and wrapping after 10. It sits `nameplateDebuffPadding` above the name, or above the health bar when the name is drawn inside it. It shows when `nameplateEnemyNpcAuraDisplay` has its Debuffs bit set.
  - In name-only mode, the raid target icon, 10 above the name.
- **Right of the health bar:**
  - The level pill (`PlayerLevelDiffFrame`, 28 wide, 5 out from the bar, 3 above to 2 below it) and its yellow target border, 3 to 4 units past its edges.
  - 5 further out (more with the classic level frame), the crowd control timers (`CrowdControlListFrame`: Gouge, Sap and the like, up to 2). On enemy players, the loss-of-control icon (30 units) goes there too.
- **Left of the health bar,** right to left: the raid target icon, the elite/rare icon (`ClassificationFrame`, 20 units), and the mob's buffs worth knowing (stealable or important, up to 2).
- **Under the health bar:** the cast bar (16 high) and the spell's name.

What's left is small: a few units round the name, or the inside of the health bar.

## Open
- Seen in game 2026-12-18: lighting, animation, scale, and every placement listed in Decisions.
- Still to check:
  - your own debuffs beside the gems: the debuff row grows right from the bar's left end, so from about the third debuff (at the default size) it reaches the row's left end, and the gems draw over it. It depends on which Classic debuffs the game flags for nameplates. If it clashes, the gems could sit above the debuff row instead;
  - whether the count is readable in combat (`/comboplate` says);
  - druids in and out of Cat Form;
  - the hidden-count bars, if counts turn out secret.
