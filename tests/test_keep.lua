id = { VarPlayer = {}, Font = setmetatable({ NOTOSANS_16 = 116 }, { __index = function() return -1 end }) }
config = { Font = { FromID = function() return { baseline = 0 } end } }
PersistentDB = { GetStructuredData = function() return nil end, SetStructuredData = function() end, Delete = function() end }
local H = require("src/data/history")
H.load("x")
local function line(t) return { role = "npc", speaker = "A", text = t } end
for i = 1, 5 do H.addLine(line("c" .. i), true) end -- c5 is current
local going = true
local function notEnded(c) return going and c == H.currentConversation() end
-- The one going on counts towards the number kept, but is never deleted.
assert(H.prune(2, notEnded) and #H.conversations == 2, "1 finished kept + the one going")
assert(H.conversations[1].lines[1].text == "c4" and H.conversations[2].lines[1].text == "c5", "oldest went")
assert(not H.prune(2, notEnded), "nothing more")
-- 0: each one deleted once it ends.
assert(H.prune(0, notEnded) and #H.conversations == 1 and H.conversations[1] == H.currentConversation(), "only the one going")
going = false
assert(H.prune(0, notEnded) and #H.conversations == 0 and H.currentConversation() == nil, "ended: deleted")
-- The most kept is set in one place (Settings.KEEP_MAX); the setting starts there.
local S = require("src/data/settings")
S.onChanged = function() end
S.load("x")
assert(S.KEEP_MAX == 200 and S.values.conversationsKept == S.KEEP_MAX, "at most 200, the default")
-- Set (the number field only sets it once it's done with: Enter or focus lost, test_settings_sections): the
-- history pruned to it at once, and again whenever conversations are saved.
H.load("y")
for i = 1, 180 do H.addLine(line("k" .. i), true) end
local function notGoing() return false end
local function tick() -- (as main.lua's saveEnded)
    local keep = S.values.conversationsKept
    if keep < S.KEEP_MAX then H.prune(keep, notGoing) end
end
tick()
assert(#H.conversations == 180, "at the default (200): nothing deleted")
S.set("conversationsKept", 150)
tick()
assert(#H.conversations == 150, "pruned to 150: " .. #H.conversations)
assert(H.conversations[1].lines[1].text == "k31", "the oldest went")
-- Restored to the default: no wait needed for nothing to be deleted.
S.restoreDefaults()
tick()
assert(#H.conversations == 150, "nothing more deleted")
print("ok")
