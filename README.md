# Bloodletter

A live damage meter for **Age of Conan**, in a window inside the game. It shows damage, healing, damage taken, deaths and buff uptime for you, your group and your raid.

No overlay, no extra program, no injection. Drag the files into your game folder, log in, and it runs.

**[Download the latest version](https://github.com/Dwordis/Bloodletter/releases/latest)**

![Four Bloodletter windows: damage, healing, one player's abilities and damage taken](screenshots/overview.png)

*The pictures show real fights with invented player names. They are drawn by the project's preview tool, so small details can look different in game.*

## Features

- **Live:** updates about every 0.3 seconds. You can slow it down in steps of 0.1.
- **Group and raid:** everyone whose hits are in your combat log, with class symbols and colors.
- **Details:** click a player for their abilities, then an ability for casts, hits, crits, misses, average, lowest and largest hit.
- **Damage taken:** see which ability of which attacker hit you, and how often.
- **Buff uptime:** how much of the fight each buff was up on each player, and who cast it.
- **Fight history:** pick the current fight, one of up to 25 earlier ones, or overall from a list.
- **Up to four windows:** for example damage in one and healing in another. Each keeps its own view, place and size.
- **Export:** send the numbers to group, raid, guild or say as a link. The others do not need the addon to open it.
- **Settings:** name, update speed, bar height, font size, and opacity of the background and title bar.

| Abilities, colored by damage type | One ability |
| --- | --- |
| ![A player's abilities](screenshots/abilities.png) | ![Numbers for one ability](screenshots/ability.png) |
| **Healing** | **Damage taken** |
| ![A player's healing](screenshots/healing.png) | ![Damage taken by ability and attacker](screenshots/taken.png) |

| Buff uptime | Picking a fight |
| --- | --- |
| ![Buff uptime of one player](screenshots/buffs.png) | ![The list of fights](screenshots/fights.png) |

![The settings panel](screenshots/settings.png)

## Install

1. Close the game.
2. Download `Bloodletter.zip` from the [latest release](https://github.com/Dwordis/Bloodletter/releases/latest).
3. Drag everything in the zip into your Age of Conan folder, the one with `AgeOfConan.exe`.

Log in with a character and the meter is on the right side of the screen. The first time, a short welcome explains it.

Windows should not ask to replace anything. If it does and you never had Bloodletter, another mod uses the same file. Say no, because the two have to be merged by hand.

**Updating:** replace the files, and delete `Data\Gui\Customized\Modules.bxml`.

**Removing:** delete the files you copied, and `Data\Gui\Customized\Modules.bxml`.

## Using it

| | |
| --- | --- |
| **x** | Close the window. On the last one it hides the meter |
| `/bloodletter` | Show a hidden meter, or start it again if it stopped |
| **Mode** | Damage, healing, damage taken, deaths, buff uptime |
| **Line under the title** | Pick a fight from a list |
| **Exp** | Print a link in your own chat. Click it to see the numbers, then pick group, raid, guild or say |
| **< >** | Earlier fights, current fight, overall |
| **Clr** | Reset |
| **Gear** | Settings, and new windows |
| **Title, corner, wheel** | Move, resize, scroll |
| `/stopbloodletter` | Stop it until the next login or zone change |

Bar colors: slashing red, piercing pink, crushing brown, fire orange, electrical blue, holy yellow, unholy purple, poison green, frost light blue. Healing is always green.

## Good to know

- **English client only.**
- The game's log never says which ability missed. For spells that normally hit at once, Bloodletter shows casts that did no damage, which were likely misses. The log does not list casts of combos.
- The log does not name classes either. Other players' classes are worked out from their abilities, so a name can stay gray at first.
- The log says when somebody gets a buff, but not reliably when it ends. Uptime counts each buff for as long as it normally lasts, or until the player dies. One that is removed early counts for too long.
- Friendly guards and pets can show up too.
- Combat logging is always on while you play. The game writes one `CombatLog-....txt` a minute in its folder; delete old ones when you like.
- `/logcombat` prints nothing in chat any more, and chat history goes back about 13 minutes.

## How it works

The game can write a combat log, but its own windows cannot read that file while it is open. Two chat scripts, which the game runs by itself at login and after a zone change, close and reopen the log about three times a second. In between, the Bloodletter window reads the new lines. It uses the game's own support for custom windows and scripts, does not change the game's program, and sends nothing anywhere unless you export.

The code is in [`src`](src).

## Status

This is an early version. In tests, its totals matched real combat logs exactly. In the real client it also counted a simulated raid without a single wrong number or lost line. It works in the world, but it has had little play time in large raids so far, so please report anything odd in the [issues](https://github.com/Dwordis/Bloodletter/issues) or on Discord.

## Author

Made by **Dwordis** on GitHub, Discord: **@gangsta_2000**

Bloodletter is a fan project and is not connected to Funcom. Age of Conan, its icons and its interface files belong to their owners.
