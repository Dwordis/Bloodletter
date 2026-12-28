-- Bloodletter damage meter: runs when the game starts, then loads the game's own basic.lua. It does three things.
--
-- 1. It keeps the meter's window in the game's list of windows. Our copies of the game's two lists in Gui/Default are made again when the
-- game's own lists in Data/Gui/Default were changed, for example by another addon. If a custom UI brings its own list
-- (Data/Gui/Customized/Modules.xml), the meter's one entry is added to it. Everything else in the lists stays as it is. The game has read
-- them by then, so a change counts from the next start on.
--
-- 2. It puts the meter's rounds into the two scripts that the game runs at login and after a zone change (Scripts/auto_login and
-- auto_teleport). What a custom UI or a player has in them stays, and runs first.
-- The chat tab that runs them is put on Say first: on a loading screen the game knows no commands and sends every line of a script to the
-- channel that the tab is on. It happens only here and not in the rounds, so a channel that the player picks later stays.
--
-- 3. It tidies the combat logs.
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
local function scripts()
    local rounds = read("Scripts/bloodletterloop"); if not rounds then return end
    rounds = rounds:gsub("\n", "\n/ch say\n", 1)
    for _, name in ipairs{"auto_login", "auto_teleport"} do
        local path = "Scripts/" .. name; local there = read(path) or ""; local others = there
        local a = there:find("# Bloodletter damage meter", 1, true)
        if a then                            -- our part ends with a line that starts it again; anything behind it is somebody else's
            local _, b = there:find("\n/bloodletterloop\r?\n?", a); others = there:sub(1, a - 1) .. (b and there:sub(b + 1) or "")
        end
        if others:find("%S") then others = others:gsub("%s*$", "\r\n") else others = "" end
        if others .. rounds ~= there then write(path, others .. rounds) end
    end
end
local FOLDER = "CombatLogs/"
local function tidy()
    if os.clock() > 180 then return end                       -- seconds since the game was started: never while somebody plays
    local state = FOLDER .. "last-tidied.txt"
    local now = os.date("*t")
    -- Dates are only ever built from small numbers: the game calculates with too few digits for whole time stamps.
    local function day(back) return os.date("%Y-%m-%d", os.time{year = now.year, month = now.month, day = now.day - back, hour = 12}) end
    local recent = os.date("%Y-%m-%d_%H%M", os.time{year = now.year, month = now.month, day = now.day, hour = now.hour, min = now.min - 5})
    local last = ""; local f = io.open(state, "r"); if f then last = f:read("*l") or ""; f:close() end
    f = io.open(state, "w"); if not f then return end         -- no folder CombatLogs: leave everything alone
    f:write(day(1), "\n"); f:close()
    if last == "" then last = day(7) end
    local first = 0; while first < 30 and day(first) > last do first = first + 1 end
    for back = first, 0, -1 do
        local date = day(back); local text = {}; local done = {}
        for h = 0, 23 do for m = 0, 59 do
            local name = string.format("CombatLog-%s_%02d%02d.txt", date, h, m)
            local log = string.format("%s_%02d%02d", date, h, m) < recent and io.open(name, "rb")
            if log then
                local all = log:read("*a") or ""; log:close()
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
pcall(tidy)
return dofile(path.script_path .. "basic.lua")
