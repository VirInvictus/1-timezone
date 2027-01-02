-- 1-timezone.lua : force a correct timezone inside KOReader.
-- Version: 1.1.0
--
-- Why this exists: on installs that run KOReader WITHOUT the vendor reader
-- framework (e.g. a jailbroken Kindle launched straight into KOReader), no TZ
-- is exported to the process. The base system then resolves os.date() to
-- whatever /etc/localtime happens to be, which is often a bogus Local Mean Time
-- offset (a fractional-hour value like -4:56). The result: a wrong footer
-- clock, "Synchronize time" that never appears to correct it (it fixes UTC, not
-- the offset), and AutoWarmth capturing a nonsense timezone.
--
-- This patch sets the POSIX TZ variable inside the KOReader process and calls
-- tzset(), so os.date(), the footer clock, time sync, and AutoWarmth all agree.
-- It affects the KOReader process only; the vendor OS clock is untouched.
--
-- CONFIG: put your POSIX TZ in settings/timezone.txt, then restart KOReader.
-- This inline value is the fallback if that file is missing or invalid.
-- The format is POSIX TZ: STDoffset[DST[offset][,startrule,endrule]].
-- Examples (offset sign is inverted from UTC: west of UTC is positive):
--   America/Toronto (Eastern) ... "EST5EDT,M3.2.0,M11.1.0"   <- shipped default
--   America/Chicago (Central) ... "CST6CDT,M3.2.0,M11.1.0"
--   America/Denver  (Mountain).. "MST7MDT,M3.2.0,M11.1.0"
--   America/Los_Angeles ........ "PST8PDT,M3.2.0,M11.1.0"
--   Europe/London .............. "GMT0BST,M3.5.0/1,M10.5.0"
--   Europe/Berlin (CET) ........ "CET-1CEST,M3.5.0,M10.5.0/3"
--   No DST, e.g. UTC-5 fixed .... "EST5"
-- The ,M<month>.<week>.<day> rules encode the daylight-saving switch, so DST
-- flips automatically twice a year with no further edits.
local TZ = "EST5EDT,M3.2.0,M11.1.0"

local function afterName(value)
    local name, rest = value:match("^([A-Za-z]+)(.*)$")
    if not name then
        name, rest = value:match("^<([A-Za-z0-9+%-]+)>(.*)$")
    end
    if name and #name >= 3 then return rest end
end

local function afterOffset(value, max_hours)
    local hours, rest = value:match("^[+-]?(%d%d?%d?)(.*)$")
    if not hours or tonumber(hours) > max_hours then return end
    for _ = 1, 2 do
        if rest:sub(1, 1) ~= ":" then break end
        local digits = rest:match("^:(%d%d)")
        if not digits or tonumber(digits) > 59 then return end
        rest = rest:sub(4)
    end
    return rest
end

local function validTransition(rule)
    local day, clock = rule:match("^([^/]+)/([^/]+)$")
    if clock and afterOffset(clock, 167) ~= "" then return false end
    day = day or rule
    local month = tonumber(day:match("^M(%d%d?)%.[1-5]%.[0-6]$"))
    if month then return month >= 1 and month <= 12 end
    local julian = day:match("^J(%d%d?%d?)$")
    if julian then return tonumber(julian) >= 1 and tonumber(julian) <= 365 end
    local ordinal = day:match("^(%d%d?%d?)$")
    return ordinal ~= nil and tonumber(ordinal) <= 365
end

local function validPosixTimezone(value)
    local rest = afterName(value)
    rest = rest and afterOffset(rest, 24)
    if rest == "" then return true end
    rest = rest and afterName(rest)
    if not rest then return false end
    if rest:sub(1, 1) ~= "," and rest ~= "" then
        rest = afterOffset(rest, 24)
    end
    if not rest or rest == "" then return rest == "" end
    local start_rule, end_rule = rest:match("^,([^,]+),([^,]+)$")
    return start_rule ~= nil and validTransition(start_rule) and validTransition(end_rule)
end

local logger_available, logger = pcall(require, "logger")
local function warn(message)
    if logger_available then logger.warn("1-timezone: " .. message) end
end

local function readOverride()
    local available, DataStorage = pcall(require, "datastorage")
    if not available then return end

    local file, _, errno = io.open(DataStorage:getSettingsDir() .. "/timezone.txt", "r")
    if not file then
        if errno ~= 2 then warn("could not open settings/timezone.txt; using the inline timezone") end
        return
    end

    local contents = file:read(4097)
    file:close()
    local line = contents and contents:match("^[^\n]*")
    if line and #line <= 4096 then
        local value = line:match("^%s*(.-)%s*$")
        if validPosixTimezone(value) then return value end
    end
    warn("invalid timezone in settings/timezone.txt; using the inline timezone")
end

TZ = readOverride() or TZ

assert(type(TZ) == "string" and TZ:find("%S") and not TZ:find("%z"),
    "1-timezone: set TZ to a non-blank quoted string without NUL bytes")

local ffi = require("ffi")
require("ffi/posix_h")            -- provides setenv()
ffi.cdef[[ void tzset(void); ]]
assert(ffi.C.setenv("TZ", TZ, 1) == 0,
    "1-timezone: could not set the TZ environment variable")
ffi.C.tzset()
if logger_available then
    logger.info(("1-timezone: TZ=%q (%s)"):format(TZ, os.date("%Y-%m-%d %H:%M:%S %Z %z")))
end
