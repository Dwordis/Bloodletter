"""Builds the drop-in files in out/: python build.py <game folder with the client's own data>
Needs Pillow, and the game's art in data/ (see README.md in this folder).
DamageMeter.swf (DamageMeter.as plus the ability icons and class symbols), DamageMeter.txt (which icon and which classes belong
to an ability), the chat scripts, the two text pages, the two settings lists and the startup script."""
import json, os, re, shutil, struct, sys, zlib
from PIL import Image, ImageChops
os.chdir(os.path.dirname(os.path.abspath(__file__))); sys.path[:0] = ['.']
import as2swf, text_page
ROUND = 300; AGAIN = (10, 30); ROUNDS = 2300; TILE = 24; ACROSS = 42; ART = TILE - 1        # ms between two reads and before each new try to open the log, rounds in one script, icon size in the sheet

# ---------------------------------------------------------------- pictures inside the SWF
class Bits:
    def __init__(s): s.b = ''
    def u(s, v, n): s.b += format(v, '0%db' % n); return s
    def i(s, v, n): return s.u(v & (1 << n) - 1, n)
    def bytes(s): t = s.b + '0' * (-len(s.b) % 8); return bytes(int(t[k:k + 8], 2) for k in range(0, len(t), 8))
def tag(code, d): return struct.pack('<HI', code << 6 | 63, len(d)) + d
def bitmap(cid, im):                             # 32 bits a pixel; colors multiplied by alpha, as the format wants
    a = im.getchannel('A'); rgb = [ImageChops.multiply(im.getchannel(c), a) for c in 'RGB']
    return tag(36, struct.pack('<HBHH', cid, 5, *im.size) + zlib.compress(Image.merge('RGBA', (a, *rgb)).tobytes(), 9))
def symbol(cid, bmp, x, y, size):                # a square cut out of a sheet, half a pixel in from the edge, as a sprite
    r = lambda: Bits().u(16, 5).i(0, 16).i(size * 20, 16).i(0, 16).i(size * 20, 16).bytes()
    m = Bits().u(1, 1).u(23, 5).i(20 << 16, 23).i(20 << 16, 23).u(0, 1).u(17, 5).i(-(x * 20 + 10), 17).i(-(y * 20 + 10), 17).bytes()
    e = size * 20; s = Bits().u(1, 4).u(0, 4).u(0, 1).u(0b00101, 5).u(1, 5).i(0, 1).i(0, 1).u(1, 1)       # move to 0,0 and use fill 1
    for dx, dy in ((e, 0), (0, e), (-e, 0), (0, -e)): s.u(3, 2).u(12, 4).u(0, 1).u(1 if dy else 0, 1).i(dy or dx, 14)
    shape = struct.pack('<H', cid) + r() + b'\x01\x41' + struct.pack('<H', bmp) + m + b'\x00' + s.u(0, 6).bytes()
    sprite = struct.pack('<HH', cid + 1, 1) + tag(26, b'\x06' + struct.pack('<HH', 1, cid) + b'\x00') + tag(1, b'') + tag(0, b'')
    return tag(2, shape) + tag(39, sprite)

data = json.load(open('data/abilities.json', encoding='utf8')); at = {}; seen = {}; tiles = []
for i in sorted(set(data['icon'].values())):
    im = Image.open('data/icons/1010008_%d.png' % i).convert('RGBA'); flat = Image.new('RGBA', im.size, (12, 11, 9, 255)); flat.alpha_composite(im)
    t = flat.resize((TILE, TILE), Image.LANCZOS); key = t.tobytes()
    if key not in seen: seen[key] = len(tiles); tiles.append(t)
    at[i] = seen[key]
sheet = Image.new('RGBA', (TILE * ACROSS, TILE * -(-len(tiles) // ACROSS)), (12, 11, 9, 255)); assert sheet.height <= 1024
for n, t in enumerate(tiles): sheet.paste(t, (n % ACROSS * TILE, n // ACROSS * TILE))
# The class symbols of the character creation screen, made light: every class has its own there, unlike the client's small class icons
names = 'barbarian guardian conqueror priest_of_mitra stormcaller bear_shaman dark_templar assassin ranger necromancer herald_of_xotli demonologist'.split()
strip = Image.new('RGBA', (TILE * 12, TILE), (255, 250, 235, 0))
for n, c in enumerate(names):
    im = Image.open('data/class_symbols/class_%s.tga' % c).convert('RGBA'); m = ImageChops.multiply(im.convert('L').point(lambda v: max(0, min(255, int((v - 28) * 3.8)))), im.getchannel('A'))
    m = m.crop(m.point(lambda v: 255 if v > 40 else 0).getbbox()); k = max(m.size); q = Image.new('L', (k, k)); q.paste(m, ((k - m.width) // 2, (k - m.height) // 2))
    t = Image.new('RGBA', (TILE - 4, TILE - 4), (255, 250, 235, 0)); t.putalpha(q.resize(t.size, Image.LANCZOS)); strip.paste(t, (TILE * n + 2, 2))
art = bitmap(1, sheet) + bitmap(2, strip); exports = []; cid = 10
for prefix, bmp, count in (('a', 1, len(tiles)), ('c', 2, 12)):
    for n in range(count): art += symbol(cid, bmp, n % ACROSS * TILE, n // ACROSS * TILE, ART); exports.append((cid + 1, prefix + str(n))); cid += 2
art += tag(56, struct.pack('<H', len(exports)) + b''.join(struct.pack('<H', i) + n.encode() + b'\0' for i, n in exports))
def movie(source):
    s = as2swf.swf(as2swf.compile_actions(source.replace('ART;', '%d;' % ART))); b = zlib.decompress(s[8:]); p = b.index(struct.pack('<H', 12 << 6 | 63))
    b = b[:p] + art + b[p:]; return s[:4] + struct.pack('<I', len(b) + 8) + zlib.compress(b, 9)

if __name__ == '__main__':
    if len(sys.argv) != 2: sys.exit(__doc__)
    game = sys.argv[1]; shutil.rmtree('out', ignore_errors=True)
    def put(path, b):
        p = os.path.join('out', path); os.makedirs(os.path.dirname(p), exist_ok=True); open(p, 'wb').write(b if isinstance(b, bytes) else b.encode('utf8')); return p
    flash = 'Data/Gui/Default/Flash/'; p = put(flash + 'DamageMeter.swf', movie(open('DamageMeter.as', encoding='utf8').read())); sheet.save('sheet.png'); strip.save('strip.png')
    rows = {}
    for kind, d in (('i', {k: str(at[v]) for k, v in data['icon'].items()}), ('c', {k: '.'.join(map(str, v)) for k, v in data['cls'].items()}), ('b', {k: '%g' % v for k, v in json.load(open('data/buffs.json', encoding='utf8')).items()})):
        for k, v in d.items(): assert not set(k) & set('~|\n'), k; rows[kind + k[0]] = rows.get(kind + k[0], kind + k[0] + '|') + k + '~' + v + '|'
    t = put(flash + 'DamageMeter.txt', '\n'.join(rows[k] for k in sorted(rows)) + '\n')
    # The client counts a script as one of at most 50 until every waiting line is done, so the login and zone scripts hold the
    # rounds themselves: basic.lua copies them in, behind what a custom UI has there. dps_tick 1 lets the window read the closed log, 0 lets it check that the log is open again.
    # The second and third /logcombat on do nothing, unless one before came while the window's read or its check still held the file.
    loop = ('/logcombat off\n/option dps_tick 1\n/logcombat on\n/option dps_tick 0\n/delay %d\n/logcombat on\n/delay %d\n/logcombat on\n/delay %d\n' % (*AGAIN, ROUND - sum(AGAIN))) * ROUNDS + '/bloodletterloop\n'
    head = '# Bloodletter damage meter: %s\n/option MaxChatScrollbackSize 5000\n/logcombat on\n'
    put('Scripts/bloodletterloop', head % 'lets the window read the combat log' + loop)
    # Typed by a player: dps_tick 2 shows a hidden window, then the reading starts again in place of the script that was running.
    put('Scripts/bloodletter', '# Bloodletter damage meter: shows it, and starts it again if it stopped\n/option dps_tick 2\n/bloodletterloop\n')
    # The export page's links run this with a channel, a title and up to ten rows. A script's line is the only way a link gets into a
    # channel whole: what is typed or pasted is escaped.
    put('Scripts/bloodlettershare', '# Bloodletter damage meter: sends an exported page to a chat channel\n/%1 <a href="text://<font color=#ffcc00>%2</font><br>' + ''.join('<br>%%%d' % n for n in range(3, 13)) + '">[Bloodletter: %2]</a>\n')
    put('Scripts/stopbloodletter', '# Bloodletter damage meter: stops it until the next login or zone\n/logcombat off\nabort\n')
    # The client's graphics start with require "basic", which looks in the game folder first. This one adds the window to a custom
    # UI's own list, tidies the logs and loads the client's own.
    put('basic.lua', open('basic.lua', encoding='utf8').read())
    put('CombatLogs/README.txt', 'Bloodletter puts its old combat logs here when the game starts, one file a day. You can delete them whenever you like.\r\n')
    v = open(game + '/Data/Gui/Default/Variables.xml', encoding='utf8', newline='').read(); a = v.index('<Root>') + 6; assert v.count('<Root>') == 1
    put('Gui/Default/Variables.xml', v[:a] + '\r\n    <Value name="tdbc_override" value="true" />\r\n    <Value name="dps_tick" value="0" />' + v[a:])
    # The window's entry in the client's list of windows. The list goes beside Variables.xml, where the client looks before Data: a custom UI
    # may clear Data/Gui/Customized or bring its own list there. In that case basic.lua adds the entry to it.
    # The client's unfinished developer meter shares the setting and the hotkey, so it is kept for GMs only.
    m = open(game + '/Data/Gui/Default/Modules.xml', encoding='utf8', newline='').read(); old = '<Module name="DamageMeterWindow" variable="dps_window" />'; assert m.count(old) == m.count('</Root>') == 1
    entry = re.search(r'local ENTRY = \[\[\n(.*?)\]\]', open('basic.lua', encoding='utf8').read(), re.S)[1]
    put('Gui/Default/Modules.xml', m.replace(old, old.replace(' />', ' criteria="dps_window &amp;&amp; stat:gmlevel!=0" />')).replace('</Root>', entry + '</Root>'))
    quiet = {156046308, 156499940, 125530884, 126197508}; ids = game + '/Data/text/en.tdbl'          # the four chat lines of /logcombat
    for page in (160, 14000):                    # the second one only because the game folder holds an older copy that the setting would bring back
        raw = text_page.resource(game + '/RDB', 1030002, text_page.page_instance(ids, page))[12:]; n, flags, texts = text_page.parse(raw)
        put('text/en/%08d.tdbc' % page, text_page.build(n, flags, [(i, w, b'' if page == 160 and i in quiet else x) for i, w, x in texts]))
    print(len(tiles), 'icons', sheet.size, 'swf', os.path.getsize(p) // 1024, 'KB, table', os.path.getsize(t) // 1024, 'KB, script', os.path.getsize('out/Scripts/bloodletterloop') // 1024, 'KB')
