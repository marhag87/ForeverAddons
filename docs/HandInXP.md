# HandInXP
The experience waiting in your finished quests, on Blizzard's experience bar: after what you have, first the quests handed in in the zone you're in, then the rest. Built 2027-01-01.

## Files
- `HandInXP.lua`: everything. `ZoneMap`, `Finished`, `RewardXP`, `FinishedQuests` (the numbers), `FindBars`, `Fill`, `Refresh` (the bar), `Soon` (one update per burst of events), `/hxp`.
- No saved data and no settings.
- Test: `tests/handinxp_test.lua` (asserts).

## How it works
- Bar: four textures of ours (here and elsewhere, each in the rested and the normal colour) on each `StatusTrackingBarManager.barContainers[i].bars[Experience].StatusBar` (Blizzard has two places, each with its own experience bar; only one shows). BACKGROUND sublevel 2: above its background and the dim rested fill, below its own fill, the dividers, the text and the rested tick. Nothing is written into Blizzard's tables.
- Widths come from `UnitXP`/`UnitXPMax`, not the bar's animated value, so they jump to the new place while the bar catches up. Cut off at the end of the level.
- Finished: `C_QuestLog.IsComplete` or `ReadyForTurnIn`, or no objectives, no event under way and enough money (Blizzard's Classic rule for quests that only need a talk). Failed and hidden quests are left out.
- Experience: `GetQuestLogRewardXP(questID)`, the number the quest window shows. Missing reward data is asked for once (`RequestLoadQuestByID`).
- In the zone: the quest is on the zone's map (`C_QuestLog.GetQuestsOnMap`; a finished quest's icon is where it's handed in), or `GetQuestUiMapID(id, true)` is the zone (true leaves out steps on the way there). Zone: `GetBestMapForUnit`, from caves up to their zone. A city is its own zone.

## Decisions
- "They should adjust to rested or not" (the user): the colours change where the rested experience ends (`xp + GetXPExhaustion()`, where Blizzard puts its tick), in the middle of a part if need be. At first the whole was one or the other by `GetRestState`; the user corrected it ("The color should change after rested is over", 2027-01-01). The amounts don't change, as quest experience gets no rested bonus in Classic.
- Blizzard's lightest fill art, desaturated and coloured (`COLORS`), as its own colours are all taken by other bars. Kept in the bar's own hue but off it, to be told apart from the dim blue of rested experience.
- Nothing added to the bar's tooltip (the user has had added tooltip text taken out elsewhere). `/hxp` has the numbers.

## Open
- Confirmed in game by the user on 2027-01-01, rested and with little rested left: the parts on the bar and the colours changing where the rested experience ends. Not mentioned: that the zone is right in every case (`/hxp` lists each quest's), and that the amounts match what a hand-in gives.
