# Credits

**Arbiter** is part of Allemano Addons (https://allemano.org).

## How it is made

Designed, directed and tested by Allemano. Much of the code is written with AI assistance (Claude, by Anthropic) under that direction. Releases are tested in the game before they are published, and the changelog says what changed.

## Third-party code

Arbiter embeds these libraries in `Libs/`, unchanged:

| Library | By | License |
|---|---|---|
| AceAddon-3.0, AceComm-3.0, AceDB-3.0, AceEvent-3.0, AceSerializer-3.0, CallbackHandler-1.0 | Ace3 Development Team (https://www.wowace.com/projects/ace3) | BSD-style Ace3 license, see `Libs/LICENSE-Ace3.txt` |
| ChatThrottleLib (inside the AceComm-3.0 folder) | Mikk | Public domain |
| LibStub | Kaelten, Cladhaire, ckknight, Mikk, Ammo, Nevcairiel, joshborke | Public domain |

## Other loot council addons

Loot councils are a long-standing way of handing out loot in World of Warcraft, and addons such as RCLootCouncil are well known. The loot council part was written independently for Allemano's guild and is not a copy of any of them. The idea of an item strip along the council window, for example, is common to such addons.

## Item data

The items the gear planner lists (`Loot/Gear/ItemData.lua`) are generated from the game's own item table, exported through wago.tools. Item names are Blizzard Entertainment's.

## Art

The marks, logos and icons in `Media/` come from the Allemano brand library, made for this project.

## Not affiliated

World of Warcraft is a trademark of Blizzard Entertainment, Inc. This addon is not affiliated with or endorsed by Blizzard Entertainment.
