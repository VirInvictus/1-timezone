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
    require("ffi").cdef[[ int setenv(const char *, const char *, int); ]]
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

print("Timezone harness passed")
