-- TEMPORARY (dev only): every interface that opens or closes, by its game name, checked once per server tick, to
-- find the window a book is shown in that capture doesn't watch. Printed as "[read_later] INTERFACES|t<tick>
-- opened NAME (id)" / "closed ..." lines, with "(watched)" on the ones capture already reads. On the first tick,
-- every interface not watched whose name holds a word a document window's might ("INTERFACES|like a document:
-- ..."), to review for the list of documents, and every interface name ("INTERFACES|all ..."). Remove once
-- found.

local InterfaceLog = {}

local EVENT_ID = "read_later_interface_log"
local names = nil   -- interface id -> name (id.Interface iterates as id -> name, or name -> id)
local loaded = nil  -- interface id -> true, as of the last tick
local tick = 0

-- Words in the names of document windows, or of windows that might be (a list to review by hand: "LOG" also
-- finds DIALOG ones, "SIGN" DESIGN ones...).
local DOCUMENT_LIKE = { "DOC", "BOOK", "SCROLL", "LETTER", "NOTE", "PAGE", "DIARY", "JOURNAL", "TOME", "PARCHMENT",
    "MANUSCRIPT", "LOG", "RECORD", "TABLET", "INSCRIPTION", "CODEX", "LEDGER", "POEM", "READ", "WRIT", "MEMO",
    "REPORT", "PAPER", "PLAQUE", "SIGN", "MESSAGE", "TEXT", "STORY", "LORE", "CLUE" }

-- Interfaces whose text is logged part by part each time it changes ("INTERFACES|text <NAME>: <static>
-- <part name> '<raw text>' | ..."), to work out how to read them: the cutscene subtitles (read as a dialogue box
-- now, generically, until their layout is known).
local TEXT_WATCH = { "CUTSCENE_SUBTITLE_PANEL" }
local MAX_TEXT_PART = 80
local lastText = {} -- name -> what was last logged

local function partName(interfaceID, staticID)
    local ok, name = pcall(function() return id.Component.FromID((interfaceID << 16) | staticID) end)
    return ok and name ~= nil and tostring(name) or "?"
end

local function logText(name)
    local interfaceID = id.Interface[name]
    if interfaceID == nil or interfaceID < 0 then return end
    local ok, loaded = pcall(function() return ui.Interfaces:GetInterface(interfaceID) end)
    if not ok or loaded == nil then
        lastText[name] = nil
        return
    end
    local parts = {}
    local function add(component, label)
        local okRead, raw, shown = pcall(function() return component.content, component.visibleGlobal end)
        if okRead and type(raw) == "string" and raw ~= "" then
            parts[#parts + 1] = label .. (shown and "" or " (hidden)") .. " '" .. raw .. "'"
        end
    end
    for staticID = 0, MAX_TEXT_PART do
        local okGet, component = pcall(function() return ui.Interfaces:GetComponent(interfaceID, staticID) end)
        if okGet and component ~= nil then
            add(component, staticID .. " " .. partName(interfaceID, staticID))
            pcall(function()
                component:IterateDynamicComponents(function(child)
                    add(child, staticID .. "." .. tostring(child.dynamicID))
                    return false
                end)
            end)
        end
    end
    local text = table.concat(parts, " | ")
    if text == lastText[name] then return end
    lastText[name] = text
    print("[read_later] INTERFACES|text " .. name .. ": " .. (text ~= "" and text or "(none)"))
end

local function documentLike(name)
    for _, word in ipairs(DOCUMENT_LIKE) do
        if name:find(word, 1, true) then return true end
    end
    return false
end

local function buildNames()
    names = {}
    pcall(function()
        for k, v in pairs(id.Interface) do
            if type(k) == "number" then
                names[k] = tostring(v)
            elseif type(v) == "number" then
                names[v] = tostring(k)
            end
        end
    end)
end

function InterfaceLog.install(Capture)
    local watched = nil -- (the names and the watched documents read on the first tick, not at install)
    Event.ServerLogic.Subscribe(EVENT_ID, function()
        tick = tick + 1
        if names == nil then
            buildNames()
            watched = {}
            for _, entry in ipairs(Capture.documentNames()) do
                local interfaceID = tonumber(entry:match("%((%d+)%)$"))
                if interfaceID then watched[interfaceID] = true end
            end
            local like = {}
            for interfaceID, name in pairs(names) do
                if not watched[interfaceID] and documentLike(name) then
                    like[#like + 1] = name .. " (" .. interfaceID .. ")"
                end
            end
            table.sort(like)
            print(("[read_later] INTERFACES|like a document, not watched (%d): %s"):format(#like,
                table.concat(like, ", ")))
            -- Every interface name, to look through by hand, in lines of ALL_PER_LINE (a console line is cut off
            -- when too long).
            local all = {}
            for interfaceID, name in pairs(names) do
                all[#all + 1] = name .. " (" .. interfaceID .. ")" .. (watched[interfaceID] and " watched" or "")
            end
            table.sort(all)
            local ALL_PER_LINE = 50
            for first = 1, #all, ALL_PER_LINE do
                local last = math.min(#all, first + ALL_PER_LINE - 1)
                print(("[read_later] INTERFACES|all %d-%d of %d: %s"):format(first, last, #all,
                    table.concat(all, ", ", first, last)))
            end
        end
        for _, name in ipairs(TEXT_WATCH) do logText(name) end
        local now = {}
        for interfaceID in pairs(names) do
            local ok, interface = pcall(function() return ui.Interfaces:GetInterface(interfaceID) end)
            if ok and interface ~= nil then now[interfaceID] = true end
        end
        if loaded ~= nil then -- (the first tick only learns what's already open)
            for interfaceID in pairs(now) do
                if not loaded[interfaceID] then
                    print(("[read_later] INTERFACES|t%d opened %s (%d)%s"):format(tick, names[interfaceID], interfaceID,
                        watched[interfaceID] and " (watched)" or ""))
                end
            end
            for interfaceID in pairs(loaded) do
                if not now[interfaceID] then
                    print(("[read_later] INTERFACES|t%d closed %s (%d)"):format(tick, names[interfaceID], interfaceID))
                end
            end
        end
        loaded = now
    end)
    print("[read_later] INTERFACES|logging interfaces opening and closing")
end

function InterfaceLog.shutdown()
    Event.ServerLogic.Unsubscribe(EVENT_ID)
end

return InterfaceLog
