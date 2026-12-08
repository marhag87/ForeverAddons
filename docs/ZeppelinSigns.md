# ZeppelinSigns
The destination over each zeppelin master, so you can see which zeppelin goes where. Built 2026-12-08.

## Files
- `ZeppelinSigns.lua`: the whole addon. Table: `MASTERS` (NPC id → name, destination `to`, `map`, `x`, `y`), `BY_NAME`. Functions: `YardsOn`, `MasterDistance`, `UpdateSetting`; `MasterOf`, `NewSign`, `Attach`, `Release`, `AttachAll`; slash command.
- Test: `tests/zeppelinsigns_test.lua` (asserts).

## How it works
- The masters (Wowhead Forever NPC ids and positions, destinations checked on Warcraft Wiki 2026-12-08): Durotar tower Frezza 9564 → Undercity, Snurk Bucksquick 12136 → Grom'gol; Tirisfal tower Zapetta 9566 → Orgrimmar, Hin Denburg 3150 → Grom'gol; Grom'gol tower Nez'raz 3149 → Orgrimmar, Squibby Overspeck 12137 → Undercity. Each stands at the landing of their own zeppelin.
- Drawing over an NPC needs its nameplate, and friendly NPCs get one only with the `nameplateShowFriendlyNpcs` option (Settings, Nameplates, "Friendly NPCs"). The user doesn't use friendly nameplates, so the addon switches it on only near a master.
- `UpdateSetting` runs every second and on PLAYER_ENTERING_WORLD / PLAYER_REGEN_ENABLED. `MasterDistance`: `C_Map.GetPlayerMapPosition(map, "player")` scaled by `C_Map.GetMapWorldSize` gives yards to each master, one position per map (Forever uses the Classic map ids: Durotar 1411, Tirisfal 1420, Stranglethorn 1434). Flat distance, height ignored. Near means within `NEAR` (30 yd) of a master, until beyond `FAR` (35 yd). Per master, not per tower: the two at the Tirisfal tower stand about 45 yards apart.
- Arriving: once per stay, if the option isn't "1", the original goes in `ZeppelinSignsDB.saved` and the option goes to "1". Once per stay so that turning it off by hand there sticks. Leaving: `saved` goes back and is cleared. Never in combat (waits for the next tick or PLAYER_REGEN_ENABLED). A logout by a master leaves `saved` set, and it goes back at the first tick away from one.
- Signs: on NAME_PLATE_UNIT_ADDED, `MasterOf` matches the NPC id in `UnitGUID` (when readable), else `UnitName`. A master's plate (`GetNamePlateForUnit`; nil for forbidden plates) gets a pooled sign: a frame parented to the plate, BOTTOM at the plate's TOP + `SIGN_GAP` (4 px), with the destination in `GameFontNormalHuge`. NAME_PLATE_UNIT_REMOVED releases it. `AttachAll` at PLAYER_ENTERING_WORLD covers plates already there (a /reload at a tower). Blizzard's plates are only read and anchored to, never written.

## Interface
- `/zsigns`: the nearest master and the distance to them, whether you're near, the option's value and what's waiting to go back, then every nameplate with its token, name, GUID and sign.
- SavedVariables: `ZeppelinSignsDB = { saved }` (account-wide, like the option).

## Decisions (keep)
- Asked for by the user ("I keep forgetting which zepp goes where"; a symbol over the NPCs at the landings). The sign is the destination's name, since that is what you need to know.
- The friendly NPC option is switched on only within 30 yards of a master. The first build used 100 yards from the tower's middle; the user objected to nameplates being forced on ("Do not do that"), then, after a build without any switch showed nothing, asked for it back at 30 yards (2026-12-08).
- Signs on the masters' plates wherever they show, so someone who keeps friendly NPC plates on sees them without the switch.

## Confirmed in game (2026-12-08)
- The sign shows over a master's friendly NPC plate (seen on Nez'raz, well above the name, health bar and level).
- With friendly NPC plates off, a master gets no plate an addon sees, even with soft-target interact on (Glimmer's settings): no sign.
- The 30-yard switch works (the user: "Works").

## Open
- Alliance boats and the Booty Bay–Ratchet boat have no masters on the list.
