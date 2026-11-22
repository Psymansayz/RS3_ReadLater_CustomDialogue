-- Searching the reader's pages: text as it's matched, matches shown in the search colour, and each entry's
-- searchable text kept while searches go on.

local History = require("src/data/history")
local Settings = require("src/data/settings")
local TextClean = require("src/data/text_clean")
local Later = require("src/later")

local SearchText = {}

-- Text as it's matched (plain, lower case).
function SearchText.plain(text)
    return TextClean.plain(text or ""):lower()
end

-- Search matches in text ready to show (escaped, or the game's markup) in the search colour, ignoring
-- case. Tags are stepped over (<lt> and <gt> are a character each); the game's colour a match cuts
-- through is left out of the match and put back after it. query: lower case, as SearchText.plain makes it.
function SearchText.highlight(text, query)
    if query == nil or query == "" then return text end
    -- (no tags, and the query not in it: nothing to do)
    if not text:find("<", 1, true) and not text:lower():find(query, 1, true) then return text end
    local shown, starts, ends = {}, {}, {}
    local i = 1
    while i <= #text do
        local close = text:sub(i, i) == "<" and text:find(">", i, true) or nil
        if close ~= nil then
            local tag = text:sub(i + 1, close - 1):lower()
            if tag == "lt" or tag == "gt" then
                local at = #shown + 1
                shown[at], starts[at], ends[at] = tag == "lt" and "<" or ">", i, close
            end
            i = close + 1
        else
            local at = #shown + 1
            shown[at], starts[at], ends[at] = text:sub(i, i):lower(), i, i
            i = i + 1
        end
    end
    local plain = table.concat(shown)
    local colour = ("<col=%06x>"):format(Settings.values.searchColour >> 8)
    local out, copied, from = {}, 0, 1
    local current = nil -- the colour the text is in where the last match ended (carried forward, match by match)
    while true do
        local first, last = plain:find(query, from, true)
        if first == nil then break end
        local a, b = starts[first], ends[last]
        out[#out + 1] = text:sub(copied + 1, a - 1)
        out[#out + 1] = colour .. text:sub(a, b):gsub("</?[cC][oO][lL]=?%x*>", "") .. "</col>"
        -- The colour the text was in where the match ends, back on.
        for closing, hex in text:sub(copied + 1, b):gmatch("<(/?)[cC][oO][lL]=?(%x*)>") do
            current = closing == "" and hex or nil
        end
        if current ~= nil then out[#out + 1] = "<col=" .. current .. ">" end
        copied, from = b, last + 1
    end
    if copied == 0 then return text end
    out[#out + 1] = text:sub(copied + 1)
    return table.concat(out)
end

-- Each conversation's or book's searchable text, lower-cased once rather than on every render of every search:
-- entry -> { revision, text }, its parts joined by line breaks (a search can't match across two). Made on its first
-- search, made again when the entry changes (History.revision), and all dropped after SEARCH_CACHE_IDLE seconds
-- without a search (Later), so it takes no memory while nobody searches.
local SEARCH_CACHE_IDLE = 300
local searchCache = setmetatable({}, { __mode = "k" })
local function dropSearchCache() searchCache = setmetatable({}, { __mode = "k" }) end

-- Whether the entry's searchable text holds query (lower case). parts(entry): a list of its texts.
function SearchText.entryMatches(entry, query, parts)
    local revision = History.revision(entry)
    local cached = searchCache[entry]
    if cached == nil or cached.revision ~= revision then
        cached = { revision = revision, text = table.concat(parts(entry), "\n"):lower() }
        searchCache[entry] = cached
    end
    Later.run("search cache", SEARCH_CACHE_IDLE, dropSearchCache)
    return cached.text:find(query, 1, true) ~= nil
end

return SearchText
