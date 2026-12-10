-- Turns the game's label text into plain text for storage, and escapes plain text so it can be displayed.

local TextClean = {}

-- Matches a non-breaking space in either its UTF-8 or its Latin-1 form.
local NBSP = "\194?\160"

-- The formatting tags that are safe to keep in text a player may have written: they only change how words look.
local SAFE_TAGS = { col = true, u = true, str = true, shad = true }

-- While text is cleaned, four control characters stand in for brackets, so a bracket that is meant as text can't be
-- taken for part of a tag. \4 is a literal "<" (the game's <lt>) and \5 a literal ">" (the game's <gt>). \6 and \7
-- are the "<" and ">" of a tag that is being kept, while the other tags and stray brackets are dealt with.

-- Tidies spaces and line breaks so the text can rewrap, and keeps all tags, only the safe ones, or none. It leaves
-- literal brackets as \4 and \5 (see above) for its caller to turn into what it needs.
local function clean(text, tagsKept)
    -- Drops any stand-in characters the text already has, then turns line breaks into spaces and the game's
    -- escaped brackets into their stand-ins.
    text = text:gsub("[\4-\7]", ""):gsub(NBSP, " "):gsub("<[bB][rR] */?>", " ")
        :gsub("<[lL][tT]>", "\4"):gsub("<[gG][tT]>", "\5")
    if tagsKept == "safe" then
        -- Safe tags are set aside in \6 and \7 while every other tag is removed.
        text = text:gsub("<([^<>]*)>", function(tag)
            -- Keeps a tag only if it is a safe one, with at most a colour for its value.
            local name, value = tag:match("^/?(%a+)=?(%x*)$")
            local safe = name ~= nil and SAFE_TAGS[name:lower()] and (value == "" or #value == 6)
            return safe and "\6" .. tag .. "\7" or ""
        end)
        -- Any bracket left is a stray one, which becomes a literal bracket, and then the kept tags get theirs back.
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
    -- If the game gives no text, use an empty string.
    if type(text) ~= "string" then return "" end
    -- Plain text is never drawn as markup, so the literal brackets (\4 and \5) become real ones.
    return (clean(text, "none"):gsub("\4", "<"):gsub("\5", ">"))
end

-- Returns the text with all of its tags kept ("all") or only the safe ones ("safe"). It returns nil when no tag
-- remains, since the plain text is then all there is to draw and no markup needs storing.
local function keepTags(text, tagsKept)
    -- If the game gives no text, there is no markup.
    if type(text) ~= "string" then return nil end
    text = clean(text, tagsKept)
    if not text:find("<[^>]+>") then return nil end
    -- Markup is drawn with its tags, so the literal brackets (\4 and \5) go back to the game's escaped form.
    return (text:gsub("\4", "<lt>"):gsub("\5", "<gt>"))
end

-- Returns the text with the game's formatting tags kept so it can be drawn the same way.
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
