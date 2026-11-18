-- Rectangles ({ x, y, width, height }, absolute interface units) and keyed sets of them, compared and copied:
-- shared by the game's buttons laid under the reader (option_buttons.lua) and the clicks let through to them
-- (pass_through.lua), which each redo their work only when the rectangles change.

local Rects = {}

function Rects.same(a, b)
    return a.x == b.x and a.y == b.y and a.width == b.width and a.height == b.height
end

-- A copy of a keyed set of rectangles (callers may reuse theirs), with its count, to compare with later.
function Rects.copy(rects)
    local copy, count = {}, 0
    for key, rect in pairs(rects) do
        copy[key] = { x = rect.x, y = rect.y, width = rect.width, height = rect.height }
        count = count + 1
    end
    copy.count = count
    return copy
end

-- Whether rects holds the same rectangles under the same keys as kept (a Rects.copy, or nil).
function Rects.sameSet(rects, kept)
    if kept == nil then return false end
    local count = 0
    for key, rect in pairs(rects) do
        local was = kept[key]
        if was == nil or not Rects.same(rect, was) then return false end
        count = count + 1
    end
    return count == kept.count
end

return Rects
