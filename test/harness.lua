local patch_path = "1-timezone.lua"
local patch_file = assert(io.open(patch_path, "r"))
local source = assert(patch_file:read("*a"))
assert(patch_file:close())

local function load_with_timezone(expression)
    local edited, count = source:gsub("local TZ = [^\r\n]+", function()
        return "local TZ = " .. expression
    end, 1)
    assert(count == 1, "could not find the editable TZ line")
    return assert(loadstring(edited, "@" .. patch_path))
end

local function run_with_stub(expression, setenv_status)
    local calls = {}
    local stub = {
        cdef = function() end,
        C = {
            setenv = function(name, _, overwrite)
                assert(name == "TZ" and overwrite == 1)
                calls[#calls + 1] = "setenv"
                return setenv_status
            end,
            tzset = function()
                calls[#calls + 1] = "tzset"
            end,
        },
    }
    local patch = load_with_timezone(expression)
    setfenv(patch, setmetatable({
        require = function(name)
            if name == "ffi" then
                return stub
            end
            assert(name == "ffi/posix_h", "unexpected module: " .. name)
        end,
    }, { __index = _G }))
    local ok, err = pcall(patch)
    return ok, err, table.concat(calls, ", ")
end

local function run_with_preference(contents, setenv_status)
    local patch = load_with_timezone('"EST5EDT,M3.2.0,M11.1.0"')
    local applied, messages = {}, {}
    local settings = {
        getSettingsDir = function() return "/settings" end,
    }
    local logger = {
        info = function(message) messages[#messages + 1] = "info: " .. message end,
        warn = function(message) messages[#messages + 1] = "warn: " .. message end,
    }
    local stub = {
        cdef = function() end,
        C = {
            setenv = function(_, value)
                applied[#applied + 1] = value
                return setenv_status
            end,
            tzset = function() applied[#applied + 1] = "tzset" end,
        },
    }
    setfenv(patch, setmetatable({
        io = {
            open = function(path, mode)
                assert(path == "/settings/timezone.txt" and mode == "r")
                if contents == false then return nil, "unreadable", 13 end
                if contents == nil then return nil, "missing", 2 end
                local file = assert(io.tmpfile())
                assert(file:write(contents))
                assert(file:seek("set"))
                return file
            end,
        },
        require = function(name)
            if name == "datastorage" then return settings end
            if name == "logger" then return logger end
            if name == "ffi" then return stub end
            assert(name == "ffi/posix_h", "unexpected module: " .. name)
        end,
    }, { __index = _G }))
    local ok, err = pcall(patch)
    return ok, err, applied, messages
end

local fallback = "EST5EDT,M3.2.0,M11.1.0"
local function check_preference(contents, expected, warning)
    local ok, err, applied, messages = run_with_preference(contents, 0)
    assert(ok, err)
    assert(applied[1] == expected and applied[2] == "tzset", "wrong effective timezone")
    assert(#messages == (warning and 2 or 1), "wrong number of log messages")
    assert(not warning or messages[1]:find("warn: ", 1, true) == 1)
    assert(messages[#messages]:find('info: 1-timezone: TZ="' .. expected .. '"', 1, true) == 1,
        "missing effective timezone log")
end

check_preference(nil, fallback, false)
check_preference(false, fallback, true)
check_preference("  IST-5:30\r\nignored second line", "IST-5:30", false)
check_preference("<+1030>-10:30<+11>-11,M10.1.0,M4.1.0\n", "<+1030>-10:30<+11>-11,M10.1.0,M4.1.0", false)
check_preference("ABC0DEF,J123/-2,300/26:30", "ABC0DEF,J123/-2,300/26:30", false)
for _, invalid in ipairs({ "", "  \r\n", "UTC0\0", "America/NoSuchZone", "XYZ", "UTC-99", "EST5EDT,M0.1.0,M11.1.0" }) do
    check_preference(invalid, fallback, true)
end

local preference_ok, preference_err, preference_calls, preference_logs = run_with_preference("UTC0", -1)
assert(not preference_ok and preference_err:find("could not set the TZ environment variable", 1, true))
assert(#preference_calls == 1 and #preference_logs == 0, "logged a timezone after setenv failed")

for _, expression in ipairs({ "EST5", "17", '""', '" \t "', '"EST5\\000UTC0"' }) do
    local ok, err, calls = run_with_stub(expression, 0)
    assert(calls == "", expression .. " reached a libc call")
    assert(not ok and err:find("set TZ to a non-blank quoted string", 1, true),
        expression .. " did not report a configuration error")
end

local ok, err, calls = run_with_stub('"EST5"', -1)
assert(calls == "setenv", "tzset ran after setenv failed")
assert(not ok and err:find("could not set the TZ environment variable", 1, true),
    "setenv failure did not report an error")

package.preload["ffi/posix_h"] = function()
    require("ffi").cdef[[
        int setenv(const char *, const char *, int);
        int mkstemps(char *, int);
        long write(int, const void *, size_t);
        int close(int);
    ]]
end
local ffi = require("ffi")
require("ffi/posix_h")
ffi.cdef[[ void tzset(void); ]]
assert(ffi.C.setenv("TZ", "LMT4:56:02", 1) == 0)
ffi.C.tzset()

local winter = 1768478400 -- 2026-01-15 12:00 UTC
local summer = 1784116800 -- 2026-07-15 12:00 UTC
assert(os.date("%z", winter) == "-0456", "starting timezone was not LMT")

local default = "EST5EDT,M3.2.0,M11.1.0"
local function check_timezone(zone, winter_offset, summer_offset)
    assert(os.getenv("TZ") == zone, "TZ was not set to " .. zone)
    assert(os.date("%z", winter) == winter_offset, "wrong winter offset for " .. zone)
    assert(os.date("%z", summer) == summer_offset, "wrong summer offset for " .. zone)
end

for _ = 1, 2 do
    dofile(patch_path)
    check_timezone(default, "-0500", "-0400")
end

local child = assert(io.popen("date +%z"))
local child_offset = child:read("*l")
assert(child:close())
assert(child_offset == os.date("%z"), "child process did not inherit the timezone")

local zones = {
    { "CST6CDT,M3.2.0,M11.1.0", "-0600", "-0500" },
    { "MST7MDT,M3.2.0,M11.1.0", "-0700", "-0600" },
    { "PST8PDT,M3.2.0,M11.1.0", "-0800", "-0700" },
    { "GMT0BST,M3.5.0/1,M10.5.0", "+0000", "+0100" },
    { "CET-1CEST,M3.5.0,M10.5.0/3", "+0100", "+0200" },
    { "EST5", "-0500", "-0500" },
    { "<+03>-3", "+0300", "+0300" },
    { "IST-5:30", "+0530", "+0530" },
    { "America/Toronto", "-0500", "-0400" },
    { ":America/Toronto", "-0500", "-0400" },
}

for _, zone in ipairs(zones) do
    load_with_timezone(("%q"):format(zone[1]))()
    check_timezone(unpack(zone))
end

local profile_pipe = assert(io.popen("mktemp -d /tmp/1-timezone-harness.XXXXXXXX"))
local profile = assert(profile_pipe:read("*l"))
assert(profile_pipe:close())
assert(profile:match("^/tmp/1%-timezone%-harness%.[%w]+$"))
local settings_dir = profile .. "/settings"
local created = os.execute("mkdir " .. settings_dir)
assert(created == true or created == 0)
local preference_path = settings_dir .. "/timezone.txt"
local saved_files = { preference_path }
package.loaded.datastorage = {
    getSettingsDir = function() return settings_dir end,
}
assert(ffi.C.setenv("TZDIR", profile .. "/no-native-zoneinfo", 1) == 0)

local function apply_preference(preference)
    local file = assert(io.open(preference_path, "w"))
    assert(file:write(preference .. "\n"))
    assert(file:close())
    dofile(patch_path)
end

local function check_location(place, filename, first, second)
    apply_preference("zone=" .. place)
    local path = assert(os.getenv("TZ")):match("^:(.+)$")
    assert(path and path:sub(1, #settings_dir) == settings_dir and path:find(filename, 1, true),
        "did not use the embedded copy for " .. place)
    saved_files[#saved_files + 1] = path
    assert(os.date("%z", first[1]) == first[2], place .. " has the wrong first offset")
    assert(os.date("%z", second[1]) == second[2], place .. " has the wrong second offset")
end

check_location("America/Toronto", "America@Toronto.tzif", {winter, "-0500"}, {summer, "-0400"})
check_location("America/Phoenix", "America@Phoenix.tzif", {winter, "-0700"}, {summer, "-0700"})
check_location("Asia/Kathmandu", "Asia@Kathmandu.tzif", {winter, "+0545"}, {summer, "+0545"})
check_location("Australia/Lord_Howe", "Australia@Lord_Howe.tzif", {winter, "+1100"}, {summer, "+1030"})
check_location("Pacific/Chatham", "Pacific@Chatham.tzif", {winter, "+1345"}, {summer, "+1245"})
check_location("Africa/Casablanca", "Africa@Casablanca.tzif", {winter, "+0100"}, {1771156800, "+0000"})
check_location("Atlantic/Reykjavik", "Africa@Abidjan.tzif", {winter, "+0000"}, {summer, "+0000"})
check_location("Europe/Kiev", "Europe@Kyiv.tzif", {winter, "+0200"}, {summer, "+0300"})

local cwd_pipe = assert(io.popen("pwd -P"))
local cwd = assert(cwd_pipe:read("*l"))
assert(cwd_pipe:close())
local relative_path = cwd:sub(2):gsub("[^/]+", "..") .. settings_dir
package.loaded["libs/libkoreader-lfs"] = { currentdir = function() return cwd end }
package.loaded.datastorage.getSettingsDir = function() return relative_path end
apply_preference("zone=Asia/Kathmandu")
assert(os.getenv("TZ"):match("^:" .. cwd:gsub("(%W)", "%%%1") .. "/"))
assert(os.date("%z", winter) == "+0545", "relative profile did not load bundled timezone")
package.loaded.datastorage.getSettingsDir = function() return settings_dir end

local rename = os.rename
os.rename = function(from, to)
    if to:find("Africa@Bissau.tzif", 1, true) then return nil, "simulated write failure" end
    return rename(from, to)
end
apply_preference("zone=Africa/Bissau")
os.rename = rename
check_timezone(default, "-0500", "-0400")

apply_preference("fixed=345")
check_timezone("UTC-05:45", "+0545", "+0545")
apply_preference("fixed=-720")
check_timezone("UTC+12:00", "-1200", "-1200")
apply_preference("fixed=840")
check_timezone("UTC-14:00", "+1400", "+1400")
apply_preference("fixed=0")
check_timezone("UTC0", "+0000", "+0000")
apply_preference("fixed=481")
check_timezone(default, "-0500", "-0400")
apply_preference("zone=../../etc/localtime")
check_timezone(default, "-0500", "-0400")
assert(ffi.C.setenv("TZ", "JST-9", 1) == 0)
ffi.C.tzset()
apply_preference("device")
check_timezone("JST-9", "+0900", "+0900")
assert(os.remove(preference_path))
dofile(patch_path)
check_timezone(default, "-0500", "-0400")

for _, file in ipairs(saved_files) do os.remove(file) end
assert(os.remove(settings_dir))
assert(os.remove(profile))

print("Timezone harness passed")
