# RideBell
Limits Wuber's alert character to new summon requests. Built 2026-12-30: the user sells summons on a side account with game sound off, tried Wuber's alert character for a banner on the main, and got one for every action. Wuber (third-party, GPL-3.0, 2.9.30 at the time) has no setting for it.

1.1.0 (same day): no alert counter on the alert character (user: only the big banner).

1.2.0 (same day): inviting the rider takes the banner away (user: no second click in the other window).

## Files
- `RideBell.lua`: the whole addon. The `DR.BellAlert` wrapper, the `DR.Ring` replacement, `Announce`, `IsChatter`, two Wuber listeners.
- Test: `tests/ridebell_test.lua` (asserts; a stand-in for Wuber).

## How it works
- Needed on both accounts: the filter works on the driving one (the sender), the banner part on the alert character's. Loads after Wuber (`Dependencies`), reaches it through its one global, `Wuber`.
- `Wuber.Drive.Ring(text, force)` is the only way anything reaches the alert character. It's replaced: only texts starting with "Test from " pass (Wuber's Test). `Announce` calls the original, which keeps Wuber's own checks (alert character set and reachable, driving open or riders listed, pacing).
- `DRIVE_REQUEST` (a request by whisper, public chat or Wuber) and `DRIVE` (the list changed; `Wuber.Drive.customers` is scanned for `lead`/`queued`/`invited`) → `Announce`. The scan is what catches possible buyers from public chat, which Wuber only lists as leads.
- `rung` (weak, per rider record) = one ring per ride, cleared at state `done`; `rungAt` (per player) = quiet for `AGAIN` (120 s). Only marked when the original returned true, so a request made while the alert character is offline rings at a later list change.
- Sources: `public`, `whisper`, `wuber`. Not `manual`, `group`, or `relay` (another crew window rings for those).
- A whispered lead rings only if `Wuber.Drive.Classify` calls it a request or a price question: Wuber lists anyone who whispers an open driver.
- Alert character: `BellAlert` is wrapped to call `Wuber.Drive.BellClear` right after each alert (what clicking the counter does: count 0, box hidden), and once at login for a saved count.
- Banner away on invite: the driving side keeps `last`, the alert it sent last (the one the banner shows). When that rider is handled it sends `Invited - ` plus the alert's text up to the name, through the same `DR.Ring`, so it can't overtake the alert. The alert side calls `Wuber.Drive.BellDismiss` if its banner starts with that text. Nothing is sent after `BANNER` (65 s; Wuber hides it after 60), or for an older alert whose banner was replaced.
- Handled = `invited`/`joined` unless `autoInvited` (Wuber invited them by itself, so you haven't seen them yet), and every later state. A rider already handled doesn't ring any more either.

## Decisions (keep)
- A filter on the sender, not on the alert window: the sender knows the rider's state, the alert window only gets text.
- Own addon rather than a patch: third-party addons aren't edited, and updates would undo it.
- The note travels as an alert, not on a channel of our own: Wuber's trust, pacing and offline checks come with it. An alert side without 1.2.0 shows it as a banner.
- No settings: disabling the addon gives every alert back. If Wuber loses a function used here, the addon does nothing.

## Open
- Confirmed in game 2026-12-30: only the request alert arrives, and the banner goes away on invite (1.2.0). The hidden counter wasn't reported on separately.
- Without the counter, a banner that was missed (it stays a minute) leaves only its chat line.
- It uses Wuber's internals (`Drive.Ring`, `Drive.BellAlert`, `Drive.BellClear`, `Drive.BellDismiss`, `Drive.customers`, `autoInvited`, `Drive.Classify`, `Listen`), so a Wuber update can break it: check these first. Read against 3.0.1 on 2026-12-30: all there.
- With RideBell on, "the game blocked ..." and "Click the summoning portal" don't reach the alert character either.
