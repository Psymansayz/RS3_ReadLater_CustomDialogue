-- Turns the game's label text into plain text for storage, and escapes plain text so it can be displayed.

local TextClean = {}

-- Matches a non-breaking space in either its UTF-8 or its Latin-1 form.
local NBSP = "\194?\160"

-- The formatting tags that are safe to keep in text a player may have written: they only change how words look.
local SAFE_TAGS = { col = true, u = true, str = true, shad = true }

-- Whether a tag is one of the safe ones, with at most a colour for its value.
local function isSafeTag(tag)
    local name, value = tag:match("^/?(%a+)=?(%x*)$")
    return name ~= nil and SAFE_TAGS[name:lower()] and (value == "" or #value == 6)
end

-- Tidies spaces and line breaks so the text can rewrap, and keeps all tags, only the safe ones, or none.
local function clean(text, tagsKept)
    text = text:gsub("[\4-\7]", "")
    text = text:gsub(NBSP, " ")
    text = text:gsub("<[bB][rR] */?>", " ")
    text = text:gsub("<[lL][tT]>", "\4"):gsub("<[gG][tT]>", "\5")
    if tagsKept == "safe" then
        -- Safe tags are set aside while every other tag and stray bracket is removed or escaped.
        text = text:gsub("<([^<>]*)>", function(tag) return isSafeTag(tag) and "\6" .. tag .. "\7" or "" end)
        text = text:gsub("<", "\4"):gsub(">", "\5"):gsub("\6", "<"):gsub("\7", ">")
    elseif tagsKept ~= "all" then
        text = text:gsub("<[^>]*>", "")
    end
    -- On some locales %s also matches Latin-1 letters, so the whitespace is spelt out.
    text = text:gsub("[ \t\r\n]+", " ")
    return (text:match("^ ?(.-) ?$"))
end

-- Returns the text with all tags removed.
function TextClean.plain(text)
    if type(text) ~= "string" then return "" end
    return (clean(text, "none"):gsub("\4", "<"):gsub("\5", ">"))
end

local function keepTags(text, tagsKept)
    if type(text) ~= "string" then return nil end
    text = clean(text, tagsKept)
    if not text:find("<[^>]+>") then return nil end
    return (text:gsub("\4", "<lt>"):gsub("\5", "<gt>"))
end

-- Returns the text with the game's formatting tags kept so it can be drawn the same way, or nil if it has none.
function TextClean.markup(text)
    return keepTags(text, "all")
end

-- Like markup, but for text a player may have written, so only tags that change how words look are kept.
function TextClean.safeMarkup(text)
    return keepTags(text, "safe")
end

-- Makes plain text safe to draw, since a lone "<" would start a tag.
function TextClean.escape(text)
    return (text:gsub("<", "<lt>"))
end

return TextClean
