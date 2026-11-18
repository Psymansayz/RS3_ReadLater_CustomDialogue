-- A cutscene's subtitles (CUTSCENE_SUBTITLE_PANEL, as seen in game): its text part read once (not its drop
-- shadow's copy too), nobody named; every line of one cutscene in one conversation, the first starting it; the
-- panel staying open between lines (its text hidden a moment) without ending it; the next cutscene a new one;
-- and all of it only while a cutscene plays (the game's CUTSCENE_VAR), as a skipped one leaves the panel loaded.
local LABEL = 4
ui = { ComponentType = { LABEL = LABEL }, Interfaces = {}, ModelType = { NPC_HEAD = 2, PLAYER_HEAD = 3 } }
local interfaces = {}
local function label(text, y, s)
  return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, height = 20, interfaceID = 1372,
    staticID = s, IterateDynamicComponents = function() end }
end
function ui.Interfaces:GetInterface(i) return interfaces[i] and {} or nil end
-- (its outer component in the game's own tree, as a box on screen)
function ui.Interfaces:GetComponent(i, s)
  local control = interfaces[i] and interfaces[i][s] or nil
  if control == nil and s == 0 and interfaces[i] then control = { interfaceID = i, parent = { interfaceID = 1477 } } end
  return control
end
id = { Interface = setmetatable({}, { __index = function() return nil end, __pairs = function() return next, {}, nil end }) }
Player = { GetEntity = function() return { displayName = "Mage Lady" } end }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000, CUTSCENE_VAR = 1113 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
C.enabled = { dialogue = true, choices = true, narration = false, messages = false }
local lines = {}
C.onLine = function(line, startNew, separate) lines[#lines + 1] = { line = line, new = startNew, separate = separate } end
local changes = {}
C.onCutsceneChanged = function(playing) changes[#changes + 1] = playing end
-- (CUTSCENE_VAR's flags are the game's varbits: STATUS bit 0, HIDETOPLEVELFEATURES bit 2, KEEP_UI bit 6)
var = { VarPlayer = { CUTSCENE_STATUS = { value = 0 }, CUTSCENE_HIDETOPLEVELFEATURES = { value = 0 },
  CUTSCENE_KEEP_UI = { value = 0 } } }
local function cutscene(value)
  local flags = var.VarPlayer
  flags.CUTSCENE_STATUS.value, flags.CUTSCENE_HIDETOPLEVELFEATURES.value = value & 1, value >> 2 & 1
  flags.CUTSCENE_KEEP_UI.value = value >> 6 & 1
  C.onVarTransmit({ var = { id = 1113 }, newValue = value })
end
cutscene(423) -- (as seen in game: 256 outside a cutscene, 423 in one)
assert(C.inCutscene and changes[1] == true, "a cutscene started")
local function show(text)
  interfaces[1372] = { [2] = label(text, 0, 2), [3] = label(text, 0, 3) }
  C.poll()
end
show("Enough!")
assert(#lines == 1 and lines[1].line.text == "Enough!" and lines[1].new == true and lines[1].line.source == "subtitle",
  "the first subtitle: read once, a new conversation, even with narration not captured: " .. tostring(lines[1] and lines[1].line.text))
interfaces[1372][2].visibleGlobal, interfaces[1372][3].visibleGlobal = false, false
for _ = 1, 10 do C.poll() end -- (hidden a moment between lines, longer than a conversation's pause)
assert(C.inCutscene, "still in the cutscene")
show("You are Legatus Maximus, you are supposed to be loyal.")
show("Never.")
assert(#lines == 3 and not lines[2].new and not lines[2].separate and not lines[3].new and not lines[3].separate,
  "the rest join it (not panels of their own)")
assert(C.boxOnScreen() == 1372, "the open panel counts as on screen")
-- Its text hidden: still counted a moment (between two lines), then not (a silent part of the cutscene).
interfaces[1372][2].visibleGlobal, interfaces[1372][3].visibleGlobal = false, false
C.poll() C.poll()
assert(C.boxOnScreen() == 1372, "between two lines: still counts")
C.poll() C.poll()
assert(C.boxOnScreen() == nil, "no line for a while: no box")
interfaces[1372] = nil
C.poll()
assert(C.boxOnScreen() == nil, "closed: gone")
show("Kill these traitors!")
assert(#lines == 4 and lines[4].new == true, "the next cutscene: a new conversation")
-- Skipped: the cutscene ends with the panel still loaded, its text hidden. Not on screen any more, nothing read.
interfaces[1372][2].visibleGlobal, interfaces[1372][3].visibleGlobal = false, false
cutscene(256)
assert(not C.inCutscene and changes[2] == false, "the cutscene over")
C.poll()
assert(C.boxOnScreen() == nil, "skipped: the panel left loaded doesn't count")
interfaces[1372][3].visibleGlobal = true
C.poll()
assert(#lines == 4, "nor is its text read outside a cutscene")
-- One told in dialogue boxes (seen in game): the interface hidden (262) without STATUS: a cutscene all the same.
cutscene(262)
assert(C.inCutscene and changes[3] == true, "the game's interface hidden: in a cutscene")
cutscene(256)
assert(not C.inCutscene and changes[4] == false, "shown again: over")
-- (KEEP_UI, not seen set yet: the interface asked to stay, so not one to hide for)
cutscene(256 | 64 | 4 | 1)
assert(not C.inCutscene, "the interface kept: not hidden for")
cutscene(256)
-- A cutscene told in still pictures (IMAGE_SEQUENCE) doesn't set CUTSCENE_VAR: one plays while it's open.
interfaces[94] = {}
C.poll()
assert(C.inCutscene and changes[5] == true, "pictures open: in a cutscene")
interfaces[94] = nil
C.poll()
assert(not C.inCutscene and changes[6] == false, "closed: over")
-- A speech box moving on by itself (seen in a cutscene): its continue button (CLICK_CONTINUE_BUTTON) hidden, so it
-- isn't one to continue (no continue arrow); with the button shown, it is.
local OptionButtons = require("src/game/option_buttons")
local button = { visibleGlobal = false, interfaceID = 1184, staticID = 11 }
interfaces[1184] = { [4] = label("War", 0, 4), [10] = label("In glorious combat.", 20, 10), [11] = button }
interfaces[1184][4].interfaceID, interfaces[1184][10].interfaceID = 1184, 1184
C.poll()
assert(OptionButtons.continueShowing() == false, "moving on by itself: not one to continue")
button.visibleGlobal = true
interfaces[1184][10].content = "Then go."
C.poll()
assert(OptionButtons.continueShowing() == true, "its button shown: one to continue")
print("ok")
