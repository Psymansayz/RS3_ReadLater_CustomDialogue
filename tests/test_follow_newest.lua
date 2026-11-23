-- Following the newest end of the Dialogue tab as lines come in: the scroll set in the same frame as the content
-- grows, so no frame shows the taller content at the old scroll position (the scrollbar jumping up and back).
local F = require("tests/reader_fixture")()
local pages, Settings, History, Reader = F.pages, F.Settings, F.History, F.Reader
Settings.values.newestOnTop = false
for i = 1, 6 do History.addLine({ role = "npc", speaker = "NPC", text = "Line " .. i .. "." }, false) end
F.init()
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end

-- The Dialogue page's scroll area as PrettyUI's: a content height given at once, the position kept within it.
local page = pages[1]
local scroll = page._scroll
scroll.height = 60
local function maxScroll() return math.max(0, scroll.scrollHeight - scroll.height) end
page.SetContentHeight = function(_, height)
  scroll.scrollHeight = math.max(height, scroll.height)
  scroll.scrollY = math.min(scroll.scrollY, maxScroll())
end
page.SetScrollPosition = function(_, y) scroll.scrollY = math.max(0, math.min(math.floor(y), maxScroll())) end
Reader.dialogueChanged()
for _ = 1, 4 do Reader.tick(0.2) end
assert(scroll.scrollHeight > scroll.height, "taller than the view: " .. scroll.scrollHeight)
assert(scroll.scrollY == maxScroll(), "at the bottom to start")

-- Each new line: every frame after it at the bottom, the frame it's drawn in included.
for n = 1, 3 do
  local heightWas = scroll.scrollHeight
  History.addLine({ role = "npc", speaker = "NPC", text = "More " .. n .. "." }, false)
  Reader.dialogueChanged()
  for frame = 1, 4 do
    Reader.tick(0.2)
    assert(scroll.scrollY == maxScroll(),
      ("line %d, frame %d: scrolled to %d of %d"):format(n, frame, scroll.scrollY, maxScroll()))
  end
  assert(scroll.scrollHeight > heightWas, "the content grew")
end

-- Scrolled up to read: left where it is as lines come in.
scroll.scrollY = 10
History.addLine({ role = "npc", speaker = "NPC", text = "Later." }, false)
Reader.dialogueChanged()
for _ = 1, 4 do Reader.tick(0.2) end
assert(scroll.scrollY == 10, "left where it was read: " .. scroll.scrollY)
print("ok")
