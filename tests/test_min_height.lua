-- "Show the current dialogue in its own window": shown with a dialogue box (or always), takes the
-- game's box and the option picking from the reader, and shows only the dialogue in progress.
local F = require("tests/reader_fixture")({ sampleLines = true })
local windows, pages, page, screen, PrettyUI, Settings = F.windows, F.pages, F.page, F.screen, F.PrettyUI, F.Settings
local Reader = F.Reader
F.init()

-- Never shrunk to no contents: at least 1 below the header (title bar, tab row) and above the border.
local real = require("src/ui/window_style")
local function live(match)
    for i = #windows, 1, -1 do if not windows[i].destroyed and match(windows[i]) then return windows[i] end end
end
Settings.values.window = { x = 80, y = 80, width = 440, height = 10 } -- saved smaller than it can be
Reader.show()
Reader.tick(0.5)
local reader = live(function(w) return w.title == "Read Later" end)
assert(reader.options.minHeight == 32 + 4 + 42 + 8 + 30, "reader: title, tabs, border and 1: " .. reader.options.minHeight)
assert(reader.root.height == reader.options.minHeight, "a saved smaller size is pulled up to it (by PrettyUI)")
Settings.values.separateDialogue = true
Reader.rebuild()
Reader.tick(0.5)
local own = live(function(w) return w.nis and w.options.minHeight == 70 end)
assert(own ~= nil, "a separate panel: the shared minimum, 70")
-- PrettyUI lays a window's overlays out again when a page's scroll is refreshed (SetScrollPosition): resizing the
-- reader refreshes its pages' scrolls, and that layout must not start the resize's handling over again (it once
-- recursed until the game stopped it, leaving PrettyUI's resize stuck over the screen).
local State = require("src/ui/reader_state")
reader = live(function(w) return w.title == "Read Later" end)
local refresh, calls = State.refreshScroll, 0
State.refreshScroll = function(page)
  calls = calls + 1
  assert(calls < 50, "refreshing the scroll laid the reader out again and again")
  refresh(page)
  reader:_SyncOverlays(false)
end
reader:SetSize(reader.root.width + 60, reader.root.height + 40)
assert(calls > 0 and calls <= #State.tabKeys, "each page refreshed once: " .. calls)
State.refreshScroll = refresh
print("ok")
