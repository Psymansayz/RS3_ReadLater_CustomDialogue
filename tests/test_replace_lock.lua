-- "Show the current dialogue in its own window": shown with a dialogue box (or always), takes the
-- game's box and the option picking from the reader, and shows only the dialogue in progress.
-- Saved with full-screen boxes and the reader chosen: loaded showing the game's own.
local F = require("tests/reader_fixture")({ saved = { dialogueMode = "reader" } })
local windows, combos, texts, screen, Settings, Reader = F.windows, F.combos, F.texts, F.screen, F.Settings, F.Reader
Settings.fullScreenDialogue = true
F.init()
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end


-- The Dialogue box menu: locked on the game's own while the game shows full-screen boxes, its i saying why.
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
-- (what the menu's "i" says now: the newest one explaining the modes)
local function saysWhy()
  for i = #infoIcons, 1, -1 do
    local tip = infoIcons[i].tooltip or (infoIcons[i].options or {}).tooltip
    if tip and tip.text:find("Game's own:", 1, true) then
      return tip.text:find("full screen dialogue boxes", 1, true) ~= nil
    end
  end
end
assert(saysWhy(), "its i says why")
-- The game back to legacy boxes: the windows made again (main.lua's checkFullScreenSetting), the option
-- unlocked and still off, the i no longer saying it.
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
assert(not saysWhy(), "the i no longer says it")
replace.options.onChange(replace, 3, nil, ui.SelectionChangeEvent.SELECTED)
assert(Settings.values.dialogueMode == "window", "another can be picked")
-- Full-screen boxes again: locked on the game's own again (the choice kept), the i saying why again.
since = styleChanged(true)
replace = latestReplace()
assert(replace.disabledNow == true and modeAt(replace) == "native", "locked again")
assert(Settings.values.dialogueMode == "window", "the choice kept")
assert(saysWhy(), "the i says it again")
print("ok")
