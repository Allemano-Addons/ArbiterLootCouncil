# Arbiter

Loot council, soft reserve and raid tools in one window, for WoW Forever. Part of Allemano Addons.

Arbiter holds everything of **Arbiter Loot Council** and **Allemano Raid Tools**, and of **Arbiter Soft Reserve**, and replaces all three.
It talks to players who still run them: loot sessions, notes and the rest work in a mixed raid.

## Opening it
- The launcher button: left-click opens Arbiter, right-click opens the loot menu.
- `/arbiter` or `/arb`. The old commands `/alc`, `/asr` and `/art` work as before.

## Moving over from ALC, ASR and ART
Leave the old addons switched on the first time you start Arbiter (for Loot Council that is the small `ArbiterLootCouncil` folder that comes with Arbiter). It copies their saved data (council,
award history, notes, rosters, settings) and asks to switch them off. Not moved: key bindings for
mouseover marking (set them again under Key Bindings) and your own pictures for visual notes
(copy them to `Arbiter\Images` and restart the game).

## Layout
`Loot/` is the loot council, `SoftRes/` soft reserve, `Raid/` the raid tools, `Shell/` joins them. Tests: `lua Tests/run.lua`.
