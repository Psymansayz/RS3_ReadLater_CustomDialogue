-- Turns game label text into plain text for storage, and escapes plain text for display.

local TextClean = {}

local NBSP_UTF8 = "\194\160"
local NBSP_LATIN1 = "\160"

local function isUtf8(text)
    return utf8 ~= nil and utf8.len(text) ~= nil
end

-- Tags removed (<br> becomes a space, so text rewraps), non-breaking spaces and line breaks
-- turned into spaces, runs of spaces collapsed, ends trimmed.
function TextClean.plain(text)
    if type(text) ~= "string" then return "" end
    text = text:gsub(NBSP_UTF8, " ")
    if not isUtf8(text) then text = text:gsub(NBSP_LATIN1, " ") end
    text = text:gsub("<[bB][rR] */?>", " ")
    -- The game writes < and > as <lt> and <gt>: kept as characters, every other tag dropped.
    text = text:gsub("<[lL][tT]>", "\4"):gsub("<[gG][tT]>", "\5")
    text = text:gsub("<[^>]*>", "")
    text = text:gsub("\4", "<"):gsub("\5", ">")
    -- Not %s: on some locales it also matches byte 160, which is part of UTF-8 letters such as "à".
    text = text:gsub("[ \t\r\n]+", " ")
    return (text:gsub("^ ", ""):gsub(" $", ""))
end

-- The game's own colouring, kept: text cleaned as by plain, but with its <col=rrggbb> and </col>
-- tags, and anything else that would start a tag escaped. nil if the text isn't coloured.
function TextClean.markup(text)
    if type(text) ~= "string" or not text:lower():find("<col=", 1, true) then return nil end
    text = text:gsub(NBSP_UTF8, " ")
    if not isUtf8(text) then text = text:gsub(NBSP_LATIN1, " ") end
    text = text:gsub("<[bB][rR] */?>", " ")
    -- Colour tags and the <lt>/<gt> escapes out of the way (control characters), every other tag
    -- dropped, then back.
    text = text:gsub("<[cC][oO][lL]=(%x%x%x%x%x%x)>", "\1%1\2")
    text = text:gsub("</[cC][oO][lL]>", "\3")
    text = text:gsub("<[lL][tT]>", "\4"):gsub("<[gG][tT]>", "\5")
    text = text:gsub("<[^>]*>", "")
    text = text:gsub("\1(%x+)\2", "<col=%1>"):gsub("\3", "</col>")
    text = text:gsub("\4", "<lt>"):gsub("\5", "<gt>")
    text = text:gsub("[ \t\r\n]+", " ")
    return (text:gsub("^ ", ""):gsub(" $", ""))
end

-- Text that message and item boxes show before (or instead of) what actually happened, which is
-- not worth keeping.
TextClean.BOX_FILLER = {
    ["You have just been handed this item!"] = true,
}

-- Captured text has its tags stripped, but a lone "<" would still start a tag when drawn.
function TextClean.escape(text)
    return (text:gsub("<", "<lt>"))
end

return TextClean
