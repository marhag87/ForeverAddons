# ForeverAddons

Small one-off World of Warcraft addons, mostly for WoW: Forever. Each folder is one addon, apart from `docs` (notes for working on the code, with [CLAUDE.md](CLAUDE.md)) and `tests` (mock tests run outside the game).

| Addon | What it does |
| --- | --- |
| [AccountLink](AccountLink) | Pairs your accounts for multiboxing (two or more; `/alink pair` pairs with everyone in your party) and keeps other addons' data about your characters in step between them while they're online, in the same group or not. An account that was offline catches up from any of the others. SyndicatorSync and CraftTimers use it. |
| [AvailableQuestsMap](AvailableQuestsMap) | Puts a "!" on the world map wherever a quest giver has a quest you can pick up right now and lists those quests in the giver's tooltip, using QuestieDB's data. |
| [Bobber](Bobber) | Lets you fish with the jump key: with a fishing pole in hand and standing still, it casts Fishing and then reels in the catch. Moving, swimming or in combat it jumps as usual. With Upkeep, a clickable reminder to put a lure on the pole. |
| [CombinedBagOrder](CombinedBagOrder) | Keeps your last bag sort at the bottom of Blizzard's combined bag so new loot fills in from the top. With Syndicator it shows the gold of your characters on this realm and faction on the bag, with all your gold by realm and faction when you hover it (long lists cut short; click for all), and adds a bank button that shows any character's saved bank in a copy of the bank window. |
| [ComboPlate](ComboPlate) | Shows your combo points on your target's nameplate, in a row above its name, with the game's own combo point gems: each appears, with the game's animation, as you build its point, and empty places show nothing. Forever's settings have nothing like it. Needs enemy nameplates on. |
| [CraftTimers](CraftTimers) | Tracks profession cooldowns (transmutes, Mooncloth, Salt Shaker, Dedicated Study) for all your characters behind a minimap button that flashes when one is ready; a click lists them with time left. With AccountLink, your other account's characters too. |
| [GatherReference](GatherReference) | Shows Wowhead's herb, ore and treasure node locations on the world map and minimap. |
| [Glimmer](Glimmer) | Puts the game's gathering sparkle on the herb or vein you're near (for professions you have), and switches on the game's sparkles for quest objects. Unfinished: the herb and vein sparkle hasn't shown in game yet. |
| [HandInXP](HandInXP) | Shows on the experience bar what you'd get for handing in your finished quests: a bright part for the ones handed in in the zone you're in, a darker one for the rest. Blue-green as far as your rested experience goes, pink after that. `/hxp` lists the quests. |
| [PartyOrder](PartyOrder) | Reorders Blizzard's raid-style party frames when you hold Ctrl+Alt and drag one party member onto another. |
| [Provisions](Provisions) | Keeps track of your raid consumables: what's in your bags and which buffs are on you, and for how long. You make the list yourself; drag the lines into order. A minimap icon opens it, or, with a right click, a shopping list: a click on a line searches the auction house, and what you've bought is off the list before you collect the mail. With Upkeep, the first five that are missing or running out show as clickable reminders between pulls. With Syndicator, it shows what your other characters have. |
| [RideBell](RideBell) | For summon sellers using the Wuber addon: its alert character, the one on your other account, hears about new summon requests only, not about every invite, payment and button, shows them without the alert counter, and takes the banner away once you invite them. Install it on both accounts. |
| [SideCombatText](SideCombatText) | The game's own scrolling combat text (hits and heals on you, auras gained and lost, dodges, power gains, entering combat) moved off to the side, otherwise as Blizzard's: same messages, look, timing and Options > Combat choices. By default it sits 30% of the window's width right of the usual spot and 15% of its height up, so it follows the window's size; `/sidetext offset X Y` changes that. Lines longer than about 20 letters end in "..." (`/sidetext width`), which keeps long healer names on screen. |
| [SyndicatorSync](SyndicatorSync) | Shares Syndicator's inventory data between two paired accounts in real time, for dual-boxing. Needs AccountLink. |
| [TalentPath](TalentPath) | Follows a Wowhead talent order: paste a talent calculator link for each spec and the talent window marks the next talents to take, going by points spent rather than level. It warns you instead if your talents leave the order. With Upkeep, the next talent also shows as a reminder. |
| [Tandem](Tandem) | Helps you dual-box: sets of your characters on different accounts find each other at login, group up, switch to free-for-all loot and turn the sound off on all but the main. With Upkeep it adds clickable reminders to focus the main, to cast a login spell such as a stance, and to keep a buff such as Righteous Fury up while you play your set. |
| [ThreatGap](ThreatGap) | Shows threat on enemy nameplates: a coloured strip on every mob and your exact threat lead or headroom on your target, with tank and non-tank views. `/threatgap number` hides the number. |
| [TrinketQueue](TrinketQueue) | Shows your two trinket slots in a small frame of their own. A click or a key binding uses a trinket, and hovering a slot shows an arrow that lists the trinkets in your bags in a column going up: the one you pick goes on as soon as you're out of combat. Shift-drag to move; dropped near an action bar it hangs from that bar, so it stays beside it whatever the window size or Edit Mode layout. `/trinketqueue always on` shows it on characters without trinkets too. |
| [Upkeep](Upkeep) | Shows a duration bar for a Paladin's seal and reminds you of missing blessings, weapon enchants (for a Rogue, every poison in your bags: left click for the main hand, right click for the off hand), class self-buffs, class buffs your friendly player target lacks (blessings, Arcane Intellect, Fortitude, Mark of the Wild), Find Minerals or Find Herbs, and below the level cap of food that adds experience and a Cozy Sleeping Bag. A click on a reminder casts what's missing, and each shows its tooltip; one for something about to run out sweeps the time left like a cooldown; in inns and cities, and while mounted, the ones for you stay hidden, but not the ones for your target (`/upkeep rested show` keeps them up in inns and cities). Other addons can add reminders to its row, or to a group after it that hides in combat. |
| [ZeppelinSigns](ZeppelinSigns) | Shows where each zeppelin goes over the zeppelin master at its landing. Friendly NPC nameplates, which it needs, are switched on only while you're within 30 yards of a zeppelin master. |

## Installing

The game loads the addons straight from this repo through directory junctions, so there is only one copy to edit. To add one, run this in a Command Prompt with your own paths:

```bat
mklink /J "<WoW folder>\_forever_\Interface\AddOns\Upkeep" "<this repo>\Upkeep"
```

CombinedBagOrder also works on retail; link it into `_retail_\Interface\AddOns` the same way.

## License

MIT; see [LICENSE](LICENSE). The libraries bundled in `Libs` folders (LibStub, CallbackHandler, HereBeDragons) keep their own licenses.
