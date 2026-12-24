-- Rebuild Blacklist.lua from the local Questie Forever blacklist.
-- Usage: lua tools/sync-blacklist.lua [--check]
-- Paths come from QUESTIE_DIR / QUESTIEDB_DIR, or from WOW_ADDON_DIR in .env.

local function dirname(path)
    return path:match("^(.*)/[^/]+$") or "."
end

local function readFile(path)
    local file = io.open(path, "r")
    if not file then return nil end
    local text = file:read("*a")
    file:close()
    return text
end

local function writeFile(path, text)
    local file = assert(io.open(path, "w"))
    file:write(text)
    file:close()
end

local function loadEnv(root)
    local text = readFile(root .. "/.env")
    if not text then return end
    for line in text:gmatch("[^\r\n]+") do
        local key, value = line:match("^([%w_]+)%s*=%s*\"(.*)\"%s*$")
        if not key then key, value = line:match("^([%w_]+)%s*=%s*(.-)%s*$") end
        if key and value and os.getenv(key) == nil then
            -- lua 5.1 has no setenv; keep values in a local table instead.
        end
    end
    return text
end

local function envValue(text, key)
    if type(text) ~= "string" then return nil end
    for line in text:gmatch("[^\r\n]+") do
        local found, value = line:match("^([%w_]+)%s*=%s*\"(.*)\"%s*$")
        if not found then found, value = line:match("^([%w_]+)%s*=%s*(.-)%s*$") end
        if found == key and value ~= "" then return value end
    end
    return nil
end

local root = dirname(arg[0] or "."):gsub("/tools$", "")
if root == "tools" or root == "." then
    local pwd = io.popen("pwd"):read("*l")
    root = pwd
end

local checkOnly = false
for index = 1, #arg do
    if arg[index] == "--check" then checkOnly = true end
end

local envText = loadEnv(root)
local addonDir = os.getenv("WOW_ADDON_DIR") or envValue(envText, "WOW_ADDON_DIR")
local addons = addonDir and dirname(addonDir) or nil
local questieDir = os.getenv("QUESTIE_DIR") or (addons and (addons .. "/Questie"))
local questieDbDir = os.getenv("QUESTIEDB_DIR") or (addons and (addons .. "/QuestieDB"))

if not questieDir or not questieDbDir then
    io.stderr:write("Questie paths missing. Set WOW_ADDON_DIR in .env or QUESTIE_DIR and QUESTIEDB_DIR.\n")
    os.exit(1)
end

local modules = {}
QuestieLoader = {
    CreateModule = function(_, name)
        modules[name] = modules[name] or {}
        return modules[name]
    end,
    ImportModule = function(_, name)
        return modules[name]
    end,
}

Questie = {
    IsForever = true,
    IsEra = false,
    IsSoM = false,
    IsSoD = false,
    IsAnniversaryEra = false,
    IsAnniversaryHardcore = false,
    IsTBC = false,
    IsWotlk = false,
    IsTitanReforged = false,
    IsCata = false,
    IsMoP = false,
    DEBUG_DEVELOP = 0,
    Debug = function() end,
}

-- Forever uses Era content numbering, plus Questie.IsForever.
Expansions = {
    Era = 1,
    Tbc = 2,
    Wotlk = 3,
    Cata = 4,
    MoP = 5,
    Current = 1,
}
modules.Expansions = Expansions

local function loadAddon(path)
    local chunk, err = loadfile(path)
    if not chunk then
        io.stderr:write(tostring(err) .. "\n")
        os.exit(1)
    end
    chunk("Questie", {})
end

loadAddon(questieDir .. "/Database/Corrections/ContentPhases/ContentPhases.lua")
loadAddon(questieDir .. "/Database/Corrections/ContentPhases/Forever.lua")
loadAddon(questieDir .. "/Database/Corrections/QuestieQuestBlacklist.lua")

local blacklistModule = modules.QuestieQuestBlacklist
local contentPhases = modules.ContentPhases
if type(blacklistModule) ~= "table" or type(blacklistModule.Load) ~= "function" then
    io.stderr:write("QuestieQuestBlacklist:Load missing.\n")
    os.exit(1)
end
if type(contentPhases) ~= "table" then
    io.stderr:write("ContentPhases missing.\n")
    os.exit(1)
end

local raw = blacklistModule:Load()
local hidden = {}
for questId, flag in pairs(raw) do
    if flag == true and type(questId) == "number" then
        hidden[questId] = true
    end
end

local toc = readFile(questieDbDir .. "/QuestieDB_Forever.toc")
if not toc then
    io.stderr:write("QuestieDB_Forever.toc missing.\n")
    os.exit(1)
end
local known = {}
for questId in toc:gmatch("X%-Quest%-(%d+)%-S:") do
    known[tonumber(questId)] = true
end

local ids = {}
for questId in pairs(hidden) do
    if known[questId] then ids[#ids + 1] = questId end
end
table.sort(ids)

local function idsFromBlacklist(text)
    local found = {}
    if type(text) ~= "string" then return found end
    for questId in text:gmatch("%[(%d+)%]%s*=%s*true") do
        found[tonumber(questId)] = true
    end
    return found
end

local outPath = root .. "/Blacklist.lua"
local previous = idsFromBlacklist(readFile(outPath))
local nextSet = {}
for _, questId in ipairs(ids) do nextSet[questId] = true end

local added, removed = {}, {}
for _, questId in ipairs(ids) do
    if not previous[questId] then added[#added + 1] = questId end
end
for questId in pairs(previous) do
    if not nextSet[questId] then removed[#removed + 1] = questId end
end
table.sort(removed)

print(string.format("Forever blacklist: %d quests in QuestieDB", #ids))
print(string.format("Added: %d", #added))
for _, questId in ipairs(added) do print("  + " .. questId) end
print(string.format("Removed: %d", #removed))
for _, questId in ipairs(removed) do print("  - " .. questId) end

if checkOnly then
    if #added > 0 or #removed > 0 then os.exit(1) end
    os.exit(0)
end

local lines = {
    "local _, ns = ...",
    "",
    "-- Generated by tools/sync-blacklist.lua from Questie's Forever blacklist.",
    "-- true entries only. HIDE_ON_MAP stays visible. Do not edit by hand.",
    "ns.hiddenQuests = {",
}
for _, questId in ipairs(ids) do
    lines[#lines + 1] = string.format("    [%d] = true,", questId)
end
lines[#lines + 1] = "}"
lines[#lines + 1] = ""
lines[#lines + 1] = "function ns.QuestHidden(questId)"
lines[#lines + 1] = "    return type(questId) == \"number\" and ns.hiddenQuests[questId] == true"
lines[#lines + 1] = "end"
lines[#lines + 1] = ""

writeFile(outPath, table.concat(lines, "\n"))
print("Wrote " .. outPath)
