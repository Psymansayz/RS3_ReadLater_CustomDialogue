-- The Books page keeps its scroll as its dropdown is made again (a book opened, a page read, the tab moved to its
-- own panel and back). PrettyUI lays a page's own controls out again as one is placed, which sets the page's content
-- height to theirs (only the dropdown's) and so cuts its scroll to the top: the book's own height must come after.
local F = require("tests/reader_fixture")({ scrollMoves = true })
local windows, pages, checkboxes = F.windows, F.pages, F.checkboxes
local History, Reader = F.History, F.Reader
local LAYOUT_HEIGHT = 50 -- (the page's own controls' height: the dropdown)
-- A page (or panel) laying out as PrettyUI's: its content height kept, and its own controls' layout setting it to
-- theirs, its scroll cut to fit.
local function asPrettyUI(owner)
    owner.SetContentHeight = function(self, height) self.contentHeight = height end
    local refresh = owner.RefreshLayout
    owner.RefreshLayout = function(self, ...)
        self.contentHeight = LAYOUT_HEIGHT
        self._scroll.scrollY = 0
        return refresh(self, ...)
    end
end
for _, page in ipairs(pages) do asPrettyUI(page) end
-- (the windows and panels too: a panel is made on a window stand-in)
local window = F.PrettyUI.Window.new
F.PrettyUI.Window.new = function(...)
    local made = window(...)
    asPrettyUI(made)
    return made
end
F.init()
local State = require("src/ui/reader_state")
local BooksTab = require("src/ui/books_tab")
local function frames(n) for _ = 1, n do Reader.tick(0.5) end end
local function bookHeight()
    local flow = State.flows.books
    return flow.top + flow.y + flow.bottom
end

local paragraphs = {}
for i = 1, 40 do paragraphs[i] = { text = "A long paragraph of the atlas, number " .. i .. "." } end
local key = select(2, History.setBookPage("Atlas", 1, paragraphs, true))
Reader.show()
frames(1)
for index, tabKey in ipairs(State.tabKeys) do
    if tabKey == "books" then tabsMade[#tabsMade].onChange(nil, index) end
end
Reader.bookChanged(key)
frames(3)
local page = BooksTab.page
assert(page.contentHeight == bookHeight() and page.contentHeight > LAYOUT_HEIGHT,
    "the book's height, not the dropdown's: " .. tostring(page.contentHeight))

-- A page of the book shown read: its label changes ("(incomplete)" goes), the dropdown is made again, and the book
-- stays where it's scrolled to.
page._scroll.scrollY = 240
local combo = BooksTab.combo
History.setBookPage("Atlas", 2, { { text = "The last page." } }, false)
Reader.bookChanged(key)
frames(2)
assert(BooksTab.combo ~= combo, "the dropdown made again")
assert(page.contentHeight == bookHeight(), "still the book's height: " .. tostring(page.contentHeight))
assert(page._scroll.scrollY == 240, "still where it was scrolled to: " .. tostring(page._scroll.scrollY))

-- Moved to a panel of its own: the panel laid out as PrettyUI's too, the book there at its place, with its height.
local function live(title)
    for i = #windows, 1, -1 do if windows[i].title == title and not windows[i].destroyed then return windows[i] end end
end
local function checkbox(value)
    for i = #checkboxes, 1, -1 do
        for _, item in ipairs(checkboxes[i].items) do if item.value == value then return checkboxes[i] end end
    end
end
local box = checkbox("separateBooks")
box.options.onChange(box, nil, "separateBooks", true)
for _ = 1, 10 do Reader.tick(0.05) end
local panel = live("Books")
assert(panel ~= nil, "the Books panel")
assert(panel.contentHeight == bookHeight() and panel.contentHeight > LAYOUT_HEIGHT,
    "the panel's height the book's: " .. tostring(panel.contentHeight))
assert(panel._scroll.scrollY == 240, "the panel at the book's place: " .. tostring(panel._scroll.scrollY))
-- And back.
panel._scroll.scrollY = 300
box = checkbox("separateBooks")
box.options.onChange(box, nil, "separateBooks", false)
for _ = 1, 10 do Reader.tick(0.05) end
for index, tabKey in ipairs(State.tabKeys) do
    if tabKey == "books" then tabsMade[#tabsMade].onChange(nil, index) end
end
frames(3)
page = BooksTab.page
assert(page.contentHeight == bookHeight(), "the tab's height the book's: " .. tostring(page.contentHeight))
assert(page._scroll.scrollY == 300, "the book where the panel left it: " .. tostring(page._scroll.scrollY))
print("ok")
