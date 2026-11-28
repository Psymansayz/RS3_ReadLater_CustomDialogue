local LABEL = 4
local function label(text, y, s)
  return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, height = 20, interfaceID = 1188, staticID = s,
    IterateDynamicComponents = function() end }
end
local interfaces = require("tests/box_fixture")({ player = "Mage Lady", noDynamic = true })
local C = require("src/game/capture")
require("tests/callback_stubs")()
local lines, made = {}, 0
C.onLine = function(line) lines[#lines + 1] = line end
C.onLineChanged = function() made = made + 1 end
local ended = 0 -- Times the join window closed, which is when the conversation is saved.
C.onConversationEnded = function() ended = ended + 1 end
local function choice(opts)
  local t = { [3] = label("Select an Option", 0, 3) }
  for i, o in ipairs(opts) do t[4 + i * 2] = label(o, 20 * i, 4 + i * 2); t[5 + i * 2] = label(i .. ".", 20 * i, 5 + i * 2) end
  interfaces[1188] = t; C.readBox(C.boxOnScreen()) C.onServerTick()
end
local function close() interfaces[1188] = nil; C.readBox(C.boxOnScreen()) C.onServerTick() end
interfaces[1184] = { [4] = label("Bob", 0, 4), [10] = label("Hello.", 20, 10) }; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(C.conversationJoinable(), "talking")
interfaces[1184] = nil; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(C.conversationJoinable() and not C.inConversation() or C.conversationJoinable(), "closed: still going for a while")
C.readBox(C.boxOnScreen()) C.onServerTick() C.readBox(C.boxOnScreen()) C.onServerTick()
assert(C.conversationJoinable() and ended == 0, "a few ticks on: still going")
-- The player walks off: over at once.
C.onMiniMenuEntrySelected({ actionEntryType = 0, actionType = 0, fullText = "Walk here" })
assert(not C.conversationJoinable() and ended == 1, "walked off: over")
-- A new conversation; a click while the box is still up closes it to new dialogue at once (only chatbox conversations
-- run alongside another), but it's only reported over, once, when it's no longer in progress.
interfaces[1184] = { [4] = label("Ann", 0, 4), [10] = label("Hi.", 20, 10) }; C.readBox(C.boxOnScreen()) C.onServerTick()
C.onMiniMenuEntrySelected({ actionEntryType = 0, actionType = 0, fullText = "Walk here" })
assert(not C.conversationJoinable() and ended == 1, "box still up: closed but still in progress")
interfaces[1184] = nil; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(ended == 1, "box just gone: still in progress")
C.readBox(C.boxOnScreen()) C.onServerTick() C.readBox(C.boxOnScreen()) C.onServerTick()
assert(not C.conversationJoinable() and ended == 2, "box gone after walking: over, reported once")
-- Quiet for long enough: over.
interfaces[1184] = { [4] = label("Cy", 0, 4), [10] = label("Yo.", 20, 10) }; C.readBox(C.boxOnScreen()) C.onServerTick()
interfaces[1184] = nil; C.readBox(C.boxOnScreen()) C.onServerTick() for i = 1, 10 do C.readBox(C.boxOnScreen()) C.onServerTick() end
assert(not C.conversationJoinable() and ended == 3, "over after the wait, reported once: " .. ended)
print("ok")
