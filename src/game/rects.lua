-- Rectangles ({ x, y, width, height }, absolute interface units) and keyed sets of them, compared and copied:
-- shared by the game's buttons laid under the reader (option_buttons.lua) and the clicks let through to them
-- (pass_through.lua), which each redo their work only when the rectangles change; and whether a component is as big
-- as the screen (capture.lua, option_buttons.lua).

local Rects = {}

function Rects.same(a, b)
    return a.x == b.x and a.y == b.y and a.width == b.width and a.height == b.height
end

-- Whether a component is (nearly) as big as the screen (the game area), within SCREEN_FRACTION of it both ways.
local SCREEN_FRACTION = 0.9
function Rects.isScreenSized(control, screen)
    return control.width >= screen.width * SCREEN_FRACTION and control.height >= screen.height * SCREEN_FRACTION
end

function Rects.copyOne(rect)
    return { x = rect.x, y = rect.y, width = rect.width, height = rect.height }
end

-- A copy of a keyed set of rectangles (callers may reuse theirs), with its count, to compare with later.
function Rects.copy(rects)
    local copy, count = {}, 0
    for key, rect in pairs(rects) do
        copy[key] = Rects.copyOne(rect)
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

-- The rectangle round every one of a keyed set (at least one), as { x, y, width, height }.
function Rects.bounds(rects)
    local left, top, right, bottom = math.huge, math.huge, -math.huge, -math.huge
    for _, rect in pairs(rects) do
        left, top = math.min(left, rect.x), math.min(top, rect.y)
        right, bottom = math.max(right, rect.x + rect.width), math.max(bottom, rect.y + rect.height)
    end
    return { x = left, y = top, width = right - left, height = bottom - top }
end

return Rects
