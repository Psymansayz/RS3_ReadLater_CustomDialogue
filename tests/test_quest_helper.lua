-- Quest Helper's highlights read from the game's options box (src/game/quest_helper.lua): a filled rectangle in its
-- own dynamic category (224), in an option text's parent at that text's place, as its source draws them.
local interfaces = {}
local function component(fields)
    fields.children = fields.children or {}
    fields.IterateDynamicComponents = function(self, fn)
        for _, child in ipairs(self.children) do if fn(child) then break end end
    end
    return fields
end
ui = { Interfaces = {} }
function ui.Interfaces:GetComponent(interfaceID, staticID)
    return interfaces[interfaceID] and interfaces[interfaceID][staticID] or nil
end
id = { Interface = { CHOICE_V2 = 1188 }, Component = {} }
for index = 1, 5 do id.Component["CHOICE_V2__OPTION_TEXT_" .. index] = (1188 << 16) | (1 + index * 5) end
-- (the interface's parts read through it, as the game's are)
function ui.Interfaces:GetInterface(i)
    return { GetComponent = function(_, s) return ui.Interfaces:GetComponent(i, s) end }
end
local QuestHelper = require("src/game/quest_helper")
local ids = { 6, 11, 16, 21, 26 } -- (its option texts' static ids, as capture gives them)

-- Three options in one container (each text's parent), 27 apart.
local container = component({ interfaceID = 1188, staticID = 1 })
local box = {}
for index = 1, 3 do
    box[1 + index * 5] = component({ parent = container, x = 10, y = (index - 1) * 27, visibleGlobal = true })
end
interfaces[1188] = box
assert(QuestHelper.highlights(1188, ids) == nil, "nothing highlighted")
-- Quest Helper highlights option 2: its rectangle at option 2's text.
local mark = component({ categoryID = 224, x = 10, y = 27, rgba = 0xFFD70080, hidden = false })
container.children[1] = mark
local found = QuestHelper.highlights(1188, ids)
assert(found ~= nil and found[2] == 0xFFD70080 and found[1] == nil and found[3] == nil, "option 2, in its colour")
-- Its pulse: the colour read as it is now.
mark.rgba = 0xFFD70040
assert(QuestHelper.highlights(1188, ids)[2] == 0xFFD70040, "its colour as it pulses")
-- Not Quest Helper's: another category, or somewhere no option text is.
mark.categoryID = 7
assert(QuestHelper.highlights(1188, ids) == nil, "another category: not its highlight")
mark.categoryID, mark.y = 224, 13
assert(QuestHelper.highlights(1188, ids) == nil, "not at an option's text: not a highlight")
-- Hidden, or its option's text hidden: not shown.
mark.y, mark.hidden = 27, true
assert(QuestHelper.highlights(1188, ids) == nil, "hidden")
mark.hidden = false
box[11].visibleGlobal = false
assert(QuestHelper.highlights(1188, ids) == nil, "its option hidden")
box[11].visibleGlobal = true
-- A box whose option texts aren't known, or none: nothing.
assert(QuestHelper.highlights(580, nil) == nil and QuestHelper.highlights(nil) == nil, "a box whose option texts aren't known, or none")
-- A component that can't be read (the game's, mid-change): counted as not highlighted, the others still read.
box[6].IterateDynamicComponents = nil
box[6].parent = { interfaceID = 1188, staticID = 2, IterateDynamicComponents = function() error("gone") end }
assert(QuestHelper.highlights(1188, ids)[2] == 0xFFD70040, "one unreadable: the rest still read")
-- The options sharing a parent: that parent searched once for all of them.
local searches, iterate = 0, container.IterateDynamicComponents
container.IterateDynamicComponents = function(self, fn)
    searches = searches + 1
    return iterate(self, fn)
end
QuestHelper.highlights(1188, ids)
assert(searches == 1, "one search for the options sharing a parent")
-- The highlight found, its colour read again as it pulses; a highlight that can't be read gives none.
local _, highlights = QuestHelper.highlights(1188, ids)
mark.rgba = 0xFFD70020
assert(QuestHelper.colourOf(highlights[2]) == 0xFFD70020, "its colour now")
assert(QuestHelper.colourOf(setmetatable({}, { __index = function() error("gone") end })) == nil, "gone: none")
print("ok")
