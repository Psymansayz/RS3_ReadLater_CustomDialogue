-- "Show the current dialogue in its own window": shown with a dialogue box (or always), takes the
-- game's box and the option picking from the reader, and shows only the dialogue in progress.
-- Saved with full-screen boxes and the reader chosen: loaded showing the game's own.
local F = require("tests/reader_fixture")({ saved = { dialogueMode = "reader" } })
local windows, combos, texts, screen, Settings, Reader = F.windows, F.combos, F.texts, F.screen, F.Settings, F.Reader
Settings.fullScreenDialogue = true
F.init()
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end


-- The Dialogue box menu: locked on the game's own while the game shows full-screen boxes, with its note.
local State = require("src/ui/reader_state")
local function modeAt(menu) return Settings.DIALOGUE_MODES[menu.options.selectedID].mode end
-- (the Dialogue box menu: the newest combo box listing the modes)
local function modeMenuIn(list)
    for i = #list, 1, -1 do
        local entries = list[i].options and list[i].options.entries
        if not list[i].destroyed and entries and #entries == #Settings.DIALOGUE_MODES then return list[i] end
    end
end
local replace = modeMenuIn(combos)
assert(replace ~= nil, "the menu")
assert(replace.disabledNow == true and modeAt(replace) == "native", "locked on the game's own")
local note
for _, t in ipairs(texts) do if t.content and t.content:find("full screen dialogue boxes", 1, true) then note = t end end
assert(note ~= nil, "the note says why")
-- The game back to legacy boxes: the windows made again (main.lua's checkFullScreenSetting), the option
-- unlocked and still off, the note gone.
local function noteSince(from)
  for i = from, #texts do
    if texts[i].content and texts[i].content:find("full screen dialogue boxes", 1, true) then return texts[i] end
  end
end
local function latestReplace() return modeMenuIn(combos) end
local function styleChanged(fullScreen)
  Settings.fullScreenDialogue = fullScreen
  local since = #texts + 1
  Reader.rebuild()
  for _ = 1, 3 do Reader.tick(0.5) end
  assert(#texts >= since, "the page made again")
  return since
end
local since = styleChanged(false)
replace = latestReplace()
assert(replace.disabledNow == false and modeAt(replace) == "reader", "unlocked, back to the reader")
assert(noteSince(since) == nil, "the note gone")
replace.options.onChange(replace, 3, nil, ui.SelectionChangeEvent.SELECTED)
assert(Settings.values.dialogueMode == "window", "another can be picked")
-- Full-screen boxes again: locked on the game's own again (the choice kept), the note back.
since = styleChanged(true)
replace = latestReplace()
assert(replace.disabledNow == true and modeAt(replace) == "native", "locked again")
assert(Settings.values.dialogueMode == "window", "the choice kept")
assert(noteSince(since) ~= nil, "the note back")
print("ok")
