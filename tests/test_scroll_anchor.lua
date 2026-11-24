-- The Dialogue tab keeps the player's place as conversations come in (oldest at the top, newest at the bottom), and
-- reuses the panels that didn't change, the first one included.
local F = require("tests/reader_fixture")()
local pages, History, Reader = F.pages, F.History, F.Reader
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
assert(pages[1].scrolledTo == math.maxinteger, "opened: at the newest end (the bottom)")

-- Scrolled up to read: a new conversation comes in below. The view stays on what's being read.
local before = panelRects()
assert(#before == 6, "six panels: " .. #before)
scroll.scrollY, scroll.scrollHeight, scroll.height = before[3].y + 5, 2000, 100
local readingAt = scroll.scrollY
pages[1].scrolledTo = nil
History.addLine({ role = "npc", speaker = "NPC 7", text = "Line 7." }, true)
Reader.dialogueChanged()
settle()
local after = panelRects()
assert(#after == 7, "seven panels")
assert(pages[1].scrolledTo == readingAt,
  ("kept on what was being read: scrolled to %s, expected %s"):format(tostring(pages[1].scrolledTo), readingAt))
-- The panels that didn't change are kept in place, the first (oldest) one too; the sixth, no longer the latest,
-- collapses.
for index = 1, 5 do
  assert(not before[index].destroyed and after[index] == before[index], "panel " .. index .. " kept")
end
assert(before[6].destroyed, "the sixth made again, collapsed")

-- The window made again (as at a relog): back to the same place.
Reader.rebuild()
scroll.scrollY = 0 -- (a new window starts at the top)
pages[1].scrolledTo = nil
settle()
assert(pages[1].scrolledTo == readingAt, ("back where it was read after the window is made again: %s, expected %s")
  :format(tostring(pages[1].scrolledTo), readingAt))

-- At the newest end: new conversations followed there.
scroll.scrollY = scroll.scrollHeight - scroll.height
pages[1].scrolledTo = nil
History.addLine({ role = "npc", speaker = "NPC 8", text = "Line 8." }, true)
Reader.dialogueChanged()
settle()
assert(pages[1].scrolledTo == math.maxinteger, "at the bottom: follows the new ones")

-- A game message during the dialogue going on (a panel of its own, added after it): the dialogue stays at the
-- newest end (the bottom), the message just above it.
local State = require("src/ui/reader_state")
require("src/game/capture").inConversation = function() return true end
local going = History.currentConversation()
local message = History.addLine({ role = "narration", source = "message", speaker = "", text = "You feel tired." },
  false, true)
Reader.dialogueChanged()
settle()
local panels = State.flows.dialogue.panels
assert(panels[#panels].conversation == going, "the dialogue going on last")
assert(panels[#panels - 1].conversation == message, "the game message before it")
print("ok")
