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
function ui.Interfaces:GetInterface(i)
    return interfaces[i] and { GetComponent = function(_, s) return ui.Interfaces:GetComponent(i, s) end } or nil
end
-- (its outer component in the game's own tree, as a box on screen)
-- (a box shows while any of its parts does)
local function anyShown(parts)
    for _, part in pairs(parts) do
        if part.visibleGlobal == true then return true end
    end
    return false
end
function ui.Interfaces:GetComponent(i, s)
    if s == nil then return { width = 1920, height = 1080 } end -- the game area (by its combined id)
  local control = interfaces[i] and interfaces[i][s] or nil
  if control == nil and s == 0 and interfaces[i] then
      control = { interfaceID = i, parent = { interfaceID = 1477 }, visibleGlobal = anyShown(interfaces[i]),
          width = 506, height = 130 }
  end
  -- (no dynamic children unless a test gives some, as the game's components have the method)
  if control ~= nil and control.IterateDynamicComponents == nil then
    control.IterateDynamicComponents = function() end
  end
  return control
end
id = { Interface = setmetatable({}, { __index = function() return nil end, __pairs = function() return next, {}, nil end }) }
Player = { GetEntity = function() return { displayName = "Mage Lady" } end }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000, CUTSCENE_VAR = 1113 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local Cutscene = require("src/game/cutscene")
C.enabled = true
local lines = {}
C.onLine = function(line, startNew, separate) lines[#lines + 1] = { line = line, new = startNew, separate = separate } end
local OptionButtons = require("src/game/option_buttons")
local changes = {}
Cutscene.onChanged = function(playing) -- (as main.lua passes it on)
  C.cutsceneChanged(playing)
  changes[#changes + 1] = playing
end
-- (CUTSCENE_VAR's flags are the game's varbits: STATUS bit 0, HIDETOPLEVELFEATURES bit 2, KEEP_UI bit 6)
var = { VarPlayer = { CUTSCENE_STATUS = { value = 0 }, CUTSCENE_HIDETOPLEVELFEATURES = { value = 0 },
  CUTSCENE_KEEP_UI = { value = 0 } } }
local function cutscene(value)
  local flags = var.VarPlayer
  flags.CUTSCENE_STATUS.value, flags.CUTSCENE_HIDETOPLEVELFEATURES.value = value & 1, value >> 2 & 1
  flags.CUTSCENE_KEEP_UI.value = value >> 6 & 1
  Cutscene.onVarTransmit(1113)
end
cutscene(423) -- (as seen in game: 256 outside a cutscene, 423 in one)
assert(Cutscene.playing and changes[1] == true, "a cutscene started")
local function show(text)
  interfaces[1372] = { [2] = label(text, 0, 2), [3] = label(text, 0, 3) }
  C.pollFast(C.boxOnScreen()) C.poll()
end
show("Enough!")
assert(#lines == 1 and lines[1].line.text == "Enough!" and lines[1].new == true and lines[1].line.source == "subtitle",
  "the first subtitle: read once, a new conversation, even with narration not captured: " .. tostring(lines[1] and lines[1].line.text))
interfaces[1372][2].visibleGlobal, interfaces[1372][3].visibleGlobal = false, false
local endedEarly = false
C.onConversationChanged = function() endedEarly = endedEarly or not C.inConversation() end
for _ = 1, 10 do C.pollFast(C.boxOnScreen()) C.poll() end -- (hidden a moment between lines, longer than a conversation's pause)
C.onConversationChanged = nil
assert(Cutscene.playing, "still in the cutscene")
assert(C.inConversation() and not endedEarly,
  "the scene's conversation still going (the reader stands in for its box till the cutscene ends)")
show("You are Legatus Maximus, you are supposed to be loyal.")
show("Never.")
assert(#lines == 3 and not lines[2].new and not lines[2].separate and not lines[3].new and not lines[3].separate,
  "the rest join it (not panels of their own)")
assert(C.boxOnScreen() == 1372, "the open panel counts as on screen")
-- Its text hidden: still counted (between two lines), and on through a silent part, till the cutscene ends (what
-- stands in for it stays up as long as the cutscene plays).
interfaces[1372][2].visibleGlobal, interfaces[1372][3].visibleGlobal = false, false
C.pollFast(C.boxOnScreen()) C.poll() C.pollFast(C.boxOnScreen()) C.poll()
assert(C.boxOnScreen() == 1372, "between two lines: still counts")
for _ = 1, 10 do C.pollFast(C.boxOnScreen()) C.poll() end
assert(C.boxOnScreen() == 1372, "no line for a while, the cutscene still playing: still counts")
interfaces[1372] = nil
C.pollFast(C.boxOnScreen()) C.poll()
assert(C.boxOnScreen() == nil, "closed: gone")
cutscene(256) cutscene(423)
show("Kill these traitors!")
assert(#lines == 4 and lines[4].new == true, "the next cutscene: a new conversation")
-- Skipped: the cutscene ends with the panel still loaded, its text hidden. Not on screen any more, nothing read.
interfaces[1372][2].visibleGlobal, interfaces[1372][3].visibleGlobal = false, false
local endedConversation = false
C.onConversationChanged = function() endedConversation = not C.inConversation() end
cutscene(256)
assert(not Cutscene.playing and changes[4] == false, "the cutscene over")
C.pollFast(C.boxOnScreen()) C.poll() C.pollFast(C.boxOnScreen()) C.poll()
assert(not C.inConversation() and endedConversation, "its conversation over a moment after it, and told")
C.onConversationChanged = nil
C.pollFast(C.boxOnScreen()) C.poll()
assert(C.boxOnScreen() == nil, "skipped: the panel left loaded doesn't count")
interfaces[1372][3].visibleGlobal = true
C.pollFast(C.boxOnScreen()) C.poll()
assert(#lines == 4, "nor is its text read outside a cutscene")
-- One told in dialogue boxes (seen in game): the interface hidden (262) without STATUS: a cutscene all the same.
cutscene(262)
assert(Cutscene.playing and changes[5] == true, "the game's interface hidden: in a cutscene")
cutscene(256)
assert(not Cutscene.playing and changes[6] == false, "shown again: over")
-- (KEEP_UI, not seen set yet: the interface asked to stay, so not one to hide for)
cutscene(256 | 64 | 4 | 1)
assert(not Cutscene.playing, "the interface kept: not hidden for")

-- The message box: narration during a cutscene (a story told in it), a game message otherwise.
interfaces = {}
C.pollFast(C.boxOnScreen()) C.poll()
cutscene(423)
interfaces[1186] = { [3] = label("The god of chaos returned to Gielinor.", 0, 3) }
C.pollFast(C.boxOnScreen()) C.poll()
assert(lines[#lines].line.text == "The god of chaos returned to Gielinor." and lines[#lines].line.source == "dialogue",
  "in a cutscene: narration")
cutscene(256)
interfaces[1186] = { [3] = label("You find a chicken!", 0, 3) }
C.pollFast(C.boxOnScreen()) C.poll()
assert(lines[#lines].line.text == "You find a chicken!" and lines[#lines].line.source == "message",
  "outside one: a game message")
cutscene(256)
-- A cutscene told in still pictures (IMAGE_SEQUENCE) doesn't set CUTSCENE_VAR: one plays while it's open.
interfaces[94] = {}
Cutscene.poll() -- (main.lua's server tick)
assert(Cutscene.playing and changes[7] == true, "pictures open: in a cutscene")
interfaces[94] = nil
Cutscene.poll()
assert(not Cutscene.playing and changes[8] == false, "closed: over")
-- In a cutscene, a message box with the subtitle panel still loaded (an earlier line, its text hidden): the
-- message box is the one on screen.
cutscene(262)
interfaces[1372] = { [2] = label("Kill these traitors!", 0, 2), [3] = label("Kill these traitors!", 0, 3) }
interfaces[1372][2].visibleGlobal, interfaces[1372][3].visibleGlobal = false, false
for _ = 1, 5 do C.pollFast(C.boxOnScreen()) C.poll() end
interfaces[1186] = { [3] = label("Your mind is cast back through time.", 0, 3) }
interfaces[1186][3].interfaceID = 1186
local showingWas, shown = OptionButtons.showing, nil
OptionButtons.showing = function(interfaceID, ...) shown = interfaceID return showingWas(interfaceID, ...) end
C.pollFast(C.boxOnScreen()) C.poll()
OptionButtons.showing = showingWas
assert(shown == 1186, "the message box shown, not the subtitle panel: " .. tostring(shown))
interfaces[1186], interfaces[1372] = nil, nil
cutscene(256)
-- A speech box moving on by itself (seen in a cutscene): its continue button (CLICK_CONTINUE_BUTTON) hidden, so it
-- isn't one to continue (no continue arrow); with the button shown, it is.
local button = { visibleGlobal = false, interfaceID = 1184, staticID = 11 }
interfaces[1184] = { [4] = label("War", 0, 4), [10] = label("In glorious combat.", 20, 10), [11] = button }
interfaces[1184][4].interfaceID, interfaces[1184][10].interfaceID = 1184, 1184
C.pollFast(C.boxOnScreen()) C.poll()
assert(OptionButtons.continueShowing() == false, "moving on by itself: not one to continue")
button.visibleGlobal = true
interfaces[1184][10].content = "Then go."
C.pollFast(C.boxOnScreen()) C.poll()
assert(OptionButtons.continueShowing() == true, "its button shown: one to continue")
interfaces[1184] = nil
C.pollFast(C.boxOnScreen()) C.poll()
-- The player's side of the box (CHAT_V2_RIGHT) naming someone else: an NPC (cutscenes put them there too, seen
-- with Saradomin); naming the player: the player.
local function right(speaker, text)
  interfaces[1191] = { [4] = label(speaker, 0, 4), [10] = label(text, 20, 10) }
  interfaces[1191][4].interfaceID, interfaces[1191][10].interfaceID = 1191, 1191
  C.pollFast(C.boxOnScreen()) C.poll()
  return lines[#lines].line
end
-- A cutscene starting or ending always starts or ends a conversation: a box straight after it starts a new one,
-- even with the conversation before still open.
local before = right("Zamorak", "Not yet.")
assert(C.inConversation(), "a conversation going")
cutscene(423)
assert(not C.inConversation(), "the cutscene started: that conversation over")
local first = right("Zamorak", "Now it begins.")
assert(lines[#lines].new == true and first ~= before, "the cutscene's first line: a new conversation")
right("Zamorak", "Watch.")
assert(lines[#lines].new == false, "the next joins it")
cutscene(256)
assert(not C.inConversation(), "the cutscene ended: its conversation over")
right("Zamorak", "Back to it.")
assert(lines[#lines].new == true, "after it: a new conversation")
interfaces[1191] = nil
for _ = 1, 10 do C.pollFast(C.boxOnScreen()) C.poll() end
local line = right("Saradomin", "You are defeated, Zamorak.")
assert(line.role == "npc" and line.speaker == "Saradomin", "another name on the player's side: an NPC: " .. line.role)
line = right("Mage Lady", "Give up the Stone!")
assert(line.role == "player", "the player's own name: the player")
print("ok")
