# Source

| File | What it is |
| --- | --- |
| `DamageMeter.as` | The whole window: reading the log, counting, drawing, settings, export |
| `build.py` | Puts the drop-in files together: the window, the chat scripts, the settings and text files |
| `basic.lua` | Runs when the game starts and whenever the window asks for it: keeps the meter's part in the login scripts, which load the window, switches the live numbers on and off around loading screens, puts missing files back, and tidies the combat logs |
| `as2swf.py` | A small ActionScript 2 compiler, so no Flash tools are needed |
| `text_page.py` | Reads and writes the game's text pages |

`python build.py <game folder>` writes the files to `out/`. It needs Python 3 with Pillow.

The game's art and ability list belong to Funcom and are not in this repository, so building needs your own copies in `data/`:

- `data/icons/1010008_<id>.png`: the ability icons
- `data/class_symbols/class_<name>.tga`: the class symbols of the character creation screen
- `data/abilities.json`: `{"icon": {"<ability>": <icon id>}, "cls": {"<ability>": [<class numbers>]}}`
- `data/buffs.json`: `{"<buff>": <seconds it lasts, 0 when it is over at once>}`
- `data/threat.json`: `{"<tank ability>": <threat one hit adds on top of its damage>}`
