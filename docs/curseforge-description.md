# Arbiter

**Loot council, soft reserve and raid tools in one addon, made for WoW Forever.**

Arbiter covers the whole raid night: getting the raid ready, running it, and handing out the loot. One window, one launcher button, and every part you do not need can be left off.

> **Beta.** Things change quickly. Everybody in the raid who should answer or vote needs Arbiter, and it is best when everybody is on the newest version. The Versions page shows who has what.

## Loot council

Become master looter and Arbiter asks whether this raid uses **Loot Council** or **Soft Reserve**.

- **Auto loot** puts the corpse's items in your bags, after a "Loot all?" if you like.
- **Raiders answer** BiS, Upgrade, Minor, Offspec or Pass, or your own buttons, with a note.
- **The council sees** answers, notes, current gear and recent awards, votes, and compares two candidates side by side.
- **Award** to a player, the disenchanter or the guild bank. Auto trade and a trade queue hand the items out.
- **Two ways to the council:** answers arrive straight from the player as well as through the loot master, and the voting window says so when it knows one is missing.
- **History** you can search, export and share with the council.

Also: undo, pause, answer timer, auto-pass, adding an answer for somebody who is still waiting, and recovery after a reload.

## Soft reserve

Import your softres.it list as CSV. Reserved items say so in their tooltip. **Start SR** runs the rolls: Arbiter picks the winners, handles ties and keeps the results.

## Gear planner

Import your BiS list from a gear planner export or from WoWSims, or build it slot by slot, with a second choice for each. In a loot session your items are marked, and the council sees **BIS** or **2ND** beside your answer.

## Before the raid

- **Raid inspect:** everybody's gear in one table, with missing enchants and empty slots. Players are read one at a time, only while the page is open and never in combat.
- **ForeverAuras check:** who has the same auras as you, and which version.
- **Raid check and ready check:** flasks, elixirs, food, weapon oil, durability.
- **Consume reminder:** click the consumables in your bags to use them, and keep a list of what you should carry.
- **Notes and visual notes**, invites by guild rank or whisper keyword, raid groups from a pasted roster, and ready-made macros.

## During the raid

- **Raid cooldowns:** who has what ready. Click a player to ask for Innervate, Blessing of Protection or Power Infusion.
- **Raid announcements:** write `IV`, `BoP` or `123` in chat and the right raid frame glows, with a voice call.
- **Mana Watch:** the healers' mana as bars, icons or text.
- **Speed timer:** the raid from first kill to last boss, with downtime and every boss against your best.
- **Consume log:** who had what at each pull, to chat or Discord.
- Pull and break timers, marks and a pull log.

## Quality of life

Resize the game's windows, make the guild and group finder lists taller, filter Looking For Group by role, see all of a vendor's items at once, and drag everything Arbiter shows into place with **Move windows**.

## What WoW Forever does not allow

Addons get no combat log, much is hidden during fights, and addon messages are blocked in boss fights. The pages affected say so, and Arbiter catches up when the fight is over.

## Commands

`/arbiter` or `/arb` opens the window. `/alc`, `/asr` and `/art` work as before. `/alc test` tries a loot session on your own.

## Coming from the old addons

Arbiter replaces **Arbiter Loot Council**, **Arbiter Soft Reserve** and **Allemano Raid Tools**.

- **From Arbiter Loot Council:** update as usual. Council, history and settings come along. A second folder, `ArbiterLootCouncil`, appears: it has no code and only reads the old data. Keep it enabled until Arbiter has started once.
- **From Allemano Raid Tools or Arbiter Soft Reserve:** install Arbiter, keep the old addon enabled for the first start, then let Arbiter switch it off. Not moved: key bindings for mouseover marking, and your own pictures for visual notes (copy them to `Arbiter\Images`).

## Something wrong?

Tell us on [Discord](https://discord.gg/BvFrTKUAst) what you did, with any error text, a screenshot and the lines from `/alc debug log`.

Part of **Allemano Addons**. Uses the Ace3 libraries, ChatThrottleLib and LibStub (embedded), which have their own licenses.
