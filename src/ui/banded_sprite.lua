-- Artwork drawn taller than it is without stretching its edges: in three bands, each keeping the artwork's edges as
-- thick as they are: its top half (its top edge) at the top, its bottom half (its bottom edge) at the bottom, and
-- between them a few of its middle rows stretched to fill. Each band is a layer showing part of full-size copies of
-- the artwork's pieces (a layer clips what's inside it). Used for the current dialogue window's title bar and Native
-- +'s option buttons, both taller than their artwork when their text takes more lines.

local BandedSprite = {}

local MIDDLE_ROWS = 2 -- how many of the artwork's middle rows the middle band stretches
local BANDS = { "top", "middle", "bottom" }

-- The artwork's pieces side by side across parent, each { spriteID, flipped, tiling, x, xAnchor, width, widthAnchor }
-- (placed as SetPos and SetSize place them across their band, which is as wide as parent), artHeight high.
-- Returns { pieces, artHeight, top, middle, bottom }, each band { layer, sprites }.
function BandedSprite.new(prettyui, parent, pieces, artHeight)
    local banded = { pieces = pieces, artHeight = artHeight }
    for _, name in ipairs(BANDS) do
        local layer = prettyui.NewComponent(ui.Layer, parent)
        layer.clickthrough = true
        local band = { layer = layer, sprites = {} }
        for index, piece in ipairs(pieces) do
            local sprite = prettyui.NewComponent(ui.Sprite, layer)
            if piece.spriteID ~= nil then sprite.spriteID = piece.spriteID end
            sprite.isFlippedHorizontally = piece.flipped == true
            -- The middle band's copies of the tiled pieces are stretched (tiling would repeat their rows).
            sprite.isTiling = piece.tiling == true and name ~= "middle"
            sprite.clickthrough = true
            band.sprites[index] = sprite
        end
        banded[name] = band
    end
    return banded
end

-- Laid down its parent from the top, height high.
function BandedSprite.place(banded, height)
    local art = banded.artHeight
    local edge = art / 2
    local middle = math.max(0, height - edge * 2)
    local middleSprite = math.max(art, math.floor(middle * art / MIDDLE_ROWS))
    local layout = {
        top = { y = 0, height = edge, spriteY = 0, spriteHeight = art },
        middle = { y = edge, height = middle, spriteY = -math.floor((middleSprite - middle) / 2),
            spriteHeight = middleSprite },
        bottom = { y = height - edge, height = edge, spriteY = -edge, spriteHeight = art },
    }
    for _, name in ipairs(BANDS) do
        local band, at = banded[name], layout[name]
        band.layer.hidden = at.height <= 0
        band.layer:SetPos(0, at.y)
        band.layer:SetSize(0, math.max(1, at.height), 1.0)
        for index, piece in ipairs(banded.pieces) do
            local sprite = band.sprites[index]
            sprite:SetPos(piece.x, at.spriteY, piece.xAnchor or 0)
            sprite:SetSize(piece.width, at.spriteHeight, piece.widthAnchor or 0)
        end
    end
end

-- Each piece's sprite changed (spriteIDs: piece index -> sprite id, nil to leave it), in every band; only those that
-- differ are written.
function BandedSprite.setSprites(banded, spriteIDs)
    for _, name in ipairs(BANDS) do
        for index, sprite in ipairs(banded[name].sprites) do
            local spriteID = spriteIDs[index]
            if spriteID ~= nil and sprite.spriteID ~= spriteID then sprite.spriteID = spriteID end
        end
    end
end

return BandedSprite
