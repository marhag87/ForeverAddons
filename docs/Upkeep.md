# Upkeep
Paladin seal duration bar, plus one row of clickable reminders for anything you should keep up (blessings, weapon enchants, class self-buffs, gathering tracking, experience food, sleeping bag). Other addons add their own reminders to the same row. Named SealTimer until 2026-11-17.

## Files
- `Upkeep.lua`: the whole addon. Config tables at the top: `SELF_BUFFS` (per class token: `DRUID`, `MAGE`, `PALADIN`, `SHAMAN`, `WARRIOR`, plus `ALL`), `TARGET_BUFFS` (per class: `MAGE`, `PRIEST`, `DRUID`), `WEAPON_ENCHANTS` (per class, only `SHAMAN` filled in), `BLESSING_SPELLS`, `UTILITY_BLESSINGS`. Sections in order: seal bar (`UpdateSeal`, `PlaceBar`), blessings (`ReadBlessings`, `Castable`), button rows (`NewButtonRow`, `LayoutRow`, `RowAdd`/`RowRemove`, `Sync`, `DrawPlainRow`, `Style`), public API, own reminders (`BlessingReminder`, `WeaponReminders`, `SelfBuffReminders`, `XPReminders`, called from `UpdateSelf`), target row (`targetBuffs`, `SeedTargetBuffs`, `ReadTargetBuffs`, `TargetBuffReminders`, `UpdateTarget`), driver (`OnCast`, `Every`, `Debug`, event frame).
- Mock tests: `tests/upkeep_*_test.lua` cover rows in and out of combat, food, sleeping bag, Shaman enchant, Redgill, resting and mounted, counts and late-loading food (`nocache`, `nospell` modes, and a no read again at a bag change), and class self buffs read from auras (`upkeep_selfbuff_test`, modes `mage`, `paladin` and `druid`; the paladin mode also covers `KeepBuff`; mode `target` covers the target row for players, NPCs and pets; modes `magetarget`, `druidtarget`, `priesttarget` cover class buffs on a target).

## How it works
- Polling: `Every(0.05, UpdateSeal)`, `Every(0.1, UpdateSelf)`, `Every(0.1, UpdateTarget)`. Each runs on its own OnUpdate frame, so an error in one can't stop the others.
- Events only reseed or re-lay-out: `PLAYER_LOGIN` (places the bar and rows, then `SeedKnown`, `SeedWeaponEnchants`, `SeedSelfBuffs`, `SeedXP`), `SPELLS_CHANGED`, `BAG_UPDATE_DELAYED`, `PLAYER_UPDATE_RESTING`, `PLAYER_REGEN_ENABLED` (lays out rows marked `dirty` and redraws in the same frame, so a plain icon never shows beside its new button).
- Each update builds a list of wanted entries (`{id, icon, click, item|spell|tooltip, glow, desaturate}`) and `Sync`s it into `selfRow` or `targetRow`. `selfOwned`/`targetOwned` record which ids each source added.
- A row holds `SecureActionButtonTemplate` buttons (`RowButton`) for laid-out entries, and a plain-icon row (`selfPlain`, `targetPlain`) for entries waiting for combat to end (`Pending`). The order is first come first placed (`row.order`): buttons first, plain icons after them (`ShiftSelfPlain`).
- `RowAdd` only lays the row out again for a new id, a changed click (`SameClick`) or a change in resting visibility. Icon, tooltip and glow are read live by `Style`. A reminder removed in combat dims (`e.removed`) until combat ends, and adding it again before then brings it back.
- Casts: `UNIT_SPELLCAST_SENT` records the castGUID in `sentCasts`, and only a matching `UNIT_SPELLCAST_SUCCEEDED` calls `OnCast`. That starts timers for seals, self-buffs, enchants and blessings on yourself, for when auras can't be read.
- The last trusted reading is carried forward until it expires: `lastKnown` (blessings), `selfBuffs[i].state`, `weaponState[slot]`. `nil` means never read, and then nothing shows, because absence is unproven.

## Interface
- `/upkeep` previews the seal bar (a fake 30 s seal, `FALLBACK_DURATION`). `/upkeep debug` prints known blessings, auras with their ranks, last readings, weapon tooltips and enchant buttons, self-buffs, the consumables in your bags with their experience verdict, experience buffs, Well-Rested stacks, and every reminder id with its state.
- No SavedVariables, key bindings or addon messages. The blessing and enchant to suggest (`lastMine`, `lastWeaponOption`) are learnt again each session.
- The global `Upkeep.AddReminder(id, info)` takes a string id, and adding the same id again updates it. `Upkeep.RemoveReminder(id)` removes one. `info` fields:
  - `icon`: a texture path or file id.
  - `click`: secure action attributes, copied. Without it, a click does nothing.
  - `item`: shows that item's tooltip, and a count if it stacks.
  - `spell`: shows that spell's tooltip.
  - `tooltip`: plain text, used only when there's no `item` or `spell`.
  - `glow = false`: stays unlit in combat.
  - `desaturate = false`: full colour, unlit.
  - `resting = true`: still shows in rested areas and while mounted.
- `Upkeep.KeepBuff(spellId, wanted)` switches a self buff on or off. A `SELF_BUFFS` entry marked `optional = true` (only Righteous Fury) reminds only while asked. Any other spell id gets a new one-rank optional entry (`AddSelfBuff`, `SeedSelfBuff`). Turning off an entry that isn't optional does nothing. Defined after `SelfBuffReminders`, because it needs the self-buff locals.
- Callers: Bobber (`Bobber.lure`), Tandem and TalentPath, all with `resting = true`. They declare `OptionalDeps: Upkeep` and check `Upkeep and Upkeep.AddReminder` first. Tandem also calls `Upkeep.KeepBuff` for its set buff, after checking that it exists (2.22+). Upkeep's own ids start with `Upkeep.`.

## Decisions (keep)
- Reminders grow rightwards from the seal bar's top-left corner (this was flipped from leftwards on 2026-11-22). `selfRow` is anchored to the player health bar, never to `bar`, so the seal bar can still show and hide in combat. `PlaceSelfRow` repeats `PlaceBar`'s arithmetic, so change both together. Only the plain-icon row is anchored to `bar`.
- Target row: a child of `TargetFrame`, starting at its top-left (`TARGET_X`, `TARGET_Y`), hidden in combat by the state driver `[combat] hide; show`. It shows one button per blessing a cast of yours would add, and none if one of yours is already there. Duration is ignored; icons are full colour and unlit. Freedom, Protection and Sacrifice never count. Only for players (`UnitIsPlayer`; a secret answer counts as no): a friendly NPC can be assisted too, and 2.22 offered blessings to quest givers and guards (reported 2026-11-28, fixed in 2.23). Pets are left out as well: on Forever they can't take a blessing (the user, 2026-11-28). Confirmed in game 2026-11-29.
- Class buffs on the target (2.24, the user asked for every class's buffs "just like paladin blessings"): `TARGET_BUFFS` per class, shaped like `SELF_BUFFS` sets (the single-target spell first, its group version after, which counts as up). One button per entry the target lacks, or has at a lower rank of the same spell than you know; a click casts the first spell of the set you know at your best rank on the target. Same rules as blessings: players only, hidden in combat, unlit. Picked: Mage Arcane Intellect; Priest Fortitude, Divine Spirit, Shadow Protection; Druid Mark of the Wild, Thorns. No entries for Shaman, Warrior, Rogue, Hunter, Warlock (no long buffs for others in Classic; Unending Breath and Detect Invisibility are situational). Forever-only class buffs, if any, aren't listed. Confirmed in game 2026-11-30. A too-high rank on a low-level target may fail (blessings work the same way).
- In rested areas (`IsResting`) and while mounted (`IsMounted`, a secret value counts as not mounted), reminders on both rows hide but are kept: `Resting()`, polled by `UpdateResting` each refresh. `resting = true` opts a reminder out. The seal bar is unaffected.
- No class enchant reminder for a fishing pole in the main hand: the pole wants a lure, which is Bobber's reminder.
- Experience food: you only count as fed with a "Well Fed" buff whose tooltip says "xperience". Well-Rested and Camp Benefits mention experience too, and counting them was a bug. Food that mentions "Fishing Skill" (Filet of Redgill) is kept for fishing; the user chose this. The pick is the highest item level, then the biggest stack.
- Sleeping bag: offered when it's off cooldown and Well-Rested is missing, under `BAG_STACKS` (3) or under `BAG_EARLY` (10 min) left.
- Glow is only for real gaps. Early warnings (`early`; Shaman imbues warn 5 min ahead), experience food, the sleeping bag and target blessings stay unlit. The experience reminders don't come or go during combat.
- A lower rank than you know counts as missing; a rank that can't be read doesn't, so it never nags without reason.
- Self-buff clicks carry `unit = "player"`, so Arcane Intellect lands on you even with a friendly target.
- Mage (2.21): Arcane Intellect, where Arcane Brilliance or another mage's cast also counts, and one armor: Ice, Frost or Mage Armor. The user asked for "a mage shield that behaves like Lightning and Water Shield". Forever's mage trainer list (WhatsTraining `Classes/Camelot/Mage.lua`) has no kept-up shield, so the armors are it. Ice Armor is listed first, so it's suggested over Frost Armor, but Frost Armor already up still counts.
- Righteous Fury (2.22): `optional`, with `early = 5 * 60` (the user's choice). A Ret paladin wants it only while tanking for their own characters, so Tandem decides when (`/tandem buff`). ThreatGap's `auto` view already turns to tank when it sees the aura.
- Druid (2.25, the user asked for Mark of the Wild and Thorns on their own row): Mark of the Wild, where Gift of the Wild or another druid's cast also counts, timed at 30 min after a cast in combat; and Thorns, 10 min. The click casts on you.
- Paladin aura (2.21): any of the seven, as one entry. `mine = true`, so another paladin's aura on you doesn't count (`CastByOther` reads the aura's source). `duration = 0`, since an aura doesn't run out: a cast in combat sets an expiry of 0, as an aura reads.

## Gotchas
- The spellbook can't be enumerated. Every rank is listed by spell id (lowest first, so a position is a rank) and checked with `IsSpellKnown`, falling back to `IsPlayerSpell` for rune spells such as Water Shield 408510. A new spell needs its ids added to the tables.
- `AurasTrusted`: in combat, no scan is believed. Out of combat, a scan of your own buffs is believed only if it read as many as `BuffFrame` shows (`ShownBuffCount`).
- `GetWeaponEnchantInfo` reports no enchant on this client. Enchants come from lines on the weapon's tooltip (`TooltipEnchant`; `RankAfterName` reads "2", "II" or nothing). In combat they come from `BuffFrame`'s TempEnchant buttons (`EnchantButton`), which can't tell your enchant from a whetstone. `OnCast` assumes an enchant lands on the main hand.
- `UNIT_SPELLCAST_SUCCEEDED` for "player" also brings other players' seal casts and procs such as Seal of Command's hit (20424). Keep the `sentCasts` filter.
- English text is matched in several places: "Seal of", "Blessing of", enchant prefixes, "xperience", "Use:", "Fishing Skill", "Well Fed", "Well-Rested", "Cozy Sleeping Bag", and times such as "(N min)".
- Food text loads in the background. `UseText` asks for the item and spell data and returns false until it's there. `GetItemSpell` can also return nothing for a cached item whose spell hasn't loaded, so `XPVerdict` doesn't judge food that has neither a description nor a "Use:" line. `SeedXP` looks again every 3 s, up to `XP_RETRIES` (5) times. `xpFoodOf` keeps a yes for the session; a no is read again at every look (each bag change). Before 2.19, a too-early read marked food as giving no experience for the session (seen on a Shaman at 59).
- Counts show only for items that stack (`Stacks`, which is nil until the item loads), and as "*" above 9999.

## Open
- Untested in game: sleeping-bag stacks and early warning, rested-area hiding (mounted hiding works), the Druid self buffs (2.25), including a click while in Cat or Bear Form. The target-frame blessing buttons on a Paladin work (2026-11-29, players only).
- `WEAPON_ENCHANTS.ROGUE` (poisons) is a commented-out stub with no item ids, though the file's header mentions Rogue poisons.
- `/upkeep`'s preview shows nothing on a non-Paladin, because `UpdateSeal` hides the bar.
