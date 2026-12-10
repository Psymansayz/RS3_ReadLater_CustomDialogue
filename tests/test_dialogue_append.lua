-- The conversation in progress on the Dialogue tab: a new line adds only its own labels to the panel already drawn,
-- and what that draws matches drawing the whole tab again. A line changed in place (a pick), or options that can no
-- longer be picked, still draw correctly.
local F = require("tests/reader_fixture")()
local pages, Settings, History, Reader = F.pages, F.Settings, F.History, F.Reader
local State = require("src/ui/reader_state")
local OptionButtons = F.OptionButtons
F.init()
F.Settings.values.optionButtons = false -- (plain options, as these checks were written for)
local Capture = require("src/game/capture")
Capture.inConversation = function() return true end
require("src/game/box_state").recentlyUp = function() return true end -- (its box up)
Capture.conversationJoinable = function() return true end
Settings.values.dialogueMode = "reader" -- (the dialogue picked in the reader: its panel stands in for the box)
CONTINUE_SHOWING = true
-- A long conversation: speakers taking turns and repeating, a pick with the player's line repeating it.
local speakers = { "Hans", "Hans", "Zezima", "Bob" }
History.addLine({ role = "npc", speaker = "Hans", text = "Hello." }, true)
for n = 1, 99 do
  local speaker = speakers[n % #speakers + 1]
  History.addLine({ role = speaker == "Zezima" and "player" or "npc", speaker = speaker, text = "Line " .. n .. "." },
    false)
  if n == 50 then
    History.addLine({ role = "options", speaker = "Zezima", text = "", options = { "Yes.", "No." },
      chosen = 1 }, false)
    History.addLine({ role = "player", speaker = "Zezima", text = "Yes." }, false)
  end
end
local conversation = History.currentConversation()
Reader.show()
local function settle() for _ = 1, 3 do Reader.onFrame(0.5) end end
settle()

-- What the Dialogue page shows, top to bottom: every label, rectangle and sprite on it.
local function shown()
  local list = {}
  for _, c in ipairs(pages[1].content.children) do
    if not c.destroyed and not c.hidden then
      list[#list + 1] = table.concat({ tostring(c.content or c.spriteID or c.rgba), c.x, c.y, c.width, c.height,
        tostring(c.rgba), tostring(c.font) }, " ")
    end
  end
  table.sort(list)
  return list
end
local function labels()
  local list = {}
  for _, c in ipairs(pages[1].content.children) do
    if not c.destroyed and type(c.content) == "string" then list[#list + 1] = c end
  end
  return list
end
-- The page drawn whole again (a style change: nothing reused) gives what was drawn line by line.
local function matchesFullDraw(what)
  local before = shown()
  State.renderGeneration, State.pending.dialogue = State.renderGeneration + 1, true -- (a restyle)
  settle()
  local after = shown()
  assert(#before == #after, ("%s: %d things shown, %d when drawn whole"):format(what, #before, #after))
  for index = 1, #before do
    assert(before[index] == after[index], ("%s: %s, drawn whole: %s"):format(what, before[index], after[index]))
  end
end
matchesFullDraw("the first draw")
assert(#labels() > 150, "the long conversation's labels: " .. #labels())
local function arrowsShown()
  local found = 0
  for _, c in ipairs(pages[1].content.children) do
    if not c.destroyed and not c.hidden and c.spriteID == id.Sprite.BUTTON_ARROW_DIALOGUE_NEXT then
      found = found + 1
    end
  end
  return found
end
assert(arrowsShown() == 1, "the continue arrow on the panel standing in for the box")

-- A new line from someone new: only its name and text made, the earlier labels left where they were.
local function addLine(line)
  History.addLine(line, false)
  Reader.dialogueChanged()
end
local function newLine(line, made, what)
  local earlier = labels()
  local places = {}
  for index, label in ipairs(earlier) do places[index] = label.y end
  local count = #ui.madeTexts
  addLine(line)
  settle()
  assert(#ui.madeTexts - count == made, ("%s: %d labels made, expected %d"):format(what, #ui.madeTexts - count, made))
  for index, label in ipairs(earlier) do
    assert(not label.destroyed and label.y == places[index],
      what .. ": an earlier label kept in place: " .. label.content)
  end
  matchesFullDraw(what)
end
newLine({ role = "npc", speaker = "Duke", text = "A new speaker." }, 2, "a new speaker")
-- The same speaker again (no name, the small gap), then the player (a name and the speaker's gap).
newLine({ role = "npc", speaker = "Duke", text = "Still me." }, 1, "the same speaker")
newLine({ role = "player", speaker = "Zezima", text = "Me now." }, 2, "the player")

-- Options waiting to be picked (pickable here: coloured and laid over the game's buttons), then picked: the panel is
-- drawn again with the pick, matching a whole draw.
addLine({ role = "options", speaker = "Zezima", text = "", options = { "Left.", "Right." } })
settle()
local choice = conversation.lines[#conversation.lines]
local flow = State.flows.dialogue
assert(flow.pickableOptions ~= nil and flow.pickableOptions.line == choice, "the options pickable here")
matchesFullDraw("options waiting")
assert(flow.pickableOptions ~= nil and flow.pickableOptions.line == choice, "still pickable after a whole draw")
-- The game's options box goes (the continue button back): the options are no longer pickable here.
OptionButtons.isOpenAndReplacing = function(line) return line ~= choice end
State.pending.dialogue = false
require("src/game/box_state").onContinueChanged()
assert(State.pending.dialogue, "options no longer pickable: drawn again")
settle()
assert(flow.pickableOptions == nil, "no options pickable")
matchesFullDraw("options no longer pickable")
OptionButtons.isOpenAndReplacing = function() return true end
choice.chosen = 2
History.lineChanged(choice)
Reader.dialogueChanged()
settle()
local picked = false
for _, label in ipairs(labels()) do picked = picked or label.content == "2. Right." end
assert(picked, "the pick shown")
matchesFullDraw("a pick")
-- The player's line repeating the pick: skipped, so nothing made.
newLine({ role = "player", speaker = "Zezima", text = "Right." }, 0, "the pick repeated")
newLine({ role = "npc", speaker = "Hans", text = "Off you go." }, 2, "after the pick")
-- Lines one after another, with no whole draw between them: each adds only its own label.
for n = 1, 3 do
  local made = #ui.madeTexts
  addLine({ role = "npc", speaker = "Hans", text = "And another thing, " .. n .. "." })
  settle()
  assert(#ui.madeTexts - made == 1, ("line %d in a row: %d labels made"):format(n, #ui.madeTexts - made))
end
matchesFullDraw("lines in a row")

-- A line named late (its speaker set in place): drawn again with the name.
addLine({ role = "npc", speaker = "", text = "Who said that?" })
settle()
local late = conversation.lines[#conversation.lines]
late.speaker = "Bob"
History.lineChanged(late)
Reader.dialogueChanged()
settle()
matchesFullDraw("a line named late")

-- The continue button going and coming: the arrow hidden and shown, nothing drawn again.
local count = #ui.madeTexts
CONTINUE_SHOWING = false
State.pending.dialogue = false
require("src/game/box_state").onContinueChanged()
assert(not State.pending.dialogue and arrowsShown() == 0, "the arrow hidden, nothing drawn again")
CONTINUE_SHOWING = true
require("src/game/box_state").onContinueChanged()
assert(not State.pending.dialogue and #ui.madeTexts == count and arrowsShown() == 1, "shown again, nothing drawn")

-- On the game's buttons: options waiting go on buttons, a pick keeps them up with it pressed while they are the newest
-- line, and the next line shows the pick as the player's line instead.
Settings.set("optionButtons", true)
OptionButtons.isOpenAndReplacing = function() return true end
addLine({ role = "options", speaker = "Zezima", text = "", options = { "Up.", "Down." } })
settle()
local onButtons = conversation.lines[#conversation.lines]
assert(flow.pickableOptions ~= nil and flow.pickableOptions.buttons ~= nil and #flow.pickableOptions.buttons == 2, "on buttons")
matchesFullDraw("options on buttons")
onButtons.chosen = 1
History.lineChanged(onButtons)
Reader.dialogueChanged()
settle()
assert(flow.pickableOptions ~= nil and flow.pickableOptions.buttons[1].top.sprites[1].spriteID == id.Sprite.AIF_NPC_CHAT_SELECTBTN_1_6,
    "the pick pressed")
addLine({ role = "player", speaker = "Zezima", text = "Up." })
settle()
local pickShown = false
for _, label in ipairs(labels()) do pickShown = pickShown or label.content == "1. Up." end
assert(pickShown and flow.pickableOptions == nil, "the pick shown once the options aren't the newest line")
matchesFullDraw("after a pick on buttons")
print("ok")
