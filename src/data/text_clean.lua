-- Game label text to plain text for storage, and plain text escaped for display.

local TextClean = {}

-- Non-breaking spaces: the player's name comes with the UTF-8 pair, other text with the single Latin-1 byte (one
-- pattern for both: the pair's first byte optional).
local NBSP = "\194?\160"

-- The cleaning plain and markup share: non-breaking spaces and line breaks made spaces (<br> too, so the
-- text can rewrap), runs of spaces collapsed and ends trimmed, and every other tag dropped unless keepTags. The
-- game's <lt> and <gt> escapes are left as the bytes 4 and 5.
local function clean(text, keepTags)
    text = text:gsub(NBSP, " ")
    text = text:gsub("<[bB][rR] */?>", " ")
    text = text:gsub("<[lL][tT]>", "\4"):gsub("<[gG][tT]>", "\5")
    if not keepTags then text = text:gsub("<[^>]*>", "") end
    -- On some locales %s also matches Latin-1 letters, so the whitespace is spelt out.
    text = text:gsub("[ \t\r\n]+", " ")
    return (text:match("^ ?(.-) ?$")) -- (one space at most at each end, after the collapse)
end

-- Tags removed, the game's <lt> and <gt> escapes made < and >.
function TextClean.plain(text)
    if type(text) ~= "string" then return "" end
    return (clean(text, false):gsub("\4", "<"):gsub("\5", ">"))
end

-- As plain, but keeping the game's formatting tags (colours, underlines, strikethroughs, shadows, icons: whatever
-- it drew the text with, so ours draws it the same) and its <lt>/<gt> escapes; only line breaks go, so the text can
-- rewrap. nil if the text has no such tags.
function TextClean.markup(text)
    if type(text) ~= "string" then return nil end
    local formatting = text:gsub("<[bB][rR] */?>", ""):gsub("<[lL][tT]>", ""):gsub("<[gG][tT]>", "")
    if not formatting:find("<[^>]+>") then return nil end
    text = clean(text, true)
    return (text:gsub("\4", "<lt>"):gsub("\5", "<gt>"))
end

-- Plain text made safe to draw: a lone "<" would start a tag.
function TextClean.escape(text)
    return (text:gsub("<", "<lt>"))
end

return TextClean
