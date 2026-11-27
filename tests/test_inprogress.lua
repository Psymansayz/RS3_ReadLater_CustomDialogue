local LABEL = 4
local function label(text, y) return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end } end
local interfaces = {}
require("tests/box_fixture")({ boxes = function() return interfaces end, noDynamic = true })
local C = require("src/game/capture")
require("tests/callback_stubs")()
local changes, starts = 0, {}
C.onLine = function(line, startNew) starts[#starts + 1] = startNew end
C.onConversationChanged = function() changes = changes + 1 end
assert(C.inConversation() == false)
interfaces[1184] = { [4] = label("Bob", 0), [10] = label("Hi.", 20) }; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(C.inConversation() == true and changes == 1, "started")
interfaces = {}
C.readBox(C.boxOnScreen()) C.onServerTick()
assert(C.inConversation() == true, "one quiet tick: still going")
C.readBox(C.boxOnScreen()) C.onServerTick()
assert(C.inConversation() == false and changes == 2, "finished after 2 quiet ticks (~1.2 s)")
-- dialogue resumes within ~5 s (e.g. after a cutscene pause): same conversation, in progress again
C.onMiniMenuEntrySelected({ actionEntryType = 1, componentData = { component = { interfaceID = 1184 } } })
interfaces[1184] = { [4] = label("Bob", 0), [10] = label("Where was I?", 20) }; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(C.inConversation() == true and changes == 3 and starts[2] == false, "resumed in the same panel")
print("ok")
