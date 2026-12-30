# Arbiter

**Loot council, soft reserve and raid tools in one window, for WoW Forever.** Arbiter is the new name of **Arbiter Loot Council**, with **Arbiter Soft Reserve** and **Allemano Raid Tools** built in.

> **Beta (0.11.0-beta).** Everybody in the raid who should answer or vote needs Arbiter (or Arbiter Loot Council 0.8.1). `/alc versions` shows who has what.

## Moving over

- **From Arbiter Loot Council:** update as usual. Your council, history and settings come along. You will see a second folder, `ArbiterLootCouncil`: it has no code and is only there to read the old data. Keep it enabled until Arbiter has started once.
- **From Allemano Raid Tools or Arbiter Soft Reserve:** install Arbiter, keep the old addon enabled for the first start, then let Arbiter switch it off. Not moved: key bindings for mouseover marking and your own pictures for visual notes (copy them to `Arbiter\Images`).

## Loot council

When you become the master looter, Arbiter asks whether you use **Loot Council** or **Soft Reserve** in this raid.

1. The loot master opens a corpse. With auto loot on, Arbiter asks "Loot all?" and puts the items in your bags.
2. Start a session for one item or all of them.
3. Raiders answer BiS, Upgrade, Minor, Offspec or Pass (or your own buttons), with a note.
4. The council sees answers, notes, current gear and recent awards, and votes. Click a candidate for details, ctrl-click a second to compare.
5. The loot master awards: to a player, the disenchanter or the guild bank. Auto trade and a trade queue hand the items out.
6. Everything is in the history, which can be searched, exported and synced to the council.

Also: undo, pause, answer timer, auto-pass, sharing settings with another loot master, and recovery after a reload.

## Raid announcements
Write `IV` or `BoP` in raid chat and your raid frame glows with a voice call for druids and paladins; `123` asks for a summon. Words and sounds can be changed or switched off.

## Consume checker
See who had flask, elixirs, food and weapon oil at each boss pull, and report it to chat or Discord. Start a pull countdown or a ready check before the pull: the game hides buffs during the fight.

## Speed timer
Times the raid from the first pull to the last boss, with every boss kill against your best and the run before.

## Gear planner

Import your BiS list from a gear planner export (`OXM:`), or build one slot by slot from a list of blue and better items, with a second choice beside each. It is shown as a character frame with a check on what you have. In a loot session your response window marks those items, and the council sees **BIS** or **2ND** beside your answer. `/art bis`

## Soft reserve

Import your softres.it list as CSV. Reserved items show it in their tooltip. **Start SR** on an item runs a session with rolls: Arbiter picks the winners, handles ties and keeps the results.

## Raid tools

Raid notes and visual notes, raid check, ready check, pull and break timers, invites by guild rank or whisper keyword, raid groups from a pasted roster, marks, a pull log and a toolbar.

## Commands

`/arbiter` or `/arb` opens the window. `/alc`, `/asr` and `/art` have the commands you know. `/alc test` tries a loot session on your own.

## Something wrong?

Tell us on Discord (https://discord.gg/BvFrTKUAst) what you did, with the lines from `/alc debug log`, any error text and a screenshot.

Part of **Allemano Addons**. Uses the Ace3 libraries, ChatThrottleLib and LibStub (embedded), which have their own licenses.
