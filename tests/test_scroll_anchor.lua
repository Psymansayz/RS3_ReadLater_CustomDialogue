-- "Show the current dialogue in its own window": shown with a dialogue box (or always), takes the
-- game's box and the option picking from the reader, and shows only the dialogue in progress.
local F = require("tests/reader_fixture")()
local pages, Settings, History, Reader = F.pages, F.Settings, F.History, F.Reader
Settings.values.newestOnTop = true
for i = 1, 6 do History.addLine({ role = "npc", speaker = "NPC " .. i, text = "Line " .. i .. "." }, true) end
F.init()
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end




-- The Dialogue tab's panels, top to bottom (their backgrounds).
local function panelRects()
  local list = {}
  for _, c in ipairs(pages[1].content.children) do
    if c.fill and not c.destroyed and c.rgba == 0xFFFFFF0D then list[#list + 1] = c end
  end
  table.sort(list, function(a, b) return a.y < b.y end)
  return list
end
local scroll = pages[1]._scroll
local function settle() for _ = 1, 4 do Reader.tick(0.2) end end
settle()
assert(pages[1].scrolledTo == 0, "opened: at the newest end (the top)")

-- Scrolled down to read: a new conversation comes in above. The view moves down with what's being read.
local before = panelRects()
assert(#before == 6, "six panels: " .. #before)
scroll.scrollY, scroll.scrollHeight, scroll.height = before[3].y + 5, 2000, 100
local anchorOffset = before[3].y - scroll.scrollY -- (the third panel is at the top of the view, 5 above it)
pages[1].scrolledTo = nil
History.addLine({ role = "npc", speaker = "NPC 7", text = "Line 7." }, true)
Reader.dialogueChanged()
settle()
local after = panelRects()
assert(#after == 7, "seven panels")
local expected = after[4].y - anchorOffset -- (the same panel, now the fourth)
assert(pages[1].scrolledTo == expected,
  ("kept on what was being read: scrolled to %s, expected %s"):format(tostring(pages[1].scrolledTo), expected))
assert(expected > scroll.scrollY, "moved down by the new panel")
-- The panels that didn't change are kept (moved, not made again); the first (newest) one was made again.
for index = 2, 6 do
  assert(not before[index].destroyed and after[index + 1] == before[index],
    "panel " .. index .. " kept, one place down")
end
assert(before[1].destroyed, "the newest panel (first, the conversation going on) made again")

-- The window made again (as at a relog): back to the same place.
scroll.scrollY = expected
local readingAt = expected
Reader.rebuild()
scroll.scrollY = 0 -- (a new window starts at the top)
pages[1].scrolledTo = nil
settle()
assert(pages[1].scrolledTo == readingAt,
  ("back where it was read after the window is made again: %s, expected %s"):format(tostring(pages[1].scrolledTo), readingAt))

-- At the newest end: new conversations followed there.
scroll.scrollY = 0
pages[1].scrolledTo = nil
History.addLine({ role = "npc", speaker = "NPC 8", text = "Line 8." }, true)
Reader.dialogueChanged()
settle()
assert(pages[1].scrolledTo == 0, "at the top: follows the new ones")

-- A game message during the dialogue going on (a panel of its own, added after it): the dialogue stays at the
-- newest end (here the top), the message below it.
local State = require("src/ui/reader_state")
require("src/game/capture").inConversation = function() return true end
local going = History.currentConversation()
local message = History.addLine({ role = "narration", source = "message", speaker = "", text = "You feel tired." },
  false, true)
Reader.dialogueChanged()
settle()
local panels = State.flows.dialogue.panels
assert(panels[1].conversation == going, "the dialogue going on first (newest at the top)")
assert(panels[2].conversation == message, "the game message after it")
Settings.values.newestOnTop = false
State.requestRenderAll()
settle()
panels = State.flows.dialogue.panels
assert(panels[#panels].conversation == going, "and last with newest at the bottom")
print("ok")
