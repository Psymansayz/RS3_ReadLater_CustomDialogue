-- Draws artwork taller than it really is without stretching its edges. The artwork is split into three bands: its top
-- half at the top, its bottom half at the bottom, and a few middle rows stretched to fill the gap between them. It is
-- used for the custom dialogue box's title bar and Native +'s option buttons when their text takes more lines.

local BandedSprite = {}

local MIDDLE_ROWS = 2 -- The number of middle rows that get stretched.
local BANDS = { "top", "middle", "bottom" }

-- Makes the three bands, each holding a full-size copy of the artwork's pieces laid side by side across the parent.
-- A piece's fields: spriteID, flipped (mirrored left to right) and tiling (repeated across its width, not
-- stretched); x and width, in pixels, with xAnchor and widthAnchor (optional shares of the parent's width added to
-- them, 0 when left out).
function BandedSprite.new(prettyui, parent, pieces, artHeight)
    local banded = { pieces = pieces, artHeight = artHeight }
    for _, name in ipairs(BANDS) do
        local layer = prettyui.NewComponent(ui.Layer, parent)
        layer.clickthrough = true
        local band = { layer = layer, sprites = {} }
        for index, piece in ipairs(pieces) do
            local sprite = prettyui.NewComponent(ui.Sprite, layer)
            -- If the game has no sprite for this piece, leave the sprite unset.
            if piece.spriteID ~= nil then sprite.spriteID = piece.spriteID end
            sprite.isFlippedHorizontally = piece.flipped == true
            -- Tiling would repeat the middle band's rows, so its copies are stretched instead.
            sprite.isTiling = piece.tiling == true and name ~= "middle"
            sprite.clickthrough = true
            band.sprites[index] = sprite
        end
        banded[name] = band
    end
    return banded
end

-- Lays the bands out down the parent to fill the given height.
function BandedSprite.place(banded, height)
    local artHeight = banded.artHeight
    local edge = artHeight / 2
    local middle = math.max(0, height - edge * 2)
    local middleSpriteHeight = math.max(artHeight, math.floor(middle * artHeight / MIDDLE_ROWS))
    -- Each band is a layer that clips a full copy of the artwork, and spriteY slides the copy up so the wanted rows
    -- show. The middle band's copy is scaled up until MIDDLE_ROWS of its rows fill the band, then centred on it.
    local layout = {
        top = { y = 0, height = edge, spriteY = 0, spriteHeight = artHeight },
        middle = { y = edge, height = middle, spriteY = -math.floor((middleSpriteHeight - middle) / 2),
            spriteHeight = middleSpriteHeight },
        bottom = { y = height - edge, height = edge, spriteY = -edge, spriteHeight = artHeight },
    }
    for _, name in ipairs(BANDS) do
        local band, bandLayout = banded[name], layout[name]
        band.layer.hidden = bandLayout.height <= 0
        band.layer:SetPos(0, bandLayout.y)
        band.layer:SetSize(0, math.max(1, bandLayout.height), 1.0)
        for index, piece in ipairs(banded.pieces) do
            local sprite = band.sprites[index]
            sprite:SetPos(piece.x, bandLayout.spriteY, piece.xAnchor or 0)
            sprite:SetSize(piece.width, bandLayout.spriteHeight, piece.widthAnchor or 0)
        end
    end
end

-- Changes the pieces' sprites in every band, writing only those that differ.
function BandedSprite.setSprites(banded, spriteIDs)
    for _, name in ipairs(BANDS) do
        for index, sprite in ipairs(banded[name].sprites) do
            local spriteID = spriteIDs[index]
            -- If the game has no sprite for this piece, keep the one it has.
            if spriteID ~= nil and sprite.spriteID ~= spriteID then sprite.spriteID = spriteID end
        end
    end
end

return BandedSprite
