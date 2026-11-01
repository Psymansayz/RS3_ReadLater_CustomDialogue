-- Game label text to plain text for storage, and plain text escaped for display.

local TextClean = {}

local NBSP_UTF8 = "\194\160"
local NBSP_LATIN1 = "\160"

local function isUtf8(text)
    return utf8 ~= nil and utf8.len(text) ~= nil
end

-- Tags removed (<br> becomes a space, so the text can rewrap), non-breaking spaces and line breaks made
-- spaces, runs of spaces collapsed, ends trimmed. The game's <lt> and <gt> escapes become < and >.
function TextClean.plain(text)
    if type(text) ~= "string" then return "" end
    text = text:gsub(NBSP_UTF8, " ")
    if not isUtf8(text) then text = text:gsub(NBSP_LATIN1, " ") end
    text = text:gsub("<[bB][rR] */?>", " ")
    text = text:gsub("<[lL][tT]>", "\4"):gsub("<[gG][tT]>", "\5")
    text = text:gsub("<[^>]*>", "")
    text = text:gsub("\4", "<"):gsub("\5", ">")
    -- Workaround: on some locales %s also matches byte 160, part of UTF-8 letters such as "à"; so the
    -- whitespace is spelt out.
    text = text:gsub("[ \t\r\n]+", " ")
    return (text:gsub("^ ", ""):gsub(" $", ""))
end

-- As plain, but keeping the game's <col=rrggbb> and </col> colour tags (and its <lt>/<gt> escapes), every
-- other tag dropped. nil if the text has no colour.
function TextClean.markup(text)
    if type(text) ~= "string" or not text:lower():find("<col=", 1, true) then return nil end
    text = text:gsub(NBSP_UTF8, " ")
    if not isUtf8(text) then text = text:gsub(NBSP_LATIN1, " ") end
    text = text:gsub("<[bB][rR] */?>", " ")
    -- (the tags kept are swapped for control characters while every other tag is dropped)
    text = text:gsub("<[cC][oO][lL]=(%x%x%x%x%x%x)>", "\1%1\2")
    text = text:gsub("</[cC][oO][lL]>", "\3")
    text = text:gsub("<[lL][tT]>", "\4"):gsub("<[gG][tT]>", "\5")
    text = text:gsub("<[^>]*>", "")
    text = text:gsub("\1(%x+)\2", "<col=%1>"):gsub("\3", "</col>")
    text = text:gsub("\4", "<lt>"):gsub("\5", "<gt>")
    text = text:gsub("[ \t\r\n]+", " ")
    return (text:gsub("^ ", ""):gsub(" $", ""))
end

-- Text message and item boxes show before (or instead of) what happened: not kept.
TextClean.BOX_FILLER = {
    ["You have just been handed this item!"] = true,
}

-- Plain text made safe to draw: a lone "<" would start a tag.
function TextClean.escape(text)
    return (text:gsub("<", "<lt>"))
end

return TextClean
