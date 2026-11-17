PersistentDB = { GetStructuredData = function() return nil end, SetStructuredData = function() end }
local H = require("src/data/history")
H.load("x")
local function line(t) return { role = "npc", speaker = "A", text = t } end
for i = 1, 5 do H.addLine(line("c" .. i), true) end -- c5 is current
local going = true
local function isGoing(c) return going and c == H.currentConversation() end
assert(H.prune(2, isGoing) and #H.conversations == 3, "2 finished kept + the one going")
assert(H.conversations[1].lines[1].text == "c3" and H.conversations[3].lines[1].text == "c5", "oldest went")
assert(not H.prune(2, isGoing), "nothing more")
-- 0: each one deleted once it ends.
assert(H.prune(0, isGoing) and #H.conversations == 1 and H.conversations[1] == H.currentConversation(), "only the one going")
going = false
assert(H.prune(0, isGoing) and #H.conversations == 0 and H.currentConversation() == nil, "ended: deleted")
-- The most kept is set in one place (Settings.KEEP_MAX); the setting starts there.
local S = require("src/data/settings")
S.load()
assert(S.KEEP_MAX == 200 and S.values.conversationsKept == S.KEEP_MAX, "at most 200, the default")
print("ok")
