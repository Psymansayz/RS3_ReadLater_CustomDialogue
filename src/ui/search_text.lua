-- Text matching for the reader's search. It turns text into the form searches compare against, colours the
-- matches in the search colour, and keeps each entry's searchable text cached while the player is searching.

local History = require("src/data/history")
local Settings = require("src/data/settings")
local TextClean = require("src/data/text_clean")
local Later = require("src/later")

local SearchText = {}

-- Each entry's lower-cased searchable text, cached between searches and cleared 5 minutes after the last.
local SEARCH_CACHE_IDLE = 300
local searchCache = setmetatable({}, { __mode = "k" })
local function dropSearchCache() searchCache = setmetatable({}, { __mode = "k" }) end

-- Turns a search box's text into the plain lower-case form that searches compare against. Each render of a page
-- being searched asks for it once, which keeps the cache for another 5 minutes.
function SearchText.query(text)
    local query = TextClean.plain(text):lower()
    if query ~= "" then Later.schedule("search cache", SEARCH_CACHE_IDLE, dropSearchCache) end
    return query
end

-- Colours every match of the query in the search colour while leaving the game's markup intact.
function SearchText.highlight(text, query)
    if query == nil or query == "" then return text end
    if not text:find("<", 1, true) and not text:lower():find(query, 1, true) then return text end
    local shown, starts, ends = {}, {}, {}
    local i = 1
    while i <= #text do
        local close = text:sub(i, i) == "<" and text:find(">", i, true) or nil
        local tag = close ~= nil and text:sub(i + 1, close - 1):lower() or nil
        -- A tag shows nothing unless it is an escaped < or >, and any other character shows as itself.
        local char = close == nil and text:sub(i, i):lower() or (tag == "lt" and "<") or (tag == "gt" and ">") or nil
        if char ~= nil then
            local at = #shown + 1
            shown[at], starts[at], ends[at] = char, i, close or i
        end
        i = (close or i) + 1
    end
    local plain = table.concat(shown)
    local colourTag = ("<col=%06x>"):format(Settings.values.searchColour >> 8)
    local out, copied, from = {}, 0, 1
    local openColour = nil -- The text's own colour where the last match ended.
    while true do
        local first, last = plain:find(query, from, true)
        if first == nil then break end
        local matchStart, matchEnd = starts[first], ends[last]
        out[#out + 1] = text:sub(copied + 1, matchStart - 1)
        out[#out + 1] = colourTag .. text:sub(matchStart, matchEnd):gsub("</?[cC][oO][lL]=?%x*>", "") .. "</col>"
        -- Restore the text's own colour after the match.
        for closing, hex in text:sub(copied + 1, matchEnd):gmatch("<(/?)[cC][oO][lL]=?(%x*)>") do
            openColour = closing == "" and hex or nil
        end
        if openColour ~= nil then out[#out + 1] = "<col=" .. openColour .. ">" end
        copied, from = matchEnd, last + 1
    end
    if copied == 0 then return text end
    out[#out + 1] = text:sub(copied + 1)
    return table.concat(out)
end

-- Whether an entry's text contains the query, where textsOf returns the entry's pieces of text.
function SearchText.entryMatches(entry, query, textsOf)
    local revision = History.revision(entry)
    local cached = searchCache[entry]
    if cached == nil or cached.revision ~= revision then
        cached = { revision = revision, text = table.concat(textsOf(entry), "\n"):lower() }
        searchCache[entry] = cached
    end
    return cached.text:find(query, 1, true) ~= nil
end

return SearchText
