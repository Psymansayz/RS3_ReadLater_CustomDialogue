PersistentDB = { GetStructuredData = function() return nil end, SetStructuredData = function() end, Delete = function() end }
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
-- Typed into the box: 150 passes through 1 and 15 on its way, a server tick or two apart. The history is
-- pruned only to the value saved (3 seconds after the last change), so nothing below 150 is deleted.
H.load("y")
for i = 1, 180 do H.addLine(line("k" .. i), true) end
local function notGoing() return false end
local function tick() -- (a server tick: Settings.tick runs every frame, about 0.6 s of them)
    S.tick(0.6)
    local keep = S.settledKeep()
    if keep < S.KEEP_MAX then H.prune(keep, notGoing) end
end
assert(S.settledKeep() == 200, "settled at what was loaded")
for _, typed in ipairs({ 1, 15, 150 }) do
    S.set("conversationsKept", typed)
    tick()
    tick()
    assert(#H.conversations == 180, "nothing deleted while typing " .. typed)
end
tick() tick()
assert(#H.conversations == 180, "still nothing deleted 2.4 s after the last key")
for _ = 1, 10 do tick() end
assert(S.settledKeep() == 150 and #H.conversations == 150, "pruned to 150 once it stayed: " .. #H.conversations)
assert(H.conversations[1].lines[1].text == "k31", "the oldest went")
-- Restored to the default: no wait needed for nothing to be deleted.
S.restoreDefaults()
tick()
assert(#H.conversations == 150, "nothing more deleted")
print("ok")
