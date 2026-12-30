// In-game damage meter for Age of Conan. Its numbers are the client's own combat log (/logcombat on).
//
// A Flash window cannot open the log while the client is writing it. So the chat script (Scripts/bloodletter) closes the log,
// changes the setting "dps_tick" and opens the log again, about three times a second. The client runs those three commands
// without anything in between and tells this window about the setting at once: tick() asks for the file and waits the few
// milliseconds until the client's file thread has read it. No combat message can arrive in that time, so nothing is lost.

var LOG_DIR = "../../../../";    // from Data/Gui/Default/Flash to the game folder
var IDLE = 8;                    // seconds without damage that end a fight
var KEEP = 25;                   // finished fights kept
var MOST = 4; var MINW = 240; var MINH = 74; var BAR = 20; var LIST = 37;
var FASTEST = 3; var SLOWEST = 40;                     // tenths of a second between two updates. The script's rounds take 0.3 s
var MODES = [
    {id: "dmg", title: "Damage Done", rate: true}, {id: "heal", title: "Healing Done", rate: true},
    {id: "taken", title: "Damage Taken", rate: true}, {id: "deaths", title: "Deaths", rate: false},
    {id: "buffs", title: "Buff Uptime", rate: false}, {id: "threat", title: "Threat (estimate)", rate: false}];
// Barbarian, Guardian, Conqueror, Priest of Mitra, Tempest of Set, Bear Shaman, Dark Templar, Assassin, Ranger, Necromancer,
// Herald of Xotli, Demonologist: the order of the class symbols and of the numbers in DamageMeter.txt
var COLORS = [0xA71827, 0x5A97BC, 0xEC4F90, 0x9E660F, 0x58D0E9, 0x7DD950, 0x5D51D9, 0x8E1A95, 0x7F9E24, 0x23685E, 0xFE9EAC, 0xA47CFB];
var NOCLASS = 0x6E6A62;
var TYPES = {slashing: 0xC42E3A, piercing: 0xDE6FBE, crushing: 0x8C6544, fire: 0xEE6A12, electrical: 0x3672E8, holy: 0xDDC235, unholy: 0x8138C8, poison: 0x4C9A2A, frost: 0x35B4CC};
var STRIKES = {slash: "slashing", slashes: "slashing", pierce: "piercing", pierces: "piercing", crush: "crushing", crushes: "crushing"};
var HEALING = 0x2FA04E;
var ART = ART;                   // size of the pictures inside this file, filled in by build.py
var NAME = "Bloodletter"; var AUTHOR = "by Dwordis on GitHub, Discord: @gangsta_2000";
var root = this; var wins = []; var spare = []; var made = 0; var front = undefined; var panel = undefined; var panelClip = undefined;
var DEFAULTS = {name: "", poll: 3, bar: 17, font: 11, back: 80, head: 100};      // back, head: opacity of the background and the title bar in %
var opt = {}; reset();

function reset() { for (var k in DEFAULTS) { opt[k] = DEFAULTS[k]; } }
function two(n) { return n < 10 ? "0" + n : "" + n; }
// Direct3D may switch the client's arithmetic to 24 bits, so a result as large as a time of day in milliseconds since 1970 can be
// two minutes off. Differences of two times are exact; nothing else may be calculated with a time.
function ms() { return new Date().getTime(); }

// ---------------------------------------------------------------- log lines -> fights
var VERBS = {hit: 1, hits: 1, slash: 1, slashes: 1, pierce: 1, pierces: 1, crush: 1, crushes: 1,
    crit: 2, crits: 2, heal: 3, heals: 3};
var side = {You: 1};             // name -> 1 friend, 2 enemy
var fights = [];                 // newest last
var overall = newFight();
var fight = null; var struck = false;
var lineAt = 0;                  // when the line being read was written, in seconds of the day
var early = [];                  // casts seen between fights: {who, what, at}. The last seconds of them belong to the next fight
var dayBase = 0; var lastClock = 0;

function newFight() { return {first: 0, last: 0, secs: 0, name: "", foes: {}, best: 0, who: {}, hate: {}}; }
function resetData() {
    fights = []; overall = newFight(); fight = null;            // auras stay: buffs are still up
    for (var i = 0; i < wins.length; i++) { wins[i].sel = 0; home(wins[i]); }
}
function person(f, name) {
    var p = f.who[name];
    if (p == undefined) { p = {name: name, dmg: 0, heal: 0, taken: 0, deaths: 0, misses: 0, casts: {}, open: {}, landed: {}, ab: {dmg: {}, heal: {}, taken: {}, deaths: {}}, buffs: {}}; f.who[name] = p; }
    return p;
}
function add(f, name, kind, ability, amount, crit, from, type) { // from: who did it, for damage taken
    var p = person(f, name); p[kind] += amount;
    var key = from == undefined ? ability : from + ": " + ability; var a = p.ab[kind][key];
    if (a == undefined) { a = {key: key, name: ability, from: from, sum: 0, n: 0, crits: 0, max: 0, min: amount, types: {}}; p.ab[kind][key] = a; }
    a.sum += amount; a.n += 1;
    if (crit) { a.crits += 1; }
    if (amount > a.max) { a.max = amount; }
    if (amount < a.min) { a.min = amount; }
    if (type != undefined) { a.types[type] = a.types[type] == undefined ? amount : a.types[type] + amount; }
    if (kind == "dmg") {         // the cast this hit belongs to has landed
        key = base(ability); var t = p.open[key];
        if (t != undefined) { p.open[key] = undefined; if (lineAt - t <= LAND) { p.landed[key] = p.landed[key] == undefined ? 1 : p.landed[key] + 1; } }
    }
}
function both(name, kind, ability, amount, crit, from, type) {
    add(fight, name, kind, ability, amount, crit, from, type); add(overall, name, kind, ability, amount, crit, from, type);
}
var LAND = 3;                    // a cast that has done no damage after so many seconds has missed
function count(f, name, spell, at) {                                 // one cast of a spell, or one miss
    var p = person(f, name);
    if (spell == undefined) { p.misses += 1; } else { p.casts[spell] = p.casts[spell] == undefined ? 1 : p.casts[spell] + 1; p.open[spell] = at; }
}
function learn(a, b, same) {     // sides spread from You: who heals a friend is one, who fights a friend is not
    if (a == b) { return; }
    if (side[a] != undefined && side[b] == undefined) { side[b] = same ? side[a] : 3 - side[a]; }
    else if (side[b] != undefined && side[a] == undefined) { side[a] = same ? side[b] : 3 - side[b]; }
}
// Buffs. The log says when somebody gets one, but not reliably when it ends, so it counts as up for as long as it normally lasts
// (DamageMeter.txt has the seconds), or until the player dies. In your own logs the recorded ends agree with that.
var auras = {};                  // name -> {buff: when it runs out}
var spans = {};
function lasts(name) {           // seconds, 0 for something that is over at once, -1 when it is not known
    var d = spans[name]; if (d != undefined) { return d; }
    if (table == undefined) { return -1; }
    var s = find("b", name); if (s == "") { s = find("b", base(name)); }
    d = s == "" ? -1 : Number(s); spans[name] = d; return d;
}
function keepUp(f, who, name, from, until) {
    var p = person(f, who); var b = p.buffs[name];
    if (b == undefined) { b = {n: 0, up: 0, from: from, until: from, by: undefined}; p.buffs[name] = b; }
    if (from <= b.until) { b.until = Math.max(b.until, until); } else { b.up += b.until - b.from; b.from = from; b.until = until; }
    return b;
}
function buff(who, name, by, now) {
    var at = name.lastIndexOf(" ("); if (at > 0 && madeOf(name.substring(at + 2, name.length - 1), 48, 57)) { name = name.substring(0, at); }      // "Sadism (10)": ten stacks
    var d = lasts(name); if (d == 0) { return; }
    if (d < 0) { d = 0; } else { if (auras[who] == undefined) { auras[who] = {}; } auras[who][name] = now + d; }
    if (fight == null || now - fight.last > IDLE) { return; }
    var b = keepUp(fight, who, name, now, now + d); b.n += 1;
    if (by != undefined) { if (b.by == undefined) { b.by = {}; } b.by[by] = b.by[by] == undefined ? 1 : b.by[by] + 1; }
}
function carry(now) {            // what was already up when a fight begins
    for (var who in auras) { for (var k in auras[who]) { if (auras[who][k] > now) { keepUp(fight, who, k, now, auras[who][k]); } } }
}
function drop(who, now) {        // the dead lose their buffs
    auras[who] = undefined; if (fight == null || fight.who[who] == undefined) { return; }
    var set = fight.who[who].buffs; for (var k in set) { if (set[k].until > now) { set[k].until = Math.max(now, set[k].from); } }
}
function gather(out, f, who) {   // adds a fight's buffs of one player: {n, up, by}
    var p = f.who[who]; if (p == undefined) { return; }
    for (var k in p.buffs) {
        var b = p.buffs[k]; var o = out[k]; if (o == undefined) { o = {n: 0, up: 0, by: {}}; out[k] = o; }
        o.n += b.n; o.up += f == overall ? b.up : Math.min(seconds(f), b.up + Math.max(0, Math.min(b.until, f.last + 1) - b.from));
        for (var j in b.by) { o.by[j] = o.by[j] == undefined ? b.by[j] : o.by[j] + b.by[j]; }
    }
}
function buffsOf(f, who) { var out = {}; gather(out, f, who); if (f == overall && fight != null) { gather(out, fight, who); } return out; }
function buffRows(w, f) {
    var out = []; var secs = seconds(f); var b; var set; var i;
    if (w.detail == null) {      // every friend, with the number of different buffs
        var all = {}; for (var a in f.who) { all[a] = true; } if (f == overall && fight != null) { for (var c in fight.who) { all[c] = true; } }
        for (var n in all) {
            i = 0; if (side[n] == 1) { set = buffsOf(f, n); for (var j in set) { i += 1; } }
            if (i > 0) { out.push({name: n, text: named(n), value: i, right: i + (i == 1 ? " buff" : " buffs"), color: hue(n), cls: klass[n] == undefined ? -1 : klass[n], icon: -1}); }
        }
    } else {
        set = buffsOf(f, w.detail);
        if (w.ability != null) { b = set[w.ability]; return {rows: b == undefined ? out : buffNumbers(w, b, secs), total: 0, most: 100}; }
        for (var k in set) {
            b = set[k]; i = Math.min(100, Math.round(b.up * 100 / secs));
            out.push({name: k, text: k, value: lasts(k) < 0 ? 0 : i, right: lasts(k) < 0 ? b.n + "x" : i + "%" + (b.n > 0 ? " (" + b.n + "x)" : ""), color: hue(w.detail), cls: -2, icon: iconOf(k)});
        }
    }
    out.sort(byValue); for (i = 0; i < out.length; i++) { out[i].text = (i + 1) + ". " + out[i].text; }
    return {rows: out, total: 0, most: w.detail == null ? 1 : 100};
}
function buffNumbers(w, b, secs) {
    var out = []; var d = lasts(w.ability); var pct = Math.min(100, Math.round(b.up * 100 / secs)); var from = [];
    var line = function(text, right, value) { out.push({name: "", text: text, right: right, value: value, color: hue(w.detail), cls: -2, icon: out.length == 0 ? iconOf(w.ability) : -1}); };
    if (d < 0) { line("Uptime", "not known", 0); } else { line("Uptime", pct + "%", pct); line("Time up", time(Math.round(Math.min(b.up, secs))) + " of " + time(secs), 0); }
    line("Times gained", b.n == 0 ? "before the fight" : "" + b.n, 0);
    line("Normally lasts", d < 0 ? "not known" : d < 120 ? d + " s" : Math.round(d / 60) + " min", 0);
    for (var k in b.by) { from.push({name: k, value: b.by[k]}); }
    from.sort(byValue); for (var i = 0; i < from.length && i < 6; i++) { line("From " + named(from[i].name), from[i].value + "x", 0); }
    return out;
}
// Threat. The server never sends its numbers to a player's client, so they are worked out from the log by rules measured in recorded
// fights where the server did show them: threat is damage times a modifier, healing makes none, and in Defensive Stance every hit of
// a tank's combo adds a fixed amount (DamageMeter.txt has it). A dead player starts again from nothing.
// Modifiers in thousandths, in the order of COLORS. Your own is read from your character.
var CALM = [890, 930, 920, 934, 925, 930, 831, 825, 846, 848, 868, 930]; var GUARD = [0, 1200, 1200, 0, 0, 0, 1098, 0, 0, 0, 0, 0];
var UNKNOWN = 920;
// A pet keeps a quarter of its damage as threat, three quarters go to its owner. The log does not say who that is, but the pet's name tells
// the class, so everybody of that class in the fight gets an equal part.
var PETS = {}; tame(9, "Blighted One,Mutilator,Corruptor,Harvester,Life-stealer,Parasitic Soul,Necrotic Bomb,Arcanist,Magus,Reaper,Archmagus,Blood Arcanist,Deathlord,Slaughter Wraith,Frozen Hatred");
tame(4, "Idol of Set,Vengeful Idol of Set,Idol of Dark Rejuvenation,Cyclone"); tame(2, "The Burning Standard,The Restoring Standard"); tame(6, "Dread Shadow"); tame(3, "Purified Soul");
tame(11, "Cacodemon,Abyssal Flameweaver,Living Firestorm,Living Thunderstorm,Demon Familiar,Demon Guardian,Demon Avenger,Demon Warlord");
function tame(k, names) { var a = names.split(","); for (var i = 0; i < a.length; i++) { PETS[a[i]] = k; } }
 var CARRY = 45;     // CARRY: seconds a creature remembers across a pause in the fight
var stance = {};                 // name -> true for Defensive Stance, false for another one, as far as the log has shown it
var steps = {};
function added(ability) {        // the fixed amount of one combo hit
    var n = steps[ability]; if (n != undefined || table == undefined) { return n == undefined ? 0 : n; }
    var v = find("t", ability); n = v == "" ? 0 : Number(v); steps[ability] = n; return n;
}
function fear(who, by, ability, amount, now) {
    if (side[by] == 2 || side[who] == 1) { return; }
    var h = fight.hate[who]; if (h == undefined || h.gone) { h = {gone: false, last: now, who: {}}; fight.hate[who] = h; }
    var p = h.who[by]; if (p == undefined) { p = {dmg: 0, more: 0}; h.who[by] = p; }
    p.dmg += amount; p.more += added(ability); h.last = now;
}
function forget(name) {          // somebody died
    if (fight == null) { return; }
    if (fight.hate[name] != undefined) { bury(fight.hate[name], name); }
    if (name == "You") { owed = []; stray = {}; for (var i = 0; i < bodies.length; i++) { bodies[i].dmg = 0; bodies[i].more = 0; } }
    if (side[name] == 1 && PETS[name] == undefined) { for (var c in fight.hate) { if (!fight.hate[c].gone && fight.hate[c].who[name] != undefined) { fight.hate[c].who[name] = {dmg: 0, more: 0}; } } }
}
// Creatures one by one. The combat log only has names, but the client tells a window which creature your own hits land on, and how much
// health a creature has left: what it lost beyond your own damage was done by the others.
var bodies = []; var blows = []; var owed = []; var pulsed = 0; var stray = {};      // owed: own hits whose creature is not known yet. stray: those on creatures you never targeted, by name
function dynel(id) {             // the client's object for a character, undefined when it is not around
    var c = _global.com.GameInterface.Game.Character; if (c == undefined || _global.com.Utils.ID32 == undefined) { return undefined; }
    return c.GetCharacter(new _global.com.Utils.ID32(50000, id));
}
function body(id) {
    for (var i = 0; i < bodies.length; i++) { if (bodies[i].id == id) { return bodies[i]; } }
    var d = dynel(id); if (d == undefined) { return undefined; }
    var n = d.GetName(); if (n == undefined || n == "" || n == me.name) { return undefined; }
    var b = {id: id, name: n, d: d, dmg: 0, more: 0, full: 0, left: 0, dead: false, at: ms(), drops: [], hurt: 0}; bodies.push(b); if (bodies.length > 80) { bodies.shift(); }
    var s = stray[n]; var part;
    if (health(b) && s != undefined && s.n > 0 && b.left < b.full) {        // your splash hits before you targeted it
        part = Math.min(1, (b.full - b.left) / s.n); credit(b, {n: s.n * part, more: s.more * part}); s.n -= s.n * part; s.more -= s.more * part;
    }
    return b;
}
function health(b) {             // false when the client does not know it
    var full = Number(b.d.GetStat(1, 2)); var left = Number(b.d.GetStat(27, 2)); if (!(full > 0) || isNaN(left)) { return false; }
    if (b.full == 0) { b.left = full; }      // new to us: it may have lost this to your first hits
    if (left < b.left) { b.hurt = ms(); b.drops.push({n: b.left - left, at: b.hurt}); }
    b.full = full; b.left = left; return true;
}
function lately(b, now) {        // the health it lost in the last seconds that none of your hits has claimed
    var n = 0; while (b.drops.length > 0 && now - b.drops[0].at > 2500) { b.drops.shift(); }
    for (var i = 0; i < b.drops.length; i++) { n += b.drops[i].n; } return n;
}
function pulse(now) { for (var i = 0; i < bodies.length; i++) { if (!bodies[i].dead) { health(bodies[i]); } } }
function credit(b, h) {
    var n = h.n; b.dmg += h.n; b.more += h.more; b.at = ms(); dirty = true;
    for (var i = 0; i < b.drops.length; i++) { if (b.drops[i].n == n) { b.drops.splice(i, 1); return; } }
    while (n > 0 && b.drops.length > 0) { if (b.drops[0].n > n) { b.drops[0].n -= n; n = 0; } else { n -= b.drops[0].n; b.drops.shift(); } }
}
function claim(h, now, last) {   // true when one of your hits is done with. It landed on the creature that lost exactly that health a moment ago; when the wait is over, on your target or another that lost enough
    var b; var i; var j; var same = 0; var only; var best = undefined; var most = 0; var n;
    for (i = 0; i < bodies.length; i++) {
        b = bodies[i];
        if (b.name == h.who && !b.dead) {
            same += 1; only = b; n = lately(b, now);
            for (j = 0; j < b.drops.length; j++) { if (b.drops[j].n == h.n && (best == undefined || b == aimed)) { best = b; } }
        }
    }
    if (best == undefined) {
        if (!last) { return false; }
        for (i = 0; i < bodies.length; i++) {
            b = bodies[i]; if (b.name == h.who && !b.dead) { n = lately(b, now); if (n >= h.n / 2 && best != aimed && (n > most || b == aimed)) { best = b; most = n; } }
        }
    }
    if (best == undefined) {
        if (same == 1 && (!health(only) || now - only.hurt > 5000)) { best = only; } else if (aimed != undefined && aimed.name == h.who && !health(aimed)) { best = aimed; } else {
            if (stray[h.who] == undefined) { stray[h.who] = {n: 0, more: 0}; }
            stray[h.who].n += h.n; stray[h.who].more += h.more; return true;
        }
    }
    credit(best, h); return true;
}
function assign(name) {          // name: that creature just died, so its hits cannot wait any longer
    var now = ms(); var i = 0;
    while (i < owed.length) { if (claim(owed[i], now, false)) { owed.splice(i, 1); } else { i += 1; } }
    i = 0;
    while (i < owed.length) { if ((owed[i].who == name || now - owed[i].at > 400) && claim(owed[i], now, true)) { owed.splice(i, 1); } else { i += 1; } }
}
function blow(id, text) {        // the client shows a number of yours over a creature, a moment before the log has the line
    var n = 0; var any = false; var k; text = "" + text;
    for (var i = 0; i < text.length; i++) { k = text.charCodeAt(i); if (k >= 48 && k <= 57) { n = n * 10 + k - 48; any = true; } else if (any && k != 44) { break; } }
    if (!any) { return; }
    var b = body(id); if (b == undefined || side[b.name] == 1) { return; }
    while (blows.length > 0 && (blows.length > 200 || ms() - blows[0].at > 20000)) { blows.shift(); }
    blows.push({b: b, n: n, at: ms()});
}
function mine(who, ability, amount) {      // one of your own hits from the log: the creature that showed that number, else assign() finds it by the health it lost
    var k = -1; var h = {who: who, n: amount, more: added(ability), at: ms()};
    for (var i = 0; i < blows.length; i++) { if (blows[i].b.name == who) { if (blows[i].n == amount) { k = i; break; } if (k < 0) { k = i; } } }
    if (k >= 0) { credit(blows[k].b, h); blows.splice(k, 1); } else { owed.push(h); if (owed.length > 300) { owed.shift(); } }
}
function partOf(h, b) {          // h: everybody's damage on all creatures of that name. Returns what of it this one got
    var out = {}; var rest = 0; var part; var same = 0;
    for (var n in h) { if (n != "You" && side[n] == 1) { rest += h[n].dmg; } }
    if (rest > 0) {
        for (var i = 0; i < bodies.length; i++) { if (bodies[i].name == b.name) { same += 1; } }
        if (health(b)) { part = Math.max(0, Math.min(1, (b.full - b.left - b.dmg) / rest)); if (same < 2 && part > 0.8) { part = 1; } }      // the only one we know of: the log is better than its health
        else { part = 1 / Math.max(1, same); }
        for (var n in h) { if (n != "You") { out[n] = {dmg: h[n].dmg * part, more: h[n].more * part}; } }
    }
    if (b.dmg > 0) { out.You = {dmg: b.dmg, more: b.more}; }
    return out;
}
function bury(h, name) {         // one creature of that name died: the others keep their threat
    pulse(ms()); assign(name);
    var dead = -1; var full = 0; var n; var i; var all = 0; var left = 0; var gone; var part;
    for (i = 0; i < bodies.length; i++) { if (bodies[i].name == name && health(bodies[i])) { full = bodies[i].full; if (bodies[i].left <= 0 && dead < 0) { dead = i; } } }
    if (dead < 0 && full == 0) { h.gone = true; return; }
    if (dead >= 0) { gone = partOf(h.who, bodies[dead]); bodies[dead].dead = true; bodies.splice(dead, 1); }
    else {
        gone = {}; for (var n in h.who) { if (n != "You" && side[n] == 1) { all += h.who[n].dmg; } }
        part = all > full ? full / all : 1; for (var n in h.who) { if (n != "You") { gone[n] = {dmg: h.who[n].dmg * part, more: h.who[n].more * part}; } }
    }
    all = 0;
    for (var n in h.who) {
        all += h.who[n].dmg; if (gone[n] != undefined) { h.who[n].dmg = Math.max(0, h.who[n].dmg - gone[n].dmg); h.who[n].more = Math.max(0, h.who[n].more - gone[n].more); }
        left += h.who[n].dmg;
    }
    if (left <= all * 0.01) { h.gone = true; }
}
function remember(from, now) {   // a boss that pauses keeps its threat, although the meter starts a new fight
    for (var c in from.hate) {
        var h = from.hate[c];
        if (!h.gone && now - h.last <= CARRY) {
            var to = {gone: false, last: h.last, who: {}}; for (var n in h.who) { to.who[n] = {dmg: h.who[n].dmg, more: h.who[n].more}; }
            fight.hate[c] = to;
        }
    }
}
function threatOf(name, p) {
    var k = klass[name]; var guard; var m;
    if (PETS[name] != undefined || name.indexOf(" ") >= 0) { return p.dmg / 4; }
    if (k == undefined) { return p.dmg * UNKNOWN / 1000; }
    guard = GUARD[k] > 0 && stance[name] != false; m = guard ? GUARD[k] : CALM[k];
    if (name == "You" && me.hate != undefined) { m = me.hate; guard = GUARD[k] > 0 && m >= 1000; }
    return (p.dmg + (guard ? p.more : 0)) * m / 1000;
}
function fears(f, c, b) {        // the threat of everybody on our side on creatures named c, or on the one creature b: name -> amount
    var out = {}; var k; var many; var h = f.hate[c] == undefined ? {} : f.hate[c].who; if (b != undefined) { h = partOf(h, b); }
    for (var n in h) { if (side[n] == 1) { out[n] = threatOf(n, h[n]); } }
    for (var n in h) {
        k = PETS[n];
        if (k != undefined && side[n] == 1) {
            many = 0; for (var o in f.who) { if (klass[o] == k && side[o] == 1 && PETS[o] == undefined) { many += 1; } }
            if (many > 0) { for (var o in f.who) { if (klass[o] == k && side[o] == 1 && PETS[o] == undefined) { out[o] = (out[o] == undefined ? 0 : out[o]) + h[n].dmg * 0.75 / many; } } }
        }
    }
    return out;
}
function aimedAt() {             // your target: its name, "" without one, and its number
    var out = {name: "", id: 0}; var c = _global.com.GameInterface.Game.Character; if (c == undefined) { return out; }
    var t = c.GetClientCharacter(); if (t == undefined) { return out; }
    t = t.GetOffensiveTarget(); if (t == undefined || t.IsNull()) { return out; }
    var d = c.GetCharacter(t); if (d == undefined) { return out; }
    out.name = d.GetName(); if (out.name == undefined) { out.name = ""; }
    out.id = t.GetInstance(); return out;
}
var held = ""; var aimAt = 0; var aimId = 0; var aimed = undefined; var heldBody = undefined;
function look(now) {             // follow your target: held is the last creature you had targeted
    if (now - pulsed >= 60) { pulsed = now; pulse(now); if (owed.length > 0) { assign(""); } }
    if (now - aimAt < 250) { return; }
    aimAt = now;
    if (aimed != undefined && aimed.dmg > 0 && now - aimed.at > 4000 && health(aimed) && aimed.left >= aimed.full) { aimed.dmg = 0; aimed.more = 0; dirty = true; }      // it went home and forgot everything
    var t = aimedAt(); if (t.name == aim && t.id == aimId) { return; }
    aim = t.name; aimId = t.id; aimed = aim == "" || side[aim] == 1 ? undefined : body(aimId);
    if (aim != "" && side[aim] != 1) { held = aim; heldBody = aimed; } dirty = true;
}
function live(f) { return f == fight || (fight == null && f == fights[fights.length - 1]); }
function bodyOf(f, c) {          // the one creature on show, undefined when only its name is known
    if (!live(f)) { return undefined; }
    return aim != "" && side[aim] != 1 ? (c == aim ? aimed : undefined) : (c == held && heldBody != undefined && !heldBody.dead ? heldBody : undefined);
}
function feared(f) {             // the creature on show: your target, also when nobody has threat on it. Without one the last target while it lives, then the living one with the most
    if (live(f)) {
        if (aim != "" && side[aim] != 1) { return aim; }
        if (f.hate[held] != undefined && !f.hate[held].gone && (heldBody == undefined || !heldBody.dead)) { return held; }
    }
    var best = ""; var most = -1; var alive = false;
    for (var c in f.hate) {
        var h = f.hate[c]; var sum = 0; if (side[c] != 1) { for (var n in h.who) { if (side[n] == 1) { sum += h.who[n].dmg; } } }
        if (sum > 0 && ((!h.gone && !alive) || (!h.gone == alive && sum > most))) { best = c; most = sum; alive = !h.gone; }
    }
    return best;
}
function threatRows(w, f) {      // everybody on one creature, or with a player clicked, that player on every creature
    var out = []; var i; var v; var top; var mine; var a; var all; var sum = 0;
    if (f == overall) { f = fight != null ? fight : (fights.length > 0 ? fights[fights.length - 1] : f); }
    if (w.detail == null) {
        var c = feared(f); if (c == "") { return {rows: out, total: 0, on: ""}; }
        var b = bodyOf(f, c); all = fears(f, c, b); if (b != undefined && health(b)) { c += ", " + Math.floor(Math.max(0, b.left) * 100 / b.full + 0.99) + "% hp"; }
        for (var n in all) { v = Math.floor(all[n]); if (v > 0) { sum += v; out.push({name: n, text: named(n), value: v, color: hue(n), cls: klass[n] == undefined ? -1 : klass[n], icon: -1}); } }
        out.sort(byValue); top = out.length > 0 ? out[0].value : 1;
        for (i = 0; i < out.length; i++) { a = out[i]; a.right = short(a.value) + " (" + Math.round(a.value * 100 / top) + "%)"; if (a.name == "You") { mine = Math.round(a.value * 100 / top); } }
    } else {
        for (var c in f.hate) {
            if (side[c] != 1) {
                all = fears(f, c); v = all[w.detail] == undefined ? 0 : Math.floor(all[w.detail]);
                top = 0; for (var o in all) { top = Math.max(top, all[o]); }
                if (v > 0) { sum += v; out.push({name: c, text: c, value: v, right: short(v) + " (" + Math.round(v * 100 / top) + "% of the top)", color: hue(w.detail), cls: -2, icon: -1}); }
            }
        }
        out.sort(byValue);
    }
    for (i = 0; i < out.length; i++) { out[i].text = (i + 1) + ". " + out[i].text; }
    return {rows: out, total: sum, on: w.detail == null ? c : "", mine: mine};
}

function endFight() {
    if (fight == null) { return; }
    for (var n in fight.who) {
        var done = {}; gather(done, fight, n); var q = person(overall, n).buffs;
        for (var k in done) {
            var o = q[k]; if (o == undefined) { o = {n: 0, up: 0, by: {}}; q[k] = o; }
            o.n += done[k].n; o.up += done[k].up; for (var j in done[k].by) { o.by[j] = o.by[j] == undefined ? done[k].by[j] : o.by[j] + done[k].by[j]; }
        }
    }
    overall.secs += fight.last - fight.first + 1;
    fights.push(fight); fight = null;
    if (fights.length > KEEP) { fights.shift(); }
    for (var i = 0; i < wins.length; i++) {           // an earlier fight on show moves one back
        if (wins[i].sel > 0) { wins[i].sel = Math.min(wins[i].sel + 1, fights.length); }
    }
}
function clock(line) {
    var t = Number(line.substr(1, 2)) * 3600 + Number(line.substr(4, 2)) * 60 + Number(line.substr(7, 2));
    if (t < lastClock - 43200) { dayBase += 86400; }
    lastClock = t;
    return dayBase + t;
}
function event(line) {           // deaths, casts and misses. The log never says which ability missed
    var n = line.length; while (n > 11 && line.charCodeAt(n - 1) < 33) { n--; }
    var text = line.substring(11, n); n -= 11; var end = text.substring(n - 6, n); var who = ""; var what = undefined;
    if (end == " died.") { who = text.substring(0, n - 6); drop(who, clock(line)); forget(who); if (fight != null) { both(who, "deaths", "Deaths", 1, false); } return; }
    if (text.substring(0, 9) == "You gain ") { if (text.charCodeAt(9) > 57 || text.charCodeAt(9) < 48) { buff("You", text.substring(9, n), undefined, clock(line)); } return; }
    var to = text.indexOf(" with ");
    if (to > 0) {                // "Anna affects Bert with Precision"; harmful effects say "afflicts"
        var by = text.indexOf(" affects "); var skip = 9; if (by < 0) { by = text.indexOf(" affect "); skip = 8; }
        if (by > 0 && by < to) {
            who = text.substring(by + skip, to); if (who == "you" || who == "yourself") { who = "You"; }
            buff(who, text.substring(to + 6, n), text.substring(0, by), clock(line)); return;
        }
    }
    var at = text.indexOf(" casts ");
    if (at > 0) { who = text.substring(0, at); what = text.substring(at + 7, n); }
    else if (text.substring(0, 22) == "You successfully cast ") {
        who = "You"; what = text.substring(22, text.charAt(n - 1) == "." ? n - 1 : n); if (what.substring(0, 6) == "spell ") { what = what.substring(6, what.length); }
    }
    else if (end == "isses.") { who = text.substring(0, n - 8); }
    else if (text.substring(n - 18, n) == " your combat move.") { who = "You"; }
    else { return; }
    var now = clock(line); lineAt = now; if (what != undefined) { what = base(what); n = what.lastIndexOf(" Stance"); if (n > 0 && n == what.length - 7) { stance[who] = what == "Defensive Stance"; } }
    count(overall, who, what, now);
    if (fight != null && now - fight.last <= IDLE) { count(fight, who, what, now); }
    else if (what != undefined) { early.push({who: who, what: what, at: now}); if (early.length > 200) { early.shift(); } }
}
function parseLine(line) {
    if (line.length < 14 || line.charAt(0) != "[") { return; }
    var at = line.lastIndexOf(" for "); if (at < 0) { event(line); return; }
    var amount = parseInt(line.substring(at + 5, line.length), 10); if (isNaN(amount)) { event(line); return; }
    var text = line.substring(11, at);
    if (text == "You are healed") {
        if (fight != null && clock(line) - fight.last <= IDLE) { both("You", "heal", "Health tap", amount, false); }
        return;
    }
    // "<who>[ability] <verb> <whom>": abilities are capitalised, so the first lower-case verb is the one
    var w = text.split(" ");
    var i = 1; var kind = 0;
    while (i < w.length - 1) { kind = VERBS[w[i]]; if (kind == 1 || kind == 2 || kind == 3) { break; } i++; }
    if (i >= w.length - 1) { return; }
    var crit = kind == 2;
    var n = i;
    if (w[i - 1] == "critically") { crit = true; n = i - 1; }
    var src = w.slice(0, n).join(" ");
    var dst = w.slice(i + 1).join(" ");
    var ability = "Melee";
    if (w[0] == "Your") { ability = w.slice(1, n).join(" "); src = "You"; }
    else {
        var q = src.indexOf("'s ");
        if (q > 0) { ability = src.substring(q + 3, src.length); src = src.substring(0, q); }
    }
    if (ability == "offhand") { ability = "Offhand"; }
    if (dst == "you" || dst == "yourself") { dst = "You"; }
    var now = clock(line); lineAt = now;
    vote(src, ability);
    if (kind == 3) {
        learn(src, dst, true);
        if (fight != null && now - fight.last <= IDLE) { both(src, "heal", ability, amount, crit); }
        return;
    }
    if (src == dst) { return; }
    var type = STRIKES[w[i]];       // "slashes ... for 21." or "hits ... for 21 fire damage."
    if (type == undefined) { type = line.substring(at + 5, line.length).split(" "); type = type[2] != undefined && type[2].substring(0, 6) == "damage" ? type[1] : "other"; }
    learn(src, dst, false);
    if (fight != null && now - fight.last > IDLE) { endFight(); }
    if (fight == null) {
        fight = newFight(); fight.first = now; if (fights.length > 0) { remember(fights[fights.length - 1], now); }
        for (i = 0; i < early.length; i++) { if (now - early[i].at <= 5) { count(fight, early[i].who, early[i].what, early[i].at); } }
        early = []; carry(now);
    }
    fight.last = now; struck = true;
    both(src, "dmg", ability, amount, crit, undefined, type);
    both(dst, "taken", ability, amount, crit, src, type); fear(dst, src, ability, amount, now); if (src == "You" && side[dst] != 1) { mine(dst, ability, amount); }
    if (side[dst] == 2) {
        var s = fight.foes[dst]; if (s == undefined) { s = 0; }
        s += amount; fight.foes[dst] = s;
        if (s > fight.best) { fight.best = s; fight.name = dst; }
    }
}

// ---------------------------------------------------------------- classes and ability icons
// DamageMeter.txt: lines "i<first letter>|ability~icon|...|" and "c<first letter>|ability~class.class|...|".
// The log names no classes, but most class abilities belong to one class only. Every different ability a player uses is one
// vote, shared between the classes that have it. Players have one-word names, so guards and the like get no class.
var table = undefined; var bases = {}; var icons = {}; var owners = {}; var votes = {}; var klass = {};

function readTable(src) {
    table = {};
    if (src == undefined) { return; }
    var part = src.split("\n");
    for (var i = 0; i < part.length; i++) { if (part[i].length > 3) { table[part[i].substring(0, 2)] = part[i]; } }
}
function find(kind, name) {      // the value of a name in the table, or ""
    var s = table[kind + name.charAt(0)]; if (s == undefined) { return ""; }
    var at = s.indexOf("|" + name + "~"); if (at < 0) { return ""; }
    at += name.length + 2; return s.substring(at, s.indexOf("|", at));
}
function madeOf(s, from, to) {   // only characters between the two
    for (var i = 0; i < s.length; i++) { var c = s.charCodeAt(i); if (c < from || c > to) { return false; } }
    return s.length > 0;
}
function base(ability) {         // without the rank: "Butcher V", "Smite (Rank 2)", "Flesh Rot (3)"
    var b = bases[ability]; if (b != undefined) { return b; }
    var at = ability.lastIndexOf(" "); b = ability;
    if (at > 0) {
        var end = ability.substring(at + 1, ability.length); var cut = at; var n = end.length - 1;
        if (end.charAt(n) == ")") {
            if (end.charAt(0) == "(") { end = end.substring(1, n); }
            else { end = ability.substring(at - 6, at) == " (Rank" ? end.substring(0, n) : ""; cut = at - 6; }
            if (madeOf(end, 48, 57)) { b = ability.substring(0, cut); }
        } else if (madeOf(end, 48, 57) || (madeOf(end, 73, 88) && madeOf(end.split("I").join("").split("V").join("") + "X", 88, 88))) { b = ability.substring(0, at); }
    }
    bases[ability] = b; return b;
}
var CLASS_IDS = {}; var CLASS_STAT = 304; var me = {name: "", cls: -1, hate: undefined}; var aim = "";     // your own character, as the client knows it
var ids = [18, 20, 22, 24, 28, 29, 31, 34, 39, 41, 43, 44]; for (var ci = 0; ci < 12; ci++) { CLASS_IDS[ids[ci]] = ci; }
function whoAmI() {
    var c = _global.com.GameInterface.Game.Character; if (c == undefined) { return; }
    c = c.GetClientCharacter(); if (c == undefined) { return; }
    var n = c.GetName(); if (n == undefined || n == "") { return; }
    var k = CLASS_IDS[c.GetStat(CLASS_STAT, 2)]; if (k == undefined) { k = -1; }
    // Hate modifier in percent, and the two ratings on top of it: at level 80, 36.6 points are 1%
    var h = c.GetStat(170, 2); var up = c.GetStat(491, 2) - c.GetStat(488, 2); var lv = c.GetStat(54, 2);
    var all = h == 0 && up == 0 ? undefined : Math.round(1000 + h * 10 + up * 10 / (lv * 0.4 + 4.6)); if (!(all >= 200 && all <= 3000)) { all = undefined; }
    if (n == me.name && k == me.cls) { me.hate = all; return; }
    if (n != me.name) { votes.You = undefined; klass.You = undefined; }
    me = {name: n, cls: k, hate: all}; if (k >= 0) { klass.You = k; }
    if (panel != undefined && opt.name == "") { panel.name.text = n; }
    dirty = true;
}
function vote(name, ability) {
    if (name == "You" && me.cls >= 0) { return; }
    var b = base(ability); var c = owners[b]; var i;
    if (c == undefined) {
        c = find("c", b); c = c == "" ? [] : c.split(".");
        for (i = 0; i < c.length; i++) { c[i] = Number(c[i]); }
        owners[b] = c;
    }
    if (c.length == 0 || name.indexOf(" ") >= 0) { return; }
    var v = votes[name];
    if (v == undefined) { v = {seen: {}, score: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]}; votes[name] = v; }
    var n = v.seen[b] == undefined ? 1 : v.seen[b] + 1; v.seen[b] = n;
    if (n != 1 && (n != 10 || c.length > 1)) { return; }
    var best = 0; var next = 0; var score = v.score;
    for (i = 0; i < c.length; i++) { score[c[i]] += n == 1 ? 1 / c.length : 0.31; }
    for (i = 0; i < 12; i++) { if (score[i] > score[best]) { best = i; } }
    for (i = 0; i < 12; i++) { if (i != best) { next = Math.max(next, score[i]); } }
    // Some abilities also come from items or other players, so one is not enough: two different ones, or ten uses of one
    if (score[best] > 1.3 && score[best] - next > 0.3) { klass[name] = best; }
}
function iconOf(ability) {       // -1 when there is none
    var i = icons[ability]; if (i != undefined || table == undefined) { return i == undefined ? -1 : i; }
    var s = find("i", base(ability)); i = s == "" ? -1 : Number(s);
    icons[ability] = i; return i;
}

// ---------------------------------------------------------------- the switch for the script's rounds, the other half is in basic.lua
// On a loading screen the client sends the script's lines as chat, so the rounds must be over before the character is gone. The window
// cannot write files, but basic.lua can. The client runs it again when its graphics are set up again, which any change of the anti-aliasing
// setting does, whatever its value. This may only come from a script's line or from the guimode signal: in the drawing of a frame, and
// that is where onEnterFrame, timers and buttons are, it hangs the client.
// Setting the graphics up takes a second or two in the world, so it is only done while a loading screen hides it.
// state: "" nothing yet, "live", "away" the loading screen is up, "gone" and the character is too, "back" the character never left (a door or
// a respawn on the same map, or a refused teleport), "full" no scripts left, "off" not wanted
var state = ""; var words = 0; var used = 0; var entered = false; var drawnAt = 0; var stateAt = 0;
var aa = new com.GameInterface.DistributedValueBase("AntiAliasMode"); var mode = new com.GameInterface.DistributedValueBase("guimode"); var lastMode = Number(mode.GetValue());
var display = new com.GameInterface.DistributedValueBase("DisplayMode"); var localSplash = new com.GameInterface.DistributedValueBase("ShowLocalTeleSplash");
var fadeIn = new com.GameInterface.DistributedValueBase("SplashScreenFadeInTime"); var fadeOut = new com.GameInterface.DistributedValueBase("SplashScreenFadeOutTime");
// In real fullscreen (0) nothing is drawn while the player is in another program, so basic.lua could not run when a teleport comes then.
function windowed() { return Number(display.GetValue()) != 0; }
function bit(m, b) { return Math.floor(m / b) % 2 == 1; }
function note(what) { com.GameInterface.LogBase.Print(5, "Bloodletter", what); }       // a line in the game's own log, to see afterwards what happened
function relay(what) {
    if (lacking) { return; }
    words += 1; note("window: " + what + " " + words);
    var was = Number(aa.GetValue()); aa.SetValue(was == 0 ? 1 : 0); aa.SetValue(was);
}
var begun = true;                // the rounds began on this map. If not, the player left again first, and the scripts of that map may still count
function arrived() {             // from auto_login and auto_teleport, so the character is there. The rounds start 8 s later
    if (lacking) { return; }
    if (entered) { entered = false; return; }
    if (state == "live" || (state == "off" && ms() - stateAt < 9000)) { return; }      // the login calls several times, because this window may still be loading
    var login = state == ""; enter(); if (login) { used += 7; }      // those calls are scripts too
}
function enter() {
    bodies = []; blows = []; owed = []; stray = {}; aimed = undefined; heldBody = undefined; aimId = 0; aim = "";
    var held = state != "" || words == 0; stateAt = ms(); if (state != "back") { used = begun ? 7 : used + 7; begun = false; }
    if (windowed()) { state = "live"; relay("arrived"); return; }
    state = "off"; begun = true; if (held && ms() - drawnAt < 1000) { relay("stopped"); }
}
// The client takes the 1 away while the player talks to somebody (16) and while the interface is hidden (128). The character is still there then, the
// script's lines are obeyed as ever and no loading screen will come to start the rounds again: they just go on.
function present(m) { return bit(m, 1) || bit(m, 16) || bit(m, 128); }
function modeChanged() {         // 1 the character is there, 32 a loading screen is up, 64 logging out: there the client drops all scripts itself
    var m = Number(mode.GetValue()); var there = present(m); var screenUp = bit(m, 32);
    var leaves = (screenUp && !bit(lastMode, 32)) || (!there && present(lastMode));      // the last screen may still be up when the script starts
    if (bit(m, 16) && !bit(lastMode, 16)) { note("talking"); } if (bit(m, 128) && !bit(lastMode, 128)) { note("interface hidden"); } if (bit(m, 64) && !bit(lastMode, 64)) { note("logging out"); }
    lastMode = m; if (lacking) { return; } if (leaves || bit(m, 64)) { doorScreens(true); }
    if (bit(m, 64)) { state = ""; entered = false; begun = true; return; }
    var early = state == "" && !there && (windowed() || ms() - drawnAt < 1000);      // before the first call: the login script still has lines to say
    if ((state == "live" || state == "back" || early) && leaves) { state = there ? "away" : "gone"; stateAt = ms(); relay("leaving"); return; }
    if (state == "gone" && there && ms() - stateAt < 200) { state = "back"; relay("returned"); return; }      // "/reloadui" takes the 1 away and gives it back at once, no map loads that fast
    if (state == "gone") { if (there) { entered = true; enter(); } return; }        // a new map, and the screen still hides it
    if (state != "away") { return; }
    if (!there) { state = "gone"; return; }
    if (!screenUp) { stayed(); }
}
// A teleport on the same map only moves the character: the client never unloads it, so there no line can go out as chat. The loading screen it
// shows is a picture, and a setting of the character that no window of the game offers. After a few of them on one map the client is told to
// leave it out, because each one costs scripts, see stayed(). The setting is put back before the next map and before the client saves it.
var bare = false;
function doorScreens(on) {
    if (on != bare || (!on && !localSplash.GetValue())) { return; }      // a player who has them turned off keeps them off
    bare = !on; localSplash.SetValue(on); note("door screens " + (localSplash.GetValue() ? "on" : "off"));
}
// The client allows 50 scripts until all their lines are done, and the rounds never are: every loading screen on the same map takes some, and
// so does every 9200th round. A new map starts from none.
function stayed() {
    stateAt = ms(); var hidden = Number(fadeIn.GetValue()) >= 1 || Number(fadeOut.GetValue()) == 0; used += hidden ? 2 : 4;
    if (used > 44) { state = "full"; return; }
    if (used > 20) { doorScreens(false); }
    state = "back"; relay(hidden ? "returned" : "refused");      // "refused": the script may not have met the guard yet, so it has to wait there
}

// ---------------------------------------------------------------- following the log
// The client names a log by the minute it was opened, so every minute has its own file. While the script closes the log every
// round, the file just closed is the one named by the round before. A file that the client has moved on from can be read any time.
var files = [];                  // logs still to be read, oldest first: {name, pos: characters already read, tries}
var opened = ""; var beat = 0; var rounds = 0;         // the log the script last opened, and when it last called
var LIVE_MAX = 400000;           // characters. From about 540,000 on the client's loader keeps the file so long that every reopening fails, so the rest waits for the next file
var hold = 8; var calm = 0; var probe = false; var asking = undefined; var askedAt = 0; var askedFrame = 0; var good = 0; var born = ms(); var frames = 0;
var hitAt = 0; var hooked = undefined;                 // the last fighting seen: out of combat the log is read less often
var queue = []; var queueAt = 0; var dirty = false;

function logNow() {
    var d = new Date();
    return "CombatLog-" + d.getFullYear() + "-" + two(d.getMonth() + 1) + "-" + two(d.getDate()) + "_" + two(d.getHours()) + two(d.getMinutes()) + ".txt";
}
// A read is only possible in one of the script's rounds, so the nearest one is taken and the difference is made up for by the next
// reads: 0.4 s is 0.3, 0.6 and 0.3 s. Only differences of times are ever calculated, because the client's numbers are too short for more.
var lag = 0;
function gap(now) { return now - hitAt < 10000 ? opt.poll * 100 : Math.max(opt.poll * 100, 1200); }
function due(now) { var g = gap(now); return g <= 300 || now - askedAt + lag >= g - 150; }
function tick() {                // the log is closed until this returns
    var v = Number(script.GetValue()); if (v == 0) { check(); return; } if (v == 2) { showAll(); return; } if (v == 5) { arrived(); return; }
    var now = ms(); beat = now; rounds += 1;
    begun = true; if (state == "" || state == "back") { state = "live"; } if (rounds % 9200 == 0) { used += 1; } if (state == "live" && !windowed()) { state = "off"; doorScreens(true); relay("leaving"); return; }
    if (opened != "") {
        if (files.length == 0 || files[files.length - 1].name != opened) { files.push({name: opened, pos: 0, tries: 0}); if (files.length > 60) { files.shift(); } }
        if (files.length == 1 && asking == undefined && due(now) && files[0].pos < LIVE_MAX && patience(files[0].pos) <= 48) { ask(true, now); probe = true; letGo(patience(files[0].pos)); }
    }
    opened = logNow();
}
function patience(size) { return hold * (1 + size / 1000000); }     // ms: a big file takes the reader longer, and so does a busy computer
// The script calls once more right after it opened the log again. The window cannot see whether that worked, but it can ask for the
// file: while the client is writing it nobody gets it. An answer with text means the reader still had the file, so it needs longer.
function check() {
    if (!probe) { return; }
    probe = false; if (opened != files[0].name) { return; }
    var lv = new LoadVars(); lv.onData = function(src) { settle(src == undefined || src.length == 0); }; lv.load(LOG_DIR + opened);
}
function settle(fine) {
    if (!fine) { hold = Math.min(hold + 2, 32); calm = 0; return; }
    calm += 1; if (calm > 50) { calm = 0; hold = Math.max(hold - 1, 8); }      // 8 ms: of 31 reads with 8 none failed, with 7 three, with 5 seventeen
}
function letGo(wait) {           // from the next change of the clock on, which moves in steps of up to 16 ms; a big file takes longer
    var t = ms(); while (ms() == t) { }
    t = ms(); while (ms() - t < wait) { }
}
function ask(live, now) {
    var lv = new LoadVars(); lv.file = files[0]; lv.live = live; lv.at = now;
    lv.last = !live || logNow() != files[0].name;      // nothing will be added to this file
    if (live) { lag = Math.max(-300, Math.min(300, lag + (now - askedAt) - gap(now))); }
    asking = lv; askedAt = now; askedFrame = frames;
    lv.onData = function(src) { if (this == asking) { asking = undefined; answer(this, src); } };
    lv.load(LOG_DIR + files[0].name);
}
function answer(lv, src) {
    var f = lv.file;
    if (files[0] != f) { return; }
    if (src == undefined || src.length == 0) {
        f.tries += 1; if (!lv.live && f.tries > 20) { files.shift(); }
        return;
    }
    var n = src.length; good = lv.at; f.tries = 0;
    if (n > f.pos) { queue = queue.slice(queueAt).concat(src.substring(f.pos, n).split("\n")); queueAt = 0; f.pos = n; }
    if (lv.last) { files.shift(); }
}
function drain() {
    var n = 0; var t = ms();
    while (queueAt < queue.length && n < 200) {
        parseLine(queue[queueAt]); queueAt++; n++;
        if (n % 20 == 0 && ms() - t > 4) { break; }
    }
    if (n > 0 && queueAt >= queue.length) { queue = []; queueAt = 0; dirty = true; }
    if (struck) { struck = false; hitAt = t; }
}
function step() {
    frames += 1; drawnAt = ms(); if (!inWorld && !listed) { own(); }
    if (asking != undefined && frames - askedFrame > 300) { asking = undefined; }
    if (table != undefined) { drain(); }
    if (files.length > 1 && asking == undefined && queue.length == 0) { ask(false, ms()); }
    if (changed && frames % 4 == 0) { changed = false; dress(); }
    look(drawnAt); if (dirty) { draw(); }
    glide(drawnAt - glideAt); glideAt = drawnAt;
}
var glideAt = 0;
function glide(d) {              // the bars reach their new length in about a quarter of a second, at any frame rate
    var part = Math.min(1, d / 80);
    for (var i = 0; i < wins.length; i++) {
        var w = wins[i]; if (!w.moving) { continue; }
        w.moving = false;
        for (var j = 0; j < w.rows.length; j++) {
            var q = w.rows[j]; if (!q._visible || q.len == q.goal) { continue; }
            q.len += (q.goal - q.len) * part; if (Math.abs(q.goal - q.len) < 0.4) { q.len = q.goal; } else { w.moving = true; }
            q.bar._xscale = q.len;
        }
    }
}
function hitSeen(id, text) { hitAt = ms(); blow(id, text); }
function hook() {                // the signal belongs to the client's own windows and may be made after this one
    var s = _global.com.GlobalSignal.SignalDamageInfo;
    if (s != undefined && s != hooked) { hooked = s; s.Connect(hitSeen, root); }
}

// ---------------------------------------------------------------- what a window lists
// mode, sel: 0 current, 1.. fights counted back, -1 overall.   first: first row shown
// detail: the player whose abilities are listed.   ability: the key of the ability whose numbers are listed
function home(w) { w.detail = null; w.ability = null; w.pick = false; w.first = 0; }
function back(w) { if (w.ability != null) { w.ability = null; } else { w.detail = null; } w.first = 0; show(w); }
function named(name) { return name != "You" ? name : (opt.name != "" ? opt.name : (me.name != "" ? me.name : name)); }
function shown(w) {
    if (w.sel == -1) { return overall; }
    if (w.sel == 0 && fight != null) { return fight; }
    var i = fights.length - (w.sel == 0 ? 1 : w.sel);
    return i >= 0 && fights[i] != undefined ? fights[i] : newFight();
}
function seconds(f) {
    var s = f == overall ? f.secs + (fight != null ? fight.last - fight.first + 1 : 0) : f.last - f.first + 1;
    return s < 1 ? 1 : s;
}
function decimal(n, of) {        // n tenths or hundredths. A division would show as 38.4000015258789 in the client, see ms()
    var whole = Math.floor(n / of); var rest = n - whole * of;
    return whole + "." + (of == 100 && rest < 10 ? "0" : "") + rest;
}
// Export. A window cannot write to a chat channel, only print in the player's own chat. So it prints a link; the page behind it
// shows the numbers and has a link per channel, and that one runs the script "bloodlettershare" with the numbers as its arguments.
// Arguments end at a space, and the quotes and brackets would end the link, so those are replaced.
var CHANNELS = ["group", "raid", "guild", "say"]; var SHARED = 10; var TAGS = ["Barb", "Guard", "Conq", "PoM", "ToS", "BS", "DT", "Sin", "Ranger", "Necro", "HoX", "Demo"];
var SPACE = "&nbsp;";
function swap(text, a, b) { return text.split(a).join(b); }
function plain(text) { return swap(swap(swap(swap(text, "\"", ""), "'", "`"), "<", ""), ">", ""); }
function share(w) {
    if (w.pick) { w.pick = false; show(w); }
    var f = shown(w); var got = listing(w, f); var rows = got.rows; var i; var m = MODES[w.mode]; var a;
    if (rows.length == 0) { return; }
    var title = (w.detail != null ? named(w.detail) + ": " : "") + (w.ability != null ? w.ability : m.title) + ", " + (got.on != undefined && w.detail == null ? got.on : w.sel == -1 ? "overall" : (f.name != "" ? f.name : "last fight")) + ", " + time(seconds(f));
    title = plain(title); var page = "<font color=#ffcc00>" + title + "</font><br>"; var words = " " + swap(title, " ", SPACE);
    for (i = 0; i < rows.length && i < SHARED; i++) {
        a = rows[i]; a = plain(a.text + (a.cls >= 0 ? " [" + TAGS[a.cls] + "]" : "") + (w.ability != null ? ": " : "  ") + a.right);
        page += "<br>" + a; words += " " + swap(a, " ", SPACE);
    }
    page += "<br><br>Send to:";
    for (i = 0; i < CHANNELS.length; i++) { page += " <a href='chatcmd:///bloodlettershare " + CHANNELS[i] + words + "'>[" + CHANNELS[i] + "]</a>"; }
    com.GameInterface.UtilsBase.PrintChatText("<a href=\"text://" + page + "\">[" + NAME + ": " + title + "]</a> Click to look at it or send it.");
}
function short(n) {
    if (n >= 1000000) { return decimal(Math.floor(n / 10000), 100) + "M"; }
    if (n >= 10000) { return decimal(Math.floor(n / 100), 10) + "k"; }
    return "" + Math.floor(n);
}
function time(s) { return Math.floor(s / 60) + ":" + two(s % 60); }
function hue(name) { return klass[name] == undefined ? NOCLASS : COLORS[klass[name]]; }
function byValue(a, b) { return a.value != b.value ? b.value - a.value : (a.name < b.name ? -1 : 1); }
function choose(w) { w.pick = !w.pick; w.first = 0; show(w); }
function amount(f, id) {         // what all friends did in a fight
    var sum = 0; for (var n in f.who) { if (side[n] == 1) { sum += f.who[n][id]; } }
    return sum;
}
function choices(w) {            // the list of fights; name is the value of w.sel that shows the fight
    var out = []; var id = MODES[w.mode].id; var i; var f; var sum;
    var line = function(sel, text, f, bar) {
        var none = id == "buffs" || id == "threat"; sum = none ? 0 : amount(f, id);
        out.push({name: sel, text: (w.sel == sel ? "> " : "") + text, right: time(seconds(f)) + (none ? "" : "  " + short(sum)), value: bar ? sum : 0, color: w.sel == sel ? 0x9A7A2A : 0x5A5240, cls: -2, icon: -1});
    };
    line(-1, "Overall", overall, false);
    if (fight != null) { line(0, "Current" + (fight.name != "" ? ": " + fight.name : ""), fight, true); }
    else if (fights.length > 0) { line(0, "Newest, and every new one", fights[fights.length - 1], false); }
    for (i = fights.length - 1; i >= 0; i--) {
        f = fights[i]; var m = Math.floor(f.first / 60); line(fights.length - i, two(Math.floor(m / 60) % 24) + ":" + two(m % 60) + "  " + (f.name != "" ? f.name : "Fight"), f, true);
    }
    return {rows: out, total: 0};
}
function listing(w, f) {         // rows: {name: what a click opens, text, right, value: length of the bar, color, cls, icon}
    if (w.pick) { return choices(w); }
    if (MODES[w.mode].id == "buffs") { return buffRows(w, f); }
    if (MODES[w.mode].id == "threat") { return threatRows(w, f); }
    var out = []; var m = MODES[w.mode]; var id = m.id; var secs = seconds(f); var i; var total = 0; var p = f.who[w.detail]; var a;
    if (w.ability != null) { a = p == undefined ? undefined : p.ab[id][w.ability]; return a == undefined ? {rows: out, total: 0} : {rows: numbers(w, p, a), total: a.sum}; }
    if (w.detail != null) {
        if (p != undefined) {
            var set = p.ab[id];
            for (var k in set) {
                a = set[k];
                out.push({name: a.key, text: a.from == undefined ? a.name : a.name + " - " + named(a.from), value: a.sum, color: tint(id, a), icon: iconOf(a.name), cls: -2,
                    note: a.from == undefined ? Math.round(a.crits * 100 / a.n) + "% crit" : a.n + (a.n == 1 ? " hit" : " hits")});
            }
        }
    } else {
        for (var n in f.who) {
            var v = f.who[n][id];
            if (side[n] == 1 && v > 0) {
                out.push({name: n, text: named(n), value: v, note: m.rate ? short(v / secs) : "", color: hue(n), cls: klass[n] == undefined ? -1 : klass[n], icon: -1});
            }
        }
    }
    out.sort(byValue);
    for (i = 0; i < out.length; i++) { total += out[i].value; }
    for (i = 0; i < out.length; i++) {
        a = out[i]; a.text = (i + 1) + ". " + a.text;
        a.right = m.id == "deaths" ? "" + a.value : short(a.value) + " (" + a.note + ", " + decimal(Math.floor(a.value * 1000 / total), 10) + "%)";
    }
    return {rows: out, total: total};
}
function typesOf(a) {            // most damage first
    var out = []; for (var k in a.types) { out.push(k); }
    out.sort(function(x, y) { return a.types[y] - a.types[x]; }); return out;
}
function tint(id, a) {           // an ability's bar: green for healing, else by the type that did most of its damage
    if (id == "heal") { return HEALING; }
    var c = TYPES[typesOf(a)[0]]; return c == undefined ? NOCLASS : c;
}
function numbers(w, p, a) {      // everything the log says about one ability
    var out = []; var id = MODES[w.mode].id; var spell = base(a.name); var c = p.casts[spell]; var hit = p.landed[spell];
    var line = function(text, right, value) { out.push({name: "", text: text, right: right, value: value, color: tint(id, a), cls: -2, icon: out.length == 0 ? iconOf(a.name) : -1}); };
    if (id == "taken") { line("From", named(a.from), 0); } else { line("Casts", c == undefined ? "not in the log" : "" + c, 0); }
    if (id != "heal") { line("Damage type", typesOf(a).join(", ").split("other").join("not named"), 0); }
    line(id == "heal" ? "Heals" : "Hits", "" + a.n, a.n);
    line("Crits", a.crits + " (" + Math.round(a.crits * 100 / a.n) + "%)", a.crits);
    if (id == "dmg") {           // the log names no ability when something misses, so casts without damage stand in for it, where a cast normally does damage at once
        if (hit != undefined && hit * 2 >= c) { c -= hit; if (p.open[spell] != undefined && lineAt - p.open[spell] <= LAND) { c -= 1; } line("Casts without damage", "" + c + (c > 0 ? " (likely missed)" : ""), 0); }
        line("Misses, all abilities", "" + p.misses, 0);
    }
    line("Average", short(a.sum / a.n), 0); line("Lowest", short(a.min), 0); line("Largest", short(a.max), 0);
    return out;
}
function turn(w, by) {
    home(w); w.sel += by;
    if (w.sel > fights.length) { w.sel = -1; }
    if (w.sel < -1) { w.sel = fights.length; }
    show(w);
}
// The setting "dps_tick" and the empty texts for the chat lines of "/logcombat" are files in the folders Gui and text beside the game's program. The client reads
// them once, when it starts. Without them each round would write into the player's chat, so there are no rounds then. basic.lua puts missing files back, and from
// the next start on they count.
var SETTINGS = com.GameInterface.DistributedValueBase; var lacking = false; var putBack = 0; var skipped = false;      // skipped: basic.lua found every file at this start, and still the game did not read them
function lookForFiles() {
    if (!SETTINGS.DoesVariableExist("dps_tick")) { SETTINGS.AddVariable("dps_tick", 0, false); lacking = true; }      // so that "/bloodletter" can still show the window
    if (com.Utils.LDBFormat.LDBGetText(160, 125530884) == "You have already started logging combat messages.") { lacking = true; }
    if (!lacking) { return; }
    note("files were missing at the start");
    var look = function(name, part) { var lv = new LoadVars(); lv.onData = function(src) { if (src != undefined && src.length > 0 && (part == "" || src.indexOf(part) >= 0)) { putBack += 1; } }; lv.load(LOG_DIR + name); };
    look("Gui/Default/Variables.xml", "dps_tick"); look("text/en/00000160.tdbc", "");
    var last = new LoadVars(); last.onData = function(src) { skipped = src != undefined && src.indexOf("basic.lua last did") >= 0 && src.indexOf("files were missing") < 0; note(skipped ? "the files are there but were not read" : "the files were not there"); }; last.load(LOG_DIR + "Scripts/bloodletterstate");
}
function hint() {
    if (lacking && putBack == 2 && skipped) { return "The game skipped the meter's settings.\nPlease send a picture of this to\n@gangsta_2000 on Discord."; }
    if (lacking) { return putBack == 2 ? "One more start is needed.\nClose the game and start it again:\nmissing files were put back." : "Some of the meter's files are missing.\nClose the game, copy everything in the\nzip into the game folder, start it again."; }
    if (state == "off") { return "Live numbers need the display mode\n\"Windowed (Fullscreen)\".\nThey start after the next loading screen."; }
    if (good != 0) { return ""; }
    if (ms() - Math.max(born, stateAt) < 25000) { return "Waiting for the combat log"; }
    return "No combat log yet.\nIt starts after a loading screen.";
}

// ---------------------------------------------------------------- drawing
function box(mc, w, h, color, alpha) {
    mc.clear(); mc.beginFill(color, alpha);
    mc.moveTo(0, 0); mc.lineTo(w, 0); mc.lineTo(w, h); mc.lineTo(0, h); mc.lineTo(0, 0); mc.endFill();
}
function format(tf, size, color, align) {
    var f = new TextFormat(); f.font = "_StandardFont"; f.size = size; f.color = color; f.align = align;
    tf.setNewTextFormat(f); tf.setTextFormat(f);
}
function label(mc, name, x, y, w, h, size, color, align, text) {
    mc.createTextField(name, mc.getNextHighestDepth(), x, y, w, h);
    var tf = mc[name]; tf.selectable = false; tf.multiline = false; tf.wordWrap = false;
    format(tf, size, color, align); tf.text = text;
    return tf;
}
function button(mc, name, x, y, w, h, text, act) {
    var b = mc.createEmptyMovieClip(name, mc.getNextHighestDepth());
    box(b, w, h, 0x3A3630, 100); b._x = x; b._y = y; b.act = act; b.win = mc;
    if (text != "") { label(b, "t", 0, (h - 18) / 2, w, 18, 11, 0xD8C89A, "center", text); }
    b.onRollOver = function() { this._alpha = 70; };
    b.onRollOut = function() { this._alpha = 100; };
    b.onReleaseOutside = b.onRollOut;
    b.onPress = function() { this.act(this.win); };
    return b;
}
function gear(mc, x, y, r) {     // eight teeth around a hole
    var i; var a; var d;
    mc.beginFill(0xD8C89A, 100);
    for (i = 0; i <= 32; i++) {
        a = (i - 0.5) * Math.PI / 16; d = i % 4 < 2 ? r : r * 0.72;
        if (i == 0) { mc.moveTo(x + d * Math.cos(a), y + d * Math.sin(a)); } else { mc.lineTo(x + d * Math.cos(a), y + d * Math.sin(a)); }
    }
    mc.endFill(); mc.beginFill(0x3A3630, 100);
    for (i = 0; i <= 12; i++) {
        a = i * Math.PI / 6; d = r * 0.34;
        if (i == 0) { mc.moveTo(x + d, y); } else { mc.lineTo(x + d * Math.cos(a), y + d * Math.sin(a)); }
    }
    mc.endFill();
}
function screen() {
    var v = Stage.visibleRect;
    // While the window loads, the game still centers it and the corner is somewhere else. It is at 0, 0 right after that.
    return v == undefined ? {x: 0, y: 0, width: Stage.width, height: Stage.height} : {x: 0, y: 0, width: v.width, height: v.height};
}
function keepInside(mc) {
    var v = screen();
    mc._x = Math.round(Math.max(v.x, Math.min(mc._x, v.x + v.width - 60))); mc._y = Math.round(Math.max(v.y, Math.min(mc._y, v.y + v.height - 40)));
}
// The game's window can be smaller than the last time, or change its size while playing. So each of the meter's windows remembers where the player put it
// and how big the screen was then. On a screen of another size it stays as far from the nearer edges as it was and is always completely visible, and
// back on the old size it is where it was. Where the player drags a window to on this screen is left alone, as long as a part of it can be grabbed.
var seenW = 0; var seenH = 0;    // the screen that the windows are placed for
function allIn(mc, wide, high) {
    var v = screen();
    mc._x = Math.round(Math.max(v.x, Math.min(mc._x, v.x + v.width - wide))); mc._y = Math.round(Math.max(v.y, Math.min(mc._y, v.y + v.height - high)));
}
function mark(w) {               // has the player moved or resized it since it was placed?
    if (w.at != undefined && Math.abs(w._x - w.putX) < 0.6 && Math.abs(w._y - w.putY) < 0.6 && w.wide == w.putW && w.high == w.putH) { return; }
    w.at = {x: w._x, y: w._y, wide: w.wide, high: w.high, sw: seenW, sh: seenH}; placed(w);
}
function placed(w) { w.putX = w._x; w.putY = w._y; w.putW = w.wide; w.putH = w.high; }
function along(x, was, now, screenWas, screenNow) { var rest = screenWas - x - was; return screenWas > 0 && x > rest ? screenNow - rest - now : x; }      // nearer to the far edge: keeps the distance to that one
function seat(w, wide, high) {   // wide, high: the screen it was put there on
    var a = w.at; var v = screen(); size(w, a.wide, a.high); w._x = a.x; w._y = a.y;
    if (a.sw == v.width && a.sh == v.height) { keepInside(w); }
    else { w._x = along(a.x, a.wide, w.wide, wide, v.width); w._y = along(a.y, a.high, w.high, high, v.height); allIn(w, w.wide, w.high); }
}
function onTop(i, x, y) { for (var j = 0; j < i; j++) { if (Math.abs(x - wins[j]._x) < 60 && Math.abs(y - wins[j]._y) < BAR) { return true; } } return false; }
function apart(i) {              // two windows would lie on each other, so one could not be seen: beside, above or below the other one
    var w = wins[i]; var v = screen(); var j; var k; var o; var x; var y;
    for (j = 0; j < i && onTop(i, w._x, w._y); j++) {
        o = wins[j];
        for (k = 0; k < 4; k++) {
            x = k == 0 ? o._x - w.wide - 4 : k == 1 ? o._x + o.wide + 4 : o._x; y = k == 2 ? o._y - w.high - 4 : k == 3 ? o._y + o.high + 4 : o._y;
            if (x >= 0 && y >= 0 && x + w.wide <= v.width && y + w.high <= v.height && !onTop(i, x, y)) { w._x = x; w._y = y; break; }
        }
    }
}
function seatAll() {
    var i; var a; var v = screen(); var wide = v.width; var high = v.height; var bigger = false; var same;
    // Settings of versions up to 0.9.6 do not say how big the screen was. A window that no version would have left there was put there on a bigger one.
    for (i = 0; i < wins.length; i++) { a = wins[i].at; if (a.sw == 0 && (a.x > v.width - 60 || a.y > v.height - 40)) { bigger = true; } }
    for (i = 0; i < wins.length; i++) { a = wins[i].at; if (a.sw == 0 && bigger) { wide = Math.max(wide, a.x + a.wide); high = Math.max(high, a.y + a.high); } }
    for (i = 0; i < wins.length; i++) {
        a = wins[i].at; same = a.sw == v.width && a.sh == v.height; seat(wins[i], a.sw == 0 ? wide : a.sw, a.sw == 0 ? high : a.sh);
        if (a.sw == 0 && !bigger) { wins[i].at = undefined; mark(wins[i]); } else if (!same) { apart(i); }
        placed(wins[i]);
    }
}
function watchScreen() {
    var i; var v = screen(); if ((v.width == seenW && v.height == seenH) || v.width < 200 || v.height < 200) { return; }
    for (i = 0; i < wins.length; i++) { mark(wins[i]); }
    seenW = v.width; seenH = v.height; closeMenu();
    seatAll();
    if (panel != undefined) { allIn(panel, 224, 244); } if (greeting != undefined) { allIn(greeting, 340, 222); }
}
function raise(w) { if (front != undefined && w.getDepth() < front.getDepth()) { w.swapDepths(front); } front = w; }     // the front window has the highest depth

// ---------------------------------------------------------------- the rows of a window
function makeRow(w, i) {
    var r = w.list.createEmptyMovieClip("row" + i, i + 1); r.win = w; r.key = ""; r.tone = -1;
    r.createEmptyMovieClip("back", 1); r.createEmptyMovieClip("bar", 2); r.createEmptyMovieClip("icon", 3);
    r.icon.createEmptyMovieClip("bg", 1);
    label(r, "a", 0, 0, 100, 20, 11, 0xFFFFFF, "left", ""); label(r, "b", 0, 0, 100, 20, 11, 0xFFFFFF, "right", "");
    var dark = [new flash.filters.DropShadowFilter(1, 45, 0, 100, 2, 2, 5, 1, false, false, false)]; r.a.filters = dark; r.b.filters = dark;
    r.onPress = function() {
        var t = this.win; raise(t);
        if (t.pick) { var d = t.detail; home(t); t.sel = this.who; if (shown(t).who[d] != undefined) { t.detail = d; } }
        else if (t.detail == null) { t.detail = this.who; } else if (t.ability == null && MODES[t.mode].id != "deaths" && MODES[t.mode].id != "threat") { t.ability = this.who; } else { back(t); return; }
        t.first = 0; show(t);
    };
    r.onRollOver = function() { this.bar._alpha = 70; };
    r.onRollOut = function() { this.bar._alpha = 100; };
    r.onReleaseOutside = r.onRollOut;
    w.rows[i] = r; styleRow(w, r, i);
    return r;
}
function styleRow(w, r, i) {     // for the chosen bar height, font size and window width
    var h = opt.bar; var y = Math.round((h - opt.font * 1.25) / 2 - 2);
    r._x = 2; r._y = i * (h + 1); r.wide = w.wide - 4; r.key = ""; r.tone = -1;
    box(r.back, r.wide, h, 0x0C0B09, 100); r.back._alpha = opt.back;
    r.bar._x = h; r.a._x = h + 1; r.a._y = y; r.b._y = y; r.a._height = opt.font + 10; r.b._height = opt.font + 10;
    format(r.a, opt.font, 0xFFFFFF, "left"); format(r.b, opt.font, 0xFFFFFF, "right");
}
function picture(r, e) {         // a class symbol on the class color, or the ability's own icon
    var key = e.cls == -2 ? "a" + e.icon : "c" + e.cls; var h = opt.bar; var c = r.icon;
    if (r.key == key) { return; }
    r.key = key; if (c.pic != undefined) { c.pic.removeMovieClip(); }
    if (e.cls == -2) { box(c.bg, h, h, 0x0C0B09, 85); } else { box(c.bg, h, h, e.cls < 0 ? e.color : e.color, 60); }
    if ((e.cls == -2 ? e.icon : e.cls) < 0) { return; }
    c.attachMovie(key, "pic", 2); c.pic._xscale = (e.cls == -2 ? h - 1 : h) * 100 / ART; c.pic._yscale = c.pic._xscale;     // ART: size of the attached pictures
}
function fits(w) { return Math.max(0, Math.floor((w.high - LIST) / (opt.bar + 1))); }
function draw() { dirty = false; for (var i = 0; i < wins.length; i++) { show(wins[i]); } }
function show(w) {
    var f = shown(w); var got = listing(w, f); var list = got.rows; var m = MODES[w.mode]; var total = got.total; var room = fits(w); var most = got.most == undefined ? 1 : got.most; var i;
    for (i = 0; i < list.length; i++) { most = Math.max(most, list[i].value); }
    w.first = Math.max(0, Math.min(w.first, list.length - room));
    var view = [w.mode, w.detail, w.ability, w.sel, w.pick, w.first, w.wide, opt.bar].join("|"); var same = view == w.view; w.view = view;     // another view: no gliding from the bars of the last one
    for (var j = 0; j < room || j < w.rows.length; j++) {
        var e = j < room ? list[j + w.first] : undefined; var r = w.rows[j];
        if (e == undefined) { if (r != undefined) { r._visible = false; } continue; }
        if (r == undefined) { r = makeRow(w, j); }
        var fresh = !same || !r._visible || r.len == undefined; r._visible = true; r.who = e.name; picture(r, e);
        if (r.tone != e.color) { r.tone = e.color; box(r.bar, 100, opt.bar, e.color, 80); }
        r.bar._visible = e.value > 0; r.goal = Math.max(1, (r.wide - opt.bar) * e.value / most); if (fresh) { r.len = r.goal; r.bar._xscale = r.goal; } else if (r.len != r.goal) { w.moving = true; }
        r.b.text = e.right; r.b._width = r.wide - 3;
        r.a.text = e.text; r.a._width = Math.max(30, r.wide - opt.bar - r.b.textWidth - 12);
    }
    w.title.text = w.pick ? "< Pick a fight" : w.ability != null ? "< " + w.ability : (w.detail != null ? "< " + named(w.detail) + ": " + m.title : m.title);
    var where = w.sel == -1 ? "Overall" : (w.sel == 0 ? "Current" : "Fight -" + w.sel);
    if (w.ability != null) { where = named(w.detail) + ": " + m.title; } else if (w.sel != -1 && f.name != "") { where += ": " + f.name; }
    if (got.on != undefined && got.on != "" && !w.pick) { where = w.detail == null ? "On " + got.on : "On every creature of the fight"; }
    if (good != 0 && ms() - beat > 10000) { where = state == "off" || state == "full" || (state == "live" && ms() - stateAt > 15000) ? "Stopped until next zone" : "Starts again soon"; }
    w.sum.text = list.length == 0 || w.pick ? "" : m.id == "threat" ? "total " + short(total) + (got.mine == undefined ? "" : "  you " + got.mine + "%") : m.id == "buffs" ? time(seconds(f)) : time(seconds(f)) + "  " + short(total) + (m.rate ? "  " + short(total / seconds(f)) + "/s" : "");
    w.where.text = where; w.where._width = Math.max(40, w.wide - w.sum.textWidth - 30);
    var why = list.length == 0 ? hint() : ""; w.msg.text = why != "" || list.length > 0 || w.pick || m.id != "threat" || w.detail != null ? why : got.on == "" ? "Target a creature to see\nthe threat on it." : "Nobody has threat on it yet.";
}

// ---------------------------------------------------------------- the windows
function size(w, wide, high) {
    var v = screen(); w.wide = Math.round(Math.max(MINW, Math.min(900, wide))); w.high = Math.round(Math.max(MINH, Math.min(v.height, high)));
    box(w.bg, w.wide, w.high, 0x14120F, 100); box(w.head, w.wide, BAR, 0x2A2620, 100); box(w.info, w.wide, 15, 0x1D1A16, 100); box(w.hit, w.wide - 166, BAR, 0, 0);
    w.title._width = w.wide - 172; w.sum._width = w.wide - 6; w.msg._width = w.wide - 20;
    w.bMode._x = w.wide - 164; w.bShare._x = w.wide - 126; w.bPrev._x = w.wide - 98; w.bNext._x = w.wide - 80; w.bClear._x = w.wide - 62; w.bSet._x = w.wide - 36; w.bClose._x = w.wide - 18;
    w.grip._x = w.wide - 10; w.grip._y = w.high - 10;
    style(w); show(w);
}
function style(w) {
    var info = Math.max(8, Math.min(opt.font - 1, 12));
    format(w.title, Math.min(opt.font, 13), 0xF0D890, "left"); format(w.where, info, 0xA8A090, "left"); format(w.sum, info, 0xD8D0C0, "right");
    w.title._y = Math.round((BAR - Math.min(opt.font, 13) * 1.25) / 2 - 2); w.where._y = Math.round(BAR + (15 - info * 1.25) / 2 - 2); w.sum._y = w.where._y;
    w.bg._alpha = opt.back; w.info._alpha = opt.back; w.head._alpha = opt.head;       // an invisible background still catches clicks
    for (var i = 0; i < w.rows.length; i++) { styleRow(w, w.rows[i], i); }
}
function dress() { for (var i = 0; i < wins.length; i++) { style(wins[i]); show(wins[i]); } }
function addWindow(x, y, wide, high, mode) {
    var w = spare.length > 0 ? spare.pop() : makeWindow();
    w._x = x; w._y = y; w.mode = mode; w.sel = 0; w.at = undefined; home(w); w._visible = true;
    wins.push(w); size(w, wide, high); keepInside(w); raise(w);
    return w;
}
function makeWindow() {
    made += 1;
    var w = root.createEmptyMovieClip("win" + made, 100 + made); w.rows = []; w.wide = 300; w.high = 200; w.mode = 0; w.sel = 0; home(w);
    w.createEmptyMovieClip("bg", 1); w.bg.onPress = function() { raise(w); }; w.bg.useHandCursor = false;
    w.createEmptyMovieClip("head", 2); w.createEmptyMovieClip("info", 3); w.info._y = BAR; w.info.win = w;
    w.info.onPress = function() { raise(this.win); choose(this.win); };             // the line under the title opens the list of fights
    w.info.onRollOver = function() { this.win.arrow._alpha = 50; };
    w.info.onRollOut = function() { this.win.arrow._alpha = 100; };
    w.info.onReleaseOutside = w.info.onRollOut;
    var arrow = w.createEmptyMovieClip("arrow", 5); arrow._x = 5; arrow._y = BAR + 5;
    arrow.beginFill(0xD8C89A, 100); arrow.moveTo(0, 0); arrow.lineTo(8, 0); arrow.lineTo(4, 5); arrow.lineTo(0, 0); arrow.endFill();
    w.createEmptyMovieClip("list", 4); w.list._y = LIST;
    label(w, "title", 4, 1, 100, 20, 11, 0xF0D890, "left", ""); label(w, "where", 14, 19, 100, 18, 10, 0xA8A090, "left", ""); label(w, "sum", 2, 19, 100, 18, 10, 0xD8D0C0, "right", "");
    var msg = label(w, "msg", 10, LIST + 2, 100, 60, 11, 0xD8C89A, "center", ""); msg.multiline = true; msg.wordWrap = true;
    var hit = w.createEmptyMovieClip("hit", w.getNextHighestDepth()); hit.win = w;
    hit.onPress = function() { raise(this.win); this.sx = this.win._x; this.sy = this.win._y; this.win.startDrag(false); };
    hit.onRelease = function() {
        var t = this.win; t.stopDrag(); keepInside(t);
        if (Math.abs(t._x - this.sx) + Math.abs(t._y - this.sy) < 3) { if (t.pick) { choose(t); } else if (t.detail != null) { back(t); } }
    };
    hit.onReleaseOutside = hit.onRelease;
    button(w, "bMode", 0, 2, 36, 16, "Mode", function(t) { raise(t); if (menuFor == t) { closeMenu(); } else { openMenu(t); } });
    button(w, "bShare", 0, 2, 26, 16, "Exp", function(t) { share(t); });
    button(w, "bPrev", 0, 2, 16, 16, "<", function(t) { turn(t, 1); });
    button(w, "bNext", 0, 2, 16, 16, ">", function(t) { turn(t, -1); });
    button(w, "bClear", 0, 2, 24, 16, "Clr", function(t) { resetData(); draw(); });
    gear(button(w, "bSet", 0, 2, 16, 16, "", function(t) { if (panel == undefined) { settings(t); } else { closeSettings(); } }), 8, 8, 6);
    button(w, "bClose", 0, 2, 16, 16, "x", function(t) { if (wins.length > 1) { dropWindow(t); } else { hideAll(); } });
    var grip = w.createEmptyMovieClip("grip", w.getNextHighestDepth()); box(grip, 10, 10, 0x8A8068, 80); grip.win = w;
    grip.onPress = function() {
        raise(this.win); this.onMouseMove = function() { size(this.win, this.win._xmouse + 5, this.win._ymouse + 5); };
    };
    grip.onRelease = function() { delete this.onMouseMove; };
    grip.onReleaseOutside = grip.onRelease;
    if (front == undefined) { front = w; }
    return w;
}
// The list that the Mode button opens, below the title bar or above the window when there is no room. A click anywhere else closes it.
var menu = undefined; var menuFor = undefined;
function openMenu(w) {
    var i; var b; var v = screen(); var h = opt.bar + 1; var wide = Math.round(60 + opt.font * 8); var high = MODES.length * h + 3;
    if (menu == undefined) {
        menu = root.createEmptyMovieClip("modeMenu", 8900); menu.createEmptyMovieClip("bg", 1); menu.bg.onPress = function() { }; menu.bg.useHandCursor = false;
        for (i = 0; i < MODES.length; i++) { b = button(menu, "m" + i, 2, 2, 10, 10, " ", function(t) { pickMode(this.mode); }); b.mode = i; }
    }
    box(menu.bg, wide, high, 0x6A6250, 100); menuFor = w; menu.wide = wide; menu.high = high;
    for (i = 0; i < MODES.length; i++) {
        b = menu["m" + i]; box(b, wide - 4, opt.bar, i == w.mode ? 0x5E4A1C : 0x2A2620, 100); b._y = 2 + i * h; b._alpha = 100;
        b.t._x = 4; b.t._width = wide - 10; b.t._height = opt.font + 10; b.t._y = Math.round((opt.bar - opt.font * 1.25) / 2 - 2); format(b.t, opt.font, i == w.mode ? 0xF0D890 : 0xE6DFD0, "left"); b.t.text = MODES[i].title;
    }
    menu._x = Math.round(Math.max(v.x, Math.min(w._x + w.bMode._x, v.x + v.width - wide))); menu._y = w._y + BAR;
    if (menu._y + high > v.y + v.height) { menu._y = Math.max(v.y, w._y - high); }
    menu._visible = true;
}
function closeMenu() { if (menuFor != undefined) { menuFor = undefined; menu._visible = false; } }
function pickMode(m) { var w = menuFor; closeMenu(); w.mode = m; w.ability = null; w.pick = false; w.first = 0; show(w); }
function clicked() {             // the Mode button closes the list by itself
    if (menuFor == undefined) { return; }
    var b = menuFor.bMode; if (b._xmouse >= 0 && b._xmouse < 36 && b._ymouse >= 0 && b._ymouse < 16) { return; }
    if (!(menu._xmouse >= 0 && menu._xmouse < menu.wide && menu._ymouse >= 0 && menu._ymouse < menu.high)) { closeMenu(); }
}
function dropWindow(w) {         // only hidden, and used again for the next new window
    var i; var left = [];
    for (i = 0; i < wins.length; i++) { if (wins[i] != w) { left.push(wins[i]); } }
    wins = left; w._visible = false; spare.push(w); values();
}
function firstPlace() { var v = screen(); return {x: v.x + v.width - 340, y: v.y + v.height * 0.45}; }
function another() {             // a new window below the last one, or beside it, with a view no other window has
    var i; var m = 0; var used = []; var last = wins[wins.length - 1]; var v = screen();
    if (wins.length >= MOST) { return; }
    for (i = 0; i < wins.length; i++) { used[wins[i].mode] = true; }
    while (m < MODES.length - 1 && used[m]) { m += 1; }
    if (used[m]) { m = 0; }
    var x = last._x; var y = last._y + last.high + 4;
    if (y + last.high > v.y + v.height) { y = last._y; x = last._x - last.wide - 4; if (x < v.x) { x = last._x + last.wide + 4; } }
    addWindow(x, y, last.wide, last.high, m); values();
}
function defaults() {
    var p = firstPlace(); reset();
    while (wins.length > 1) { dropWindow(wins[wins.length - 1]); }
    wins[0].mode = 0; wins[0]._x = p.x; wins[0]._y = p.y; size(wins[0], 300, 200); keepInside(wins[0]);
    changed = true; panel.name.text = me.name; values();
}

// ---------------------------------------------------------------- the settings
var changed = false;
function setter(p, y, text, name, act) {
    label(p, "l" + name, 10, y, 110, 18, 11, 0xD8D0C0, "left", text);
    button(p, name + "Less", 126, y, 18, 18, "-", function(t) { act(-1); changed = true; values(); });
    label(p, name, 146, y, 48, 18, 11, 0xFFFFFF, "center", "");
    button(p, name + "More", 196, y, 18, 18, "+", function(t) { act(1); changed = true; values(); });
}
function values() {
    if (panel == undefined) { return; }
    panel.poll.text = Math.floor(opt.poll / 10) + "." + (opt.poll % 10) + " s"; panel.bar.text = "" + opt.bar; panel.font.text = "" + opt.font;
    panel.back.text = opt.back + "%"; panel.head.text = opt.head + "%";
    panel.windows.text = wins.length + " of " + MOST + " windows"; panel.bNew._alpha = wins.length < MOST ? 100 : 40;
}
function between(n, low, high) { return n >= low ? Math.min(high, n) : low; }
function settings(w) {
    var v = screen(); if (panelClip == undefined) { makePanel(); }
    var p = panelClip; panel = p; p.name.text = opt.name != "" ? opt.name : me.name;
    p._x = w._x - 230; p._y = w._y; if (p._x < v.x) { p._x = w._x + w.wide + 6; }
    keepInside(p); values(); p._visible = true;
}
function makePanel() {
    var f; var p = root.createEmptyMovieClip("settingsPanel", 9000); panelClip = p;
    p.createEmptyMovieClip("bg", 1); box(p.bg, 224, 244, 0x14120F, 97); p.bg.onPress = function() { }; p.bg.useHandCursor = false;
    p.createEmptyMovieClip("hit", 2); box(p.hit, 224, BAR, 0x2A2620, 100);
    p.hit.onPress = function() { panel.startDrag(false); };
    p.hit.onRelease = function() { panel.stopDrag(); keepInside(panel); };
    p.hit.onReleaseOutside = p.hit.onRelease;
    label(p, "title", 6, 1, 180, 18, 11, 0xF0D890, "left", NAME + " settings");
    button(p, "bClose", 206, 2, 16, 16, "x", function(t) { closeSettings(); });
    label(p, "lname", 10, 29, 110, 18, 11, 0xD8D0C0, "left", "Your name");
    f = label(p, "name", 100, 28, 114, 18, 11, 0xFFFFFF, "left", opt.name);
    f.type = "input"; f.selectable = true; f.maxChars = 20;
    f.background = true; f.backgroundColor = 0x2A2620; f.border = true; f.borderColor = 0x6A6250;
    f.onChanged = function() { var t = panel.name.text; opt.name = t == me.name ? "" : t; changed = true; };      // empty: the character's own name
    setter(p, 54, "Update every", "poll", function(by) { opt.poll = between(opt.poll + by, FASTEST, SLOWEST); });
    setter(p, 78, "Bar height", "bar", function(by) { opt.bar = between(opt.bar + by, 12, 30); opt.font = Math.min(opt.font, opt.bar - 2); });
    setter(p, 102, "Font size", "font", function(by) { opt.font = between(opt.font + by, 8, 18); opt.bar = Math.max(opt.bar, opt.font + 2); });
    setter(p, 126, "Background", "back", function(by) { opt.back = between(opt.back + by * 10, 0, 100); });
    setter(p, 150, "Title bar", "head", function(by) { opt.head = between(opt.head + by * 10, 0, 100); });
    label(p, "windows", 10, 176, 110, 18, 11, 0xA8A090, "left", "");
    button(p, "bNew", 126, 175, 88, 18, "New window", function(t) { another(); });
    button(p, "bCredits", 10, 199, 88, 18, "Credits", function(t) { credits(); });
    button(p, "bDefaults", 126, 199, 88, 18, "Defaults", function(t) { defaults(); });
    label(p, "author", 0, 224, 224, 16, 8, 0x8A8270, "center", AUTHOR);
}
// Ctrl+Alt+D and the client's own setting for this window are for staff only, so the window hides itself, and the script bloodletter
// shows it again by setting dps_tick to 2. It goes on counting while it is hidden.
var hidden = false;
function hideAll() {
    hidden = true; closeMenu(); if (panel != undefined) { closeSettings(); }
    for (var i = 0; i < wins.length; i++) { wins[i]._visible = false; }
    com.GameInterface.UtilsBase.PrintChatText(NAME + " is hidden and still counting. Type /bloodletter to show it.");
}
function showAll() {
    var i; var w; watchScreen();
    for (i = 0; i < wins.length; i++) { w = wins[i]; w._visible = true; if (hidden) { keepInside(w); } else { allIn(w, w.wide, w.high); } }      // typed although they are shown: somebody is looking for them
    hidden = false;
    draw();
}
function closeSettings() { Selection.setFocus(null); panel._visible = false; panel = undefined; }

// ---------------------------------------------------------------- the welcome, once per character's saved settings
var greeted = false; var greeting = undefined; var greetingClip = undefined; var page = 0;
var PAGES = [
    {title: "Welcome to " + NAME, text: "A live damage meter for you, your group and your raid.\n\nIt starts by itself when you log in. There is nothing to run and nothing to press."},
    {title: "Reading it", text: "Click a name to see that player's abilities, then an ability for its hits, crits and misses.\n\nMode lists all views: damage, healing, damage taken, deaths, buff uptime and an estimate of threat. Click the line under the title to pick a fight."},
    {title: "Making it yours", text: "The gear changes size, font, opacity and refresh rate, and opens more windows.\n\nExp puts the numbers in a chat link you can share. The x hides the meter, and typing /bloodletter brings it back."},
    {title: "Credits", text: NAME + " by Dwordis on GitHub\nDiscord: @gangsta_2000\n\nCheck out Project Faolan!\nAn Age of Conan Emulator", link: "https://discord.gg/wTaDrHHy7e"}];
function welcome() {
    if (greetingClip != undefined) { greeting = greetingClip; greeting._visible = true; turnPage(0); return; }
    var v = screen(); var p = root.createEmptyMovieClip("welcomePanel", 9100); greeting = p; greetingClip = p; page = 0;
    p.createEmptyMovieClip("bg", 1); box(p.bg, 340, 222, 0x6A2018, 100); p.bg.onPress = function() { }; p.bg.useHandCursor = false;
    p.createEmptyMovieClip("inner", 2); box(p.inner, 338, 220, 0x14120F, 100); p.inner._x = 1; p.inner._y = 1;
    p.createEmptyMovieClip("hit", 3); box(p.hit, 338, 28, 0x2A2620, 100); p.hit._x = 1; p.hit._y = 1;
    p.hit.onPress = function() { greeting.startDrag(false); };
    p.hit.onRelease = function() { greeting.stopDrag(); keepInside(greeting); };
    p.hit.onReleaseOutside = p.hit.onRelease;
    label(p, "title", 10, 4, 320, 22, 14, 0xF0D890, "left", "");
    var f = label(p, "body", 10, 36, 320, 128, 12, 0xE6DFD0, "left", ""); f.multiline = true; f.wordWrap = true;
    f = label(p, "link", 10, 104, 320, 20, 12, 0x7FB2E8, "left", ""); f.selectable = true;
    button(p, "bSkip", 10, 170, 70, 20, "Skip", function(t) { goodbye(); });
    label(p, "count", 130, 171, 80, 18, 11, 0xA8A090, "center", "");
    button(p, "bNext", 260, 170, 70, 20, "Next", function(t) { if (page + 1 < PAGES.length) { turnPage(page + 1); } else { goodbye(); } });
    label(p, "author", 10, 199, 320, 16, 10, 0x8A8270, "center", AUTHOR);
    p._x = Math.round(v.x + (v.width - 340) / 2); p._y = Math.round(v.y + (v.height - 222) / 3); turnPage(0);
}
function turnPage(n) {
    var p = greeting; page = n; p.title.text = PAGES[n].title; p.body.text = PAGES[n].text; p.count.text = (n + 1) + " / " + PAGES.length; p.link.text = PAGES[n].link == undefined ? "" : PAGES[n].link; p.link._visible = p.link.text != ""; p.author._visible = !p.link._visible; p.link._y = p.body._y + p.body.textHeight + 6;      // below the text, however the client wraps it
    p.bSkip._visible = n + 1 < PAGES.length; p.bNext.t.text = n + 1 < PAGES.length ? "Next" : "Done";
}
function credits() { welcome(); turnPage(PAGES.length - 1); greeting.count.text = ""; }
function goodbye() { greeted = true; greeting.stopDrag(); greeting._visible = false; greeting = undefined; }       // hidden, never removed: removing a clip from its own button crashes the client

// ---------------------------------------------------------------- the client's side
// The client has one list of windows, and a custom UI may bring its own in place of it. The meter is in none of them, so it can never be in the way
// of another addon's window and no other addon can leave it out: the script that runs at login loads it with "/loadclip". What the list does for its
// windows is done here: the meter is shown while the character is there, keeps its settings with the character's own and lies above the
// game's middle layer. Up to version 0.9.5 it was in the list. If the client still read such a list at this start, it calls the two functions
// below itself, and own() stays out of it.
var listed = false; var inWorld = false; var kept = new com.GameInterface.DistributedValueBase("SkillDebugConfig"); var devMeter = new com.GameInterface.DistributedValueBase("dps_window");
function OnModuleActivated(config) { listed = true; wake(config); }
function OnModuleDeactivated() { return savedAs(); }
function own() {
    var m = Number(mode.GetValue()); var there = bit(m, 1) || bit(m, 2);
    if (listed || there == inWorld || frames < 3) { return; }      // the list would have called by the second frame
    inWorld = there; root._visible = there;
    if (!there) { kept.SetValue(savedAs()); return; }
    var loader = _global.GUIFramework.SFClipLoader; loader.SetClipLayer(loader.GetClipIndex(root), 2, 0);
    wake(kept.GetValue());
}
function wake(config) {
    var i; var k; var n; var w; watchScreen();
    if (config != undefined) {
        if (Number(config.FindEntry("DmHello", 0)) == 1) { greeted = true; }
        // The game has an unfinished meter for its developers on Ctrl+Alt+D. The list of versions up to 0.9.5 kept it closed, so it may be saved as open
        // without anybody having seen it: closed once. After that it is the game's own again.
        if (greeted && Number(config.FindEntry("DmDev", 0)) != 1 && devMeter.GetValue()) { devMeter.SetValue(false); }
        hidden = Number(config.FindEntry("DmHide", 0)) == 1;
        if (!bare && Number(config.FindEntry("DmDoors", 0)) == 1 && !localSplash.GetValue()) { localSplash.SetValue(true); }      // the game ended before doorScreens could put it back
        n = config.FindEntry("DmName", opt.name); opt.name = n == undefined ? "" : "" + n; opt.poll = between(Number(config.FindEntry("DmEvery", [3, 8, 12, 20, 40][between(Number(config.FindEntry("DmRate", 0)), 0, 4)])), FASTEST, SLOWEST);      // DmRate: version 0.9.0
        opt.bar = between(Number(config.FindEntry("DmBar", opt.bar)), 12, 30); opt.font = between(Number(config.FindEntry("DmFont", opt.font)), 8, opt.bar - 2);
        opt.back = between(Number(config.FindEntry("DmBack", opt.back)), 0, 100); opt.head = between(Number(config.FindEntry("DmHead", opt.head)), 0, 100);
        n = between(Number(config.FindEntry("DmN", wins.length)), 1, MOST);
        while (wins.length > n) { dropWindow(wins[wins.length - 1]); }
        while (wins.length < n) { addWindow(0, 0, 300, 200, 0); }
        for (i = 0; i < n; i++) {
            w = wins[i]; k = i == 0 ? "" : "" + i;
            w.at = {x: Number(config.FindEntry("DmX" + k, w._x)), y: Number(config.FindEntry("DmY" + k, w._y)), wide: Number(config.FindEntry("DmW" + k, w.wide)), high: Number(config.FindEntry("DmH" + k, w.high)),
                sw: Number(config.FindEntry("DmSW" + k, 0)), sh: Number(config.FindEntry("DmSH" + k, 0))}; w.mode = between(Number(config.FindEntry("DmM" + k, w.mode)), 0, MODES.length - 1);
        }
        seatAll();
    }
    if (!greeted && greeting == undefined) { welcome(); }
    for (i = 0; i < wins.length; i++) { wins[i]._visible = !hidden; }
    changed = true;
}
function savedAs() {
    var i; var k; var w; var a = new com.Utils.Archive();
    if (panel != undefined) { closeSettings(); } watchScreen();
    a.AddEntry("DmDoors", bare || localSplash.GetValue() ? 1 : 0); a.AddEntry("DmName", opt.name); a.AddEntry("DmEvery", opt.poll); a.AddEntry("DmBar", opt.bar); a.AddEntry("DmFont", opt.font); a.AddEntry("DmBack", opt.back); a.AddEntry("DmHead", opt.head); a.AddEntry("DmN", wins.length); a.AddEntry("DmHello", greeted ? 1 : 0); a.AddEntry("DmDev", 1); a.AddEntry("DmHide", hidden ? 1 : 0);
    for (i = 0; i < wins.length; i++) {
        w = wins[i]; k = i == 0 ? "" : "" + i;
        mark(w); a.AddEntry("DmX" + k, w.at.x); a.AddEntry("DmY" + k, w.at.y); a.AddEntry("DmW" + k, w.at.wide); a.AddEntry("DmH" + k, w.at.high); a.AddEntry("DmSW" + k, w.at.sw); a.AddEntry("DmSH" + k, w.at.sh); a.AddEntry("DmM" + k, w.mode);
    }
    return a;
}
var wheel = {};
wheel.onMouseWheel = function(delta) {
    var i; var w; var over = undefined;
    for (i = 0; i < wins.length; i++) {
        w = wins[i];
        if (w._xmouse >= 0 && w._xmouse <= w.wide && w._ymouse >= 0 && w._ymouse <= w.high && (over == undefined || w.getDepth() > over.getDepth())) { over = w; }
    }
    if (over != undefined) { over.first += delta > 0 ? -1 : 1; show(over); }
};
var keys = {};
keys.onKeyDown = function() { if (panel != undefined && Key.getCode() == 13) { Selection.setFocus(null); } };
watchScreen(); var place = firstPlace(); addWindow(place.x, place.y, 300, 200, 0); wins[0]._visible = false;      // until its settings are read. Not the whole movie: the client plays no frames of a hidden one
wheel.onMouseDown = clicked;
Mouse.addListener(wheel); Key.addListener(keys);
var names = new LoadVars(); names.onData = readTable; names.load("DamageMeter.txt");
lookForFiles(); var script = new com.GameInterface.DistributedValueBase("dps_tick"); script.SignalChanged = {Emit: tick}; mode.SignalChanged = {Emit: function() { modeChanged(); own(); }};
var timer = setInterval(function() { watchScreen(); hook(); whoAmI(); draw(); }, 1000);
this.onEnterFrame = step;
this.onUnload = function() {
    doorScreens(true); clearInterval(timer); script.SignalChanged = {Emit: function() { }}; mode.SignalChanged = {Emit: function() { }}; Mouse.removeListener(wheel); Key.removeListener(keys);
    if (hooked != undefined) { hooked.Disconnect(hitSeen, root); }
};
