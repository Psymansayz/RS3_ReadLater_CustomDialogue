-- Game label text to plain text for storage, and plain text escaped for display.

local TextClean = {}

-- Non-breaking spaces: the player's name comes with the UTF-8 pair, other text with the single Latin-1 byte (one
-- pattern for both: the pair's first byte optional).
local NBSP = "\194?\160"

-- The cleaning plain and markup share: non-breaking spaces and line breaks made spaces (<br> too, so the
-- text can rewrap), every tag dropped, runs of spaces collapsed and ends trimmed. The game's <lt> and <gt>
-- escapes are left as the bytes 4 and 5, and with keepColour its colour tags as 1 rrggbb 2 and 3.
local function clean(text, keepColour)
    text = text:gsub(NBSP, " ")
    text = text:gsub("<[bB][rR] */?>", " ")
    if keepColour then
        text = text:gsub("<[cC][oO][lL]=(%x%x%x%x%x%x)>", "\1%1\2")
        text = text:gsub("</[cC][oO][lL]>", "\3")
    end
    text = text:gsub("<[lL][tT]>", "\4"):gsub("<[gG][tT]>", "\5")
    text = text:gsub("<[^>]*>", "")
    -- On some locales %s also matches Latin-1 letters, so the whitespace is spelt out.
    text = text:gsub("[ \t\r\n]+", " ")
    return (text:match("^ ?(.-) ?$")) -- (one space at most at each end, after the collapse)
end

-- Tags removed, the game's <lt> and <gt> escapes made < and >.
function TextClean.plain(text)
    if type(text) ~= "string" then return "" end
    return (clean(text, false):gsub("\4", "<"):gsub("\5", ">"))
end

-- As plain, but keeping the game's <col=rrggbb> and </col> colour tags (and its <lt>/<gt> escapes), every
-- other tag dropped. nil if the text has no colour.
function TextClean.markup(text)
    if type(text) ~= "string" or not text:find("<[cC][oO][lL]=") then return nil end
    text = clean(text, true)
    text = text:gsub("\1(%x+)\2", "<col=%1>"):gsub("\3", "</col>")
    return (text:gsub("\4", "<lt>"):gsub("\5", "<gt>"))
end

-- Plain text made safe to draw: a lone "<" would start a tag.
function TextClean.escape(text)
    return (text:gsub("<", "<lt>"))
end

return TextClean
