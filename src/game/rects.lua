-- Helpers for rectangles and keyed sets of them.

local Rects = {}

-- Whether two rectangles, or components, have the same place and size.
function Rects.same(a, b)
    return a.x == b.x and a.y == b.y and a.width == b.width and a.height == b.height
end

-- The fraction of the screen's width and height a component must reach to count as screen-sized.
local SCREEN_FRACTION = 0.9

-- Whether a component covers nearly the whole screen. screen is the game area's component.
function Rects.isScreenSized(component, screen)
    return component.width >= screen.width * SCREEN_FRACTION and component.height >= screen.height * SCREEN_FRACTION
end

-- A plain copy of a rectangle's, or a component's, place and size.
function Rects.copyOne(rect)
    return { x = rect.x, y = rect.y, width = rect.width, height = rect.height }
end

-- A copy of a set of rectangles with its count, kept to compare against later.
function Rects.copySet(rects)
    local copy, count = {}, 0
    for key, rect in pairs(rects) do
        copy[key] = Rects.copyOne(rect)
        count = count + 1
    end
    copy.count = count
    return copy
end

-- Whether a set of rectangles matches a copy kept earlier.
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

-- The smallest rectangle that contains every rectangle in a set.
function Rects.bounds(rects)
    local left, top, right, bottom = math.huge, math.huge, -math.huge, -math.huge
    for _, rect in pairs(rects) do
        left, top = math.min(left, rect.x), math.min(top, rect.y)
        right, bottom = math.max(right, rect.x + rect.width), math.max(bottom, rect.y + rect.height)
    end
    return { x = left, y = top, width = right - left, height = bottom - top }
end

return Rects
