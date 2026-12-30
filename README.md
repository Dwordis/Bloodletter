# Bloodletter

A live damage meter for **Age of Conan**, in a window inside the game. It shows damage, healing, damage taken, deaths, buff uptime and threat for you, your group and your raid.

No overlay, no extra program, no injection. Drag the files into your game folder, log in, and it runs.

**[Download the latest version](https://github.com/Dwordis/Bloodletter/releases/latest)** · **[Watch the video on YouTube](https://www.youtube.com/watch?v=SFQC5FRvJQo)** (50 seconds)

![Bloodletter in motion: the live ranking, one player's abilities, the six views, threat and four windows at once](screenshots/bloodletter.gif)

![Four Bloodletter windows: damage, healing, one player's abilities and damage taken](screenshots/overview.png)

*The pictures show real fights with invented player names. Only the threat fight in the animation and the video is made up. They are drawn by a preview tool, so small details can look different in game. The video's voice and sounds were made with ElevenLabs.*

## Features

- **Live:** updates about every 0.3 seconds. You can slow it down in steps of 0.1.
- **Group and raid:** everyone whose hits are in your combat log, with class symbols and colors.
- **Details:** click a player for their abilities, then an ability for casts, hits, crits, misses, average, lowest and largest hit.
- **Damage taken:** see which ability of which attacker hit you, and how often.
- **Buff uptime:** how much of the fight each buff was up on each player, and who cast it.
- **Threat (estimate):** the total threat on the creature you have targeted, and how close everybody is to pulling it.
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
| **Threat on your target** | **Picking a view** |
| ![Threat of five players on one creature](screenshots/threat.png) | ![The list of views behind the Mode button](screenshots/modes.png) |

![The settings panel](screenshots/settings.png)

## Install

1. Close the game.
2. Download `Bloodletter.zip` from the [latest release](https://github.com/Dwordis/Bloodletter/releases/latest).
3. Drag everything in the zip into your Age of Conan folder, the one with `AgeOfConan.exe`.

Log in with a character and the meter is on the right side of the screen. The first time, a short welcome explains it.

Windows only asks to replace files if you had an older version of Bloodletter. If you never had it, another mod uses the same file. Say no, because the two have to be merged by hand.

### The meter does not show up?

1. `basic.lua` must be right next to `AgeOfConan.exe`. "Extract all" makes a folder named `Bloodletter`: what is **in** it belongs into the game folder, not the folder itself.
2. If you copied the files while the game was open, close it and start it again.
3. Type `/bloodletter` in the chat. That loads the meter if it is not there, and shows it if it was closed with its x.

### The meter shows no numbers?

- **"One more start is needed"**: some of the meter's files were missing, and it has put them back. Close the game and start it again.
- **"Some of the meter's files are missing"**: close the game and copy everything in the zip into the game folder once more. The folders `Gui` and `text` belong right next to `AgeOfConan.exe`, not into `Data`.
- **"The game skipped the meter's settings"**: all files are there, but the game did not read them. Please send me a picture of it on Discord: @gangsta_2000.

To find the game folder, right-click the game's shortcut and choose **Open file location**, or in Steam: **Manage**, **Browse local files**.

**Updating:** drag the new files in and replace the old ones.

**Removing:** delete the files you copied, including `basic.lua` and the `Gui` folder in the game folder, and the folder `Data\Gui\Default\Flash\DamageMeter`. In the `Scripts` folder, delete `bloodletterstate`, `auto_login`, `auto_teleport` and, if it is there, `logcombat` too, which Bloodletter makes while the game runs. If your UI has its own lines in them, delete only from the first line that starts with `# Bloodletter damage meter` to the end.

## Compatibility

Bloodletter keeps its files away from the `Data\Gui\Customized` folder that custom UIs use, so you can install the two in any order.

A custom UI can bring its own list of windows (`Data\Gui\Customized\Modules.xml`). Bloodletter is not in that list and does not change it: the game loads the meter on its own when a character logs in. So your UI and the meter are both there from the first start on, and every window of your UI stays as its author made it.

| UI or program | Works | Good to know |
| --- | --- | --- |
| Default UI | Yes | Nothing to do. |
| Funcom's own launcher | Should, not tested | The Steam version, which is tested, starts through the same Funcom patcher with the same game files, and none of Bloodletter's files are on the patcher's list. |
| [GigaUI](https://github.com/BooroH/GigaUI) 3.0.0 | Yes | You can update or remove GigaUI without touching Bloodletter. GigaUI's analyzer reads the game's combat logs, and with Bloodletter running each of those covers only one minute. |
| StrangeUI (June 2019) | Yes | StrangeUI's own login script is kept. If you use its `Aoc.exe` for extras such as the Flash castbars, they show up from the second game start after you install or change something. While one of StrangeUI's raid timer scripts runs, the meter pauses until the timer ends. |
| [AoC Insight](https://forums.funcom.com/t/aoc-insight-real-time-damage-dps-overlay/291528) 2026.3 | Yes | You do not need to type `/logcombat on`, because Bloodletter keeps logging on. If you start AoC Insight while you are already playing, it only picks up the last minute at most. |
| Other custom UIs | Should, not tested | Also UIs with their own list of windows, or with a program that writes that list again before every start. Tested with one such list from StrangeUI's download. |

GigaUI and StrangeUI were tested with their real files: installed before and after Bloodletter at the game's login screen, and with a character in the world. Their own programs were not run: the test repeats what they do to the game's files.

AoC Insight was not run either. A stand-in that reads the combat log the same way ran next to Bloodletter in a simulated raid, and neither of them missed a line.

If you or another addon have lines in the chat scripts `auto_login` or `auto_teleport`, Bloodletter keeps them. They run first.

## Using it

| | |
| --- | --- |
| **x** | Close the window. On the last one it hides the meter |
| `/bloodletter` | Show a hidden meter |
| **Mode** | A list of all views: damage, healing, damage taken, deaths, buff uptime, threat |
| **Line under the title** | Pick a fight from a list |
| **Exp** | Print a link in your own chat. Click it to see the numbers, then pick group, raid, guild or say |
| **< >** | Earlier fights, current fight, overall |
| **Clr** | Reset |
| **Gear** | Settings, and new windows |
| **Title, corner, wheel** | Move, resize, scroll |
| `/stopbloodletter` | Stop the live numbers until the next loading screen. Type it in the chat tab that was open when you logged in |

Bar colors: slashing red, piercing pink, crushing brown, fire orange, electrical blue, holy yellow, unholy purple, poison green, frost light blue. Healing is always green.

## Good to know

- **English client only.**
- The game's log never says which ability missed. For spells that normally hit at once, Bloodletter shows casts that did no damage, which were likely misses. The log does not list casts of combos.
- The log does not name classes either. Other players' classes are worked out from their abilities, so a name can stay gray at first.
- Threat is an estimate from the combat log, because the game does not send its real numbers to players. In recorded level 80 raids it was usually within 4 percentage points of them, but one time in ten more than 18 off. Short taunts are not counted. The log only gives names, so when several creatures have the same name, the meter tells them apart by the health each one loses. The log does not say whose pet it is, so pets count for everybody of their class. Tank abilities below level 80 may be missing.
- The log says when somebody gets a buff, but not reliably when it ends. Uptime counts each buff for as long as it normally lasts, or until the player dies. One that is removed early counts for too long.
- Friendly guards and pets can show up too.
- The live numbers go on a few seconds after a loading screen. Bloodletter switches itself off and on while the loading screen is up, so the screen can stay up a second or two longer.
- After a few doors or respawns on the same map, the game leaves out the loading screen for the next ones there and you arrive at once. Bloodletter does this to keep counting, because the game only allows it so many scripts. On the next map the loading screens are back. If the title ever says "Stopped until next zone", change maps or log in again.
- The display mode must be **Windowed (Fullscreen)** or **Windowed**. In plain Fullscreen the meter shows no live numbers and says so in its window.
- Combat logging is always on while you play, and the game writes one `CombatLog-....txt` a minute. At the start of the game and at every loading screen, Bloodletter puts the old ones together into one file a day in the `CombatLogs` folder, which you can delete whenever you like. Logs you started yourself stay where they are.
- **Update if you have an older version.** Up to 0.9.6, only a strip of the meter may show, or nothing at all, when the game's window is smaller than it was before. Up to 0.9.5, changing maps again within a few seconds of arriving can send lines like `/option dps_tick 5` to other players as chat, and the window never shows up next to some custom UIs. 0.9.4 stops counting when you talk to an NPC, until you change maps, and the game freezes for about two seconds at the start and end of each talk. 0.9.3 does the same and usually shows no numbers at the first login after starting the game. Versions before that could send lines like `/logcombat on` to other players as chat during loading screens, and somebody was muted for it.
- `/logcombat` prints nothing in chat any more, and chat history goes back about 13 minutes.
- If your chat shows empty lines with only a time, switch off **Show timestamp** for that chat tab. Every switch of the log takes an empty line, which you cannot see otherwise.

## How it works

The game can write a combat log, but its own windows cannot read that file while it is open. A chat script, which the game starts by itself at login and after a zone change, closes and reopens the log about three times a second. In between, the Bloodletter window reads the new lines.

On a loading screen the game knows no commands and would send the script's lines as chat, so the script has to end before that:

1. The window sees that a loading screen begins, while the character is still there. It writes a line into the game's own log and switches the anti-aliasing setting back and forth, which makes the game set up its graphics again.
2. The game then runs `basic.lua` again. This reads the line and creates a script file named `logcombat`. The game prefers a script file over a command of the same name, so the next `/logcombat` ends the script instead of doing anything else.
3. After the loading screen the same happens the other way round, and the rounds start again. If any step fails, they do not start.

The script that runs at login loads the meter's window with the game's own chat command `/loadclip`, so the meter is in no list of windows and cannot get in the way of another addon there. `basic.lua` also keeps the two chat scripts up to date, tidies the old logs, and then loads the game's own script of that name. Bloodletter uses the game's own support for custom windows and scripts, does not change the game's program, and sends nothing anywhere unless you export.

The code is in [`src`](src).

## Status

This is an early version. In tests, its totals matched real combat logs exactly. In the real client it counted a simulated raid of 4,800 log lines without a single wrong number, and the game kept running at 60 frames a second. With the computer busy with other work at the same time, it missed 0.6 percent of the damage.

The switch for loading screens came with 0.9.3. On a private test server, 18 doors in a row on one map and two trips to another map were tested. On the official server, 0.9.5 was tested with a first login, talks with NPCs, a loading screen on the same map and four trips to another map. Please report anything odd in the [issues](https://github.com/Dwordis/Bloodletter/issues) or on Discord.

## Author

Made by **Dwordis** on GitHub, Discord: **@gangsta_2000**

Bloodletter is a fan-made addon and is not affiliated with Funcom. Age of Conan and its artwork belong to their respective owners.
