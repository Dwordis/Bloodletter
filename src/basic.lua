-- Bloodletter damage meter: runs when the game starts, then loads the game's own basic.lua. It does three things.
--
-- 1. It keeps the meter's window in the game's list of windows. Our copies of the game's two lists in Gui/Default are made again when the
-- game's own lists in Data/Gui/Default were changed, for example by another addon. If a custom UI brings its own list
-- (Data/Gui/Customized/Modules.xml), the meter's one entry is added to it. Everything else in the lists stays as it is. The game has read
-- them by then, so a change counts from the next start on.
--
-- 2. It runs the switch that starts and stops the live numbers.
-- The meter reads the combat log in rounds: a script closes the log, the window reads it, the script opens it again. On a loading screen the
-- game has no character and knows no commands, and there it sends every line of a script to other players as chat. So the rounds must be
-- over before the character is gone. The game looks for a script of that name before it looks for a command, so while there is a file
-- Scripts/logcombat, every "/logcombat" runs that file instead, and that ends the rounds without a word.
-- The game runs this file again whenever its graphics are set up again. The window makes that happen, outside of the loading screen's
-- dark: it writes "window: leaving" into the game's own log and switches a graphics setting back and forth. Here that line is read:
--   arrived   the character is there: no guard, the rounds are filled in
--   leaving   a loading screen begins: guard up, everything that could still start is emptied
--   returned  the character never left, as with a door or a respawn on the same map: after a while the rounds go on. After a few of these
--             on one map the window has the game leave out the loading screen there, so no more words come
--   refused   the same, but the rounds only go on after another "arrived"
--   stopped   no live numbers wanted: no guard, no rounds
-- Without such a line nothing is started, so if any part of this fails there are no live numbers, but no chat either.
--
-- 3. It tidies the combat logs, at the start of the game and each time the window calls.
-- The game writes one log a minute while the meter runs. This puts them together into one file a day in the folder CombatLogs.
-- Only logs made by the meter are touched: they were switched on more than once. A log you started yourself stays where it is.
local ENTRY = [[
  <Module name="DamageMeter" movie="DamageMeter.swf" flags="GMF_CFG_STORE_USER_CONFIG | GMF_DONT_UNLOAD" depth_layer="Top"
    sub_depth="0" config_name="SkillDebugConfig"
    criteria="guimode &amp; (GUIMODEFLAGS_INPLAY | GUIMODEFLAGS_ENABLEALLGUI)" />
]]
local VALUES = '\r\n    <Value name="tdbc_override" value="true" />\r\n    <Value name="dps_tick" value="0" />'
local function read(path) local f = io.open(path, "rb"); if not f then return nil end; local t = f:read("*a"); f:close(); return t end
local function write(path, text) local f = io.open(path, "wb"); if not f then return end; f:write(text); f:close() end
local function add(list)                 -- a list of windows with our entry, or nil
    list = list:gsub('[ \t]*<Module name="DamageMeter" .-/>[ \t]*\r?\n?', "")
    -- The game's unfinished developer meter reacts to the same key and setting: for game staff only.
    local a, b = list:find('<Module name="DamageMeterWindow" variable="dps_window" />', 1, true)
    if a then list = list:sub(1, b - 3) .. ' criteria="dps_window &amp;&amp; stat:gmlevel!=0" />' .. list:sub(b + 1) end
    a = list:find("</Root>", 1, true); return a and list:sub(1, a - 1) .. ENTRY .. list:sub(a)
end
local function refresh(name, make)       -- our copy of one of the game's lists
    local own = read("Data/Gui/Default/" .. name); local want = own and make(own)
    if want and want ~= read("Gui/Default/" .. name) then write("Gui/Default/" .. name, want) end
end
local function register()
    os.remove("Gui/Default/Modules.bxml")                    -- the game's own quick copy of our list: made again at every start, so that an update counts at once
    refresh("Modules.xml", add)
    refresh("Variables.xml", function(list)
        local _, b = list:find("<Root>", 1, true); return b and list:sub(1, b) .. VALUES .. list:sub(b + 1)
    end)
    local custom = "Data/Gui/Customized/Modules"; local own = read("Data/Gui/Default/Modules.xml"); local there = read(custom .. ".xml")
    local function revision(text) return text:sub(1, 200):match("%$Change:%s*(%d+)") end
    -- The game ignores a customized list made for another version of its own.
    if not own or not there or revision(there) ~= revision(own) then return end
    if not there:find('"DamageMeter.swf"', 1, true) then write(custom .. "-before-Bloodletter.xml", there) end
    -- Some UIs come with a program that changes the list for as long as the game runs, and puts this second file back afterwards.
    for _, path in ipairs{custom .. ".xml", custom .. ".xml.backup"} do
        local old = read(path); local list = old and add(old); if list and list ~= old then write(path, list) end
    end
end
-- The meter's part in the two scripts that the game runs at login and after a zone change. What a custom UI or a player has in them stays,
-- and runs first. The last picture of a loading screen takes 5 seconds to fade, and until then the game shows no new one, so without a
-- warning the character can be gone again. For that long only names of script files follow, which this file can empty.
-- The wait at the start is needed: the first lines of a script run where it was started, and that may be in the drawing of a frame.
-- The game only starts to load the window when the character is there, so at the first login the window may miss the first call. The login
-- therefore calls again a few times, with a script file that is emptied as soon as the window has answered. Later on the window is there.
local FIRST = "# Bloodletter damage meter: starts the live numbers\n/delay 200\n/option dps_tick 5\n/option dps_tick 0\n/delay 500\n/bloodletteron\n"
local START = FIRST .. "/delay 7500\n/bloodletterloop\n"
local CALLS = {300, 500, 500, 700, 1000, 1000, 1500}
local LOGIN = FIRST; for _, wait in ipairs(CALLS) do LOGIN = LOGIN .. "/delay " .. wait .. "\n/bloodlettercall\n" end
LOGIN = LOGIN .. "/delay 2000\n/bloodletterloop\n"
local function scripts()
    for _, name in ipairs{"auto_login", "auto_teleport"} do
        local path = "Scripts/" .. name; local there = read(path) or ""; local others = there; local a, b
        for _, ours in ipairs{LOGIN, START} do a, b = others:find(ours, 1, true); if a then others = others:sub(1, a - 1) .. others:sub(b + 1) end end
        while true do                        -- the rounds of versions up to 0.9.2: they end with a line that starts them again
            a = others:find("# Bloodletter damage meter", 1, true); if not a then break end
            _, b = others:find("\n/bloodletterloop\r?\n?", a); others = others:sub(1, a - 1) .. (b and others:sub(b + 1) or "")
        end
        others = others:gsub("%s+$", ""); if others ~= "" then others = others .. "\n" end
        local ours = name == "auto_login" and LOGIN or START
        if others .. ours ~= there then write(path, others .. ours) end
    end
end
-- One round. dps_tick 1 lets the window read the closed log, 0 lets it check that the log is open again. The second and third
-- "/logcombat on" do nothing, unless one before came while the window's read or its check still held the file. After every wait comes a
-- "/logcombat", for the guard. The game counts a script as one of at most 50 until every waiting line is done, so one holds many rounds, about
-- 50 minutes. The change to the next one takes the game about an eighth of a second.
local ROUND = "/logcombat off\n/option dps_tick 1\n/logcombat on\n/option dps_tick 0\n/delay 10\n/logcombat on\n/delay 30\n/logcombat on\n/delay 260\n"
local ROUNDS = 9200
local HEAD = "# Bloodletter damage meter: the switch of the live numbers, see basic.lua\n"
local EMPTY = "# Bloodletter damage meter: empty while the live numbers are off\n"
local STOP = HEAD .. "abort\n"               -- ends what an older run left waiting in its chat tab
local GUARD = HEAD .. "/delay 1500\n/bloodletterback\n"
local LOOP = HEAD .. ROUND:rep(ROUNDS) .. "/bloodletterloop\n"
local CALL = HEAD .. "/option dps_tick 5\n/option dps_tick 0\n"          -- only from the start of the game to the window's first answer
local ON = "# Bloodletter damage meter: a loading screen is over\n/option MaxChatScrollbackSize 5000\n/logcombat on\n"
local function put(guard, loop, back, start, call)
    local files = {logcombat = guard, bloodletterloop = loop or EMPTY, bloodletterback = back or STOP, bloodletterstart = start or STOP, bloodlettercall = call or EMPTY, bloodletteron = guard and EMPTY or ON}
    for name, text in pairs(files) do write("Scripts/" .. name, text) end
    if not guard then os.remove("Scripts/logcombat") end
    for name, text in pairs(files) do if read("Scripts/" .. name) ~= text then return false end end
    return read("Scripts/logcombat") == guard
end
local function switch()                      -- the window's newest word, if there is a new one; "start" when the game was just started
    local f = io.open("AgeOfConan.log", "rb"); if not f then put(); return end
    local game = f:read("*l") or ""; local size = f:seek("end"); f:seek("set", math.max(0, size - 65536)); local text = f:read("*a") or ""; f:close()
    local line, word; for a, b in text:gmatch("(%[[^\r\n]- Scaleform%.Bloodletter %- window: (%a+) %d+)") do line, word = a, b end
    local before = read("Scripts/bloodletterstate") or ""; local same = before:find(game, 1, true) and game ~= ""
    if same and (not line or before:find(line, 1, true)) then return end       -- the graphics were set up again for another reason
    if not same then line, word = "", "start" end
    write("Scripts/bloodletterstate", "# Bloodletter damage meter: what basic.lua last did\n# " .. game .. "\n# " .. line .. "\n")
    if word == "arrived" then
        -- Only with a guard that can be made and taken away again.
        if not (put(GUARD) and put(nil, LOOP)) then put() end
    elseif word == "leaving" then put(GUARD)
    elseif word == "returned" then
        -- A door or a respawn on the same map. The script already waits in the guard, so the rounds can go on without setting the graphics up
        -- once more. They wait until the loading screen has faded, because a teleport before that comes without a warning. The first line
        -- after the wait is again one that the guard of such a teleport stops.
        if not put(nil, LOOP, HEAD .. "/delay 5500\n/logcombat on\n/option MaxChatScrollbackSize 5000\n") then put() end
    elseif word == "refused" then put(GUARD, nil, HEAD .. "/delay 7500\n/bloodletterstart\n", HEAD .. "/option dps_tick 5\n/option dps_tick 0\n/delay 500\n/bloodletteron\n")
    elseif word == "start" then put(nil, nil, nil, nil, CALL)
    else put() end
    return word
end
local FOLDER = "CombatLogs/"; local PART = FOLDER .. "in-use.txt"
local function tidy()
    local state = FOLDER .. "last-tidied.txt"
    local now = os.date("*t")
    -- Dates are only ever built from small numbers: the game calculates with too few digits for whole time stamps.
    local function day(back) return os.date("%Y-%m-%d", os.time{year = now.year, month = now.month, day = now.day - back, hour = 12}) end
    local recent = os.date("%Y-%m-%d_%H%M", os.time{year = now.year, month = now.month, day = now.day, hour = now.hour, min = now.min - 5})
    local last = ""; local f = io.open(state, "r"); if f then last = f:read("*l") or ""; f:close() end
    f = io.open(state, "w"); if not f then return end         -- no folder CombatLogs: leave everything alone
    os.rename(PART, FOLDER .. "CombatLog-" .. os.date("%Y-%m-%d_%H%M%S") .. "-left-over.txt")      -- only there if the game was ended in the middle of this
    f:write(day(1), "\n"); f:close()
    if last == "" then last = day(7) end
    local first = 0; while first < 30 and day(first) > last do first = first + 1 end
    for back = first, 0, -1 do
        local date = day(back); local text = {}; local done = {}
        for h = 0, 23 do for m = 0, 59 do
            local name = string.format("CombatLog-%s_%02d%02d.txt", date, h, m)
            local log = string.format("%s_%02d%02d", date, h, m) < recent and os.rename(name, PART) and io.open(PART, "rb")      -- a log that is open cannot be renamed
            if log then
                local all = log:read("*a") or ""; log:close(); os.rename(PART, name)
                local rest, switches = all:gsub("%[%d%d:%d%d:%d%d%] Logging started\r\n", "")
                if switches > 1 then
                    rest = rest:gsub("%[%d%d:%d%d:%d%d%] Logging finished\r\n", "")
                    text[#text + 1] = rest; done[#done + 1] = name
                end
            end
        end end
        local whole = table.concat(text); local safe = true
        if whole ~= "" then
            local path = FOLDER .. "CombatLog-" .. date .. ".txt"
            local out = io.open(path, "ab"); safe = false
            if out then
                local before = out:seek("end"); safe = out:write(whole) and out:flush() and out:seek("end") - before == #whole; out:close()
            end
        end
        if safe then for i = 1, #done do os.remove(done[i]) end end      -- only once the day's file has everything
    end
end
pcall(register)
pcall(scripts)
local fine, word = pcall(switch); if not fine then pcall(put) end
if word and word ~= "returned" and word ~= "refused" then pcall(tidy) end
return dofile(path.script_path .. "basic.lua")
