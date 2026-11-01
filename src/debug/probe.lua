-- Discovery probe: finds which built-in interfaces hold a piece of text.
-- Enabled with DEBUG = true in main.lua; opens a small window whose buttons print to the console (ALT + `).
-- Watch prints every label whose text changes, with its interface name and static id, and every
-- variable that changes (VarTransmit).

local Probe = {}

local MAX_STATIC_ID = 600
local MAX_GAP = 80          -- stop scanning an interface after this many missing static ids in a row
local MAX_DEPTH = 4         -- how deep to follow dynamic children

local GUESSES = {
    "CHAT", "DIALOG", "NPC", "OBJBOX", "MESBOX", "MULTI", "MESSAGE", "TEXT",
    -- reading material
    "BOOK", "SCROLL", "PARCHMENT", "LETTER", "JOURNAL", "DIARY", "TOME", "NOTE", "PAGE", "LORE", "CLUE",
    "PLAQUE", "TABLET", "INSCRIPTION", "SIGN", "POEM", "STORY", "CODEX", "MANUAL", "GUIDE", "READ", "WRIT",
}

local interfaceNames = {}   -- id -> name
local watching = false
local seen = {}             -- "ifid:staticid:path" -> last text

-- Iterating an id table (id.Interface, id.Font, ...) yields number -> name, though indexing it by
-- name gives the number. Accept either order. Returns { [number] = name }.
local function idNames(tbl)
    local names = {}
    local ok, err = pcall(function()
        for k, v in pairs(tbl) do
            if type(k) == "number" then
                names[k] = tostring(v)
            elseif type(v) == "number" then
                names[v] = tostring(k)
            end
        end
    end)
    if not ok then print("[read_later] could not iterate id table: " .. tostring(err)) end
    return names
end

local function buildInterfaceNames()
    interfaceNames = idNames(id.Interface)
end

local function isLabel(component)
    local ok, result = pcall(function() return component.type == ui.ComponentType.LABEL end)
    return ok and result
end

local function readContent(component)
    local ok, text = pcall(function() return component.content end)
    if ok and type(text) == "string" and text ~= "" then return text end
    return nil
end

local function isVisible(component)
    local ok, visible = pcall(function() return component.visibleGlobal end)
    return ok and visible == true
end

-- Calls fn(component, path) for a component and its dynamic children.
local function visit(component, path, depth, fn)
    fn(component, path)
    if depth >= MAX_DEPTH then return end
    pcall(function()
        component:IterateDynamicComponents(function(child)
            visit(child, path .. "/" .. tostring(child.categoryID) .. "." .. tostring(child.dynamicID), depth + 1, fn)
            return false
        end)
    end)
end

-- Calls fn(component, path) for every component reachable in a loaded interface.
local function scanInterface(interfaceID, fn)
    local gap = 0
    for staticID = 0, MAX_STATIC_ID do
        local component = ui.Interfaces:GetComponent(interfaceID, staticID)
        if component == nil then
            gap = gap + 1
            if gap > MAX_GAP then return end
        else
            gap = 0
            visit(component, tostring(staticID), 0, fn)
        end
    end
end

local function interfaceLabel(interfaceID)
    return (interfaceNames[interfaceID] or "?") .. " (" .. tostring(interfaceID) .. ")"
end

local function loadedInterfaces()
    local list = {}
    for interfaceID in pairs(interfaceNames) do
        if ui.Interfaces:GetInterface(interfaceID) ~= nil then
            list[#list + 1] = interfaceID
        end
    end
    table.sort(list)
    return list
end

local function RLFind(pattern)
    local patterns = pattern and { string.upper(pattern) } or GUESSES
    local matches = {}
    for interfaceID, name in pairs(interfaceNames) do
        for _, p in ipairs(patterns) do
            if string.find(name, p, 1, true) then
                matches[#matches + 1] = interfaceID
                break
            end
        end
    end
    table.sort(matches)
    for _, interfaceID in ipairs(matches) do
        local loaded = ui.Interfaces:GetInterface(interfaceID) ~= nil
        print((loaded and "* " or "  ") .. interfaceLabel(interfaceID))
    end
    print("[read_later] " .. #matches .. " matches")
end

local function RLDump(which)
    local interfaceID = which
    if type(which) ~= "number" then
        local ok, value = pcall(function() return id.Interface[which] end)
        interfaceID = ok and value or nil
    end
    if interfaceID == nil or ui.Interfaces:GetInterface(interfaceID) == nil then
        print("[read_later] interface not loaded: " .. tostring(which))
        return
    end
    local count = 0
    scanInterface(interfaceID, function(component, path)
        local text = isLabel(component) and isVisible(component) and readContent(component)
        if text then
            count = count + 1
            print(path .. ": " .. text)
        end
    end)
    print("[read_later] " .. interfaceLabel(interfaceID) .. ": " .. count .. " visible labels")
end

local function RLFonts()
    local names = {}
    for fontID, name in pairs(idNames(id.Font)) do names[#names + 1] = name .. " (" .. fontID .. ")" end
    table.sort(names)
    for _, name in ipairs(names) do print(name) end
    print("[read_later] " .. #names .. " fonts")
end

-- Every font the game has, saved as "id name" lines under the "debug:fonts" key, to be read from
-- PluginData.db (the console mangles long dumps).
function Probe.saveFonts()
    local lines = {}
    for fontID, name in pairs(idNames(id.Font)) do lines[#lines + 1] = fontID .. " " .. name end
    table.sort(lines)
    local ok, err = pcall(function() PersistentDB:SetString("debug:fonts", table.concat(lines, "\n")) end)
    print("[read_later] saved " .. #lines .. " font names" .. (ok and "" or (": " .. tostring(err))))
end

-- The game's top-level layers, saved under "debug:layers" (read from PluginData.db), to find one our
-- windows could go in behind the full-screen dialogue boxes: every component name with PLUGIN in it or
-- starting TOPLEVEL_V2__, as interface/static, and the parents of the full-screen dialogue's layer
-- (1477/759), the game area and the plugin layer. True once saved (the game screen exists).
function Probe.saveLayers()
    local lines = {}
    local function where(component)
        local ok, text = pcall(function()
            local p = component.xyGlobal
            return component.interfaceID .. "/" .. component.staticID .. " at " .. p.x .. "," .. p.y .. " "
                .. component.width .. "x" .. component.height .. " hidden=" .. tostring(component.hidden)
        end)
        return ok and text or "?"
    end
    local function parents(component)
        local chain = {}
        pcall(function()
            local parent = component.parent
            while parent ~= nil and #chain < 12 do
                chain[#chain + 1] = parent.interfaceID .. "/" .. parent.staticID
                parent = parent.parent
            end
        end)
        return table.concat(chain, " < ")
    end
    for value, name in pairs(idNames(id.Component)) do
        if name:find("PLUGIN", 1, true) or name:find("^TOPLEVEL_V2__") then
            local ok, component = pcall(function() return ui.Interfaces:GetComponent(value) end)
            local found = ok and component ~= nil
            local place = found and (where(component) .. " in " .. parents(component)) or "(none)"
            lines[#lines + 1] = name .. " = " .. place
        end
    end
    table.sort(lines)
    local okLayer, layer = pcall(function() return ui.Interfaces:GetComponent(1477, 759) end)
    if okLayer and layer ~= nil then
        lines[#lines + 1] = "full-screen dialogue layer " .. where(layer) .. " in " .. parents(layer)
    end
    if #lines == 0 then return false end
    local ok, err = pcall(function() PersistentDB:SetString("debug:layers", table.concat(lines, "\n")) end)
    print("[read_later] saved " .. #lines .. " layer names" .. (ok and "" or (": " .. tostring(err))))
    return true
end

-- Watch: the first scan records what is already on screen silently; after that only new or
-- changed label text is printed, so static UI text stays out of the log.
local function watchScan(silent)
    for _, interfaceID in ipairs(loadedInterfaces()) do
        scanInterface(interfaceID, function(component, path)
            if not isLabel(component) or not isVisible(component) then return end
            local text = readContent(component)
            local key = interfaceID .. ":" .. path
            if text and seen[key] ~= text then
                seen[key] = text
                if not silent then
                    print("[read_later] " .. interfaceLabel(interfaceID) .. " " .. path .. ": " .. text)
                end
            end
        end)
    end
end

local function RLWatch(on)
    watching = on ~= false
    if watching then
        seen = {}
        watchScan(true)
        print("[read_later] watching; open a dialogue or book now")
    else
        print("[read_later] stopped watching")
    end
end

-- Variables

local VAR_GUESSES = { "TRANSPAR", "OPAC", "ALPHA", "FADE" }
local VAR_DOMAINS = { "VarPlayer", "VarClient", "VarBit" }

local function varLabel(config)
    local ok, text = pcall(function()
        return tostring(config.configName) .. (config.isVarBit and " [varbit]" or "") .. " = " .. tostring(config.value)
    end)
    return ok and text or tostring(config)
end

-- Lists variables whose names contain a pattern (no argument = transparency guesses), with values.
local function RLFindVars(pattern)
    local patterns = pattern and { string.upper(pattern) } or VAR_GUESSES
    local count = 0
    for _, domain in ipairs(VAR_DOMAINS) do
        local ok, err = pcall(function()
            for k, v in pairs(var[domain]) do
                local config = type(v) == "string" and var[domain][v] or v
                local okName, name = pcall(function() return config.configName end)
                name = okName and tostring(name) or tostring(type(k) == "string" and k or v)
                for _, p in ipairs(patterns) do
                    if string.find(string.upper(name), p, 1, true) then
                        print("  " .. domain .. "." .. varLabel(config))
                        count = count + 1
                        break
                    end
                end
            end
        end)
        if not ok then print("[read_later] could not list var." .. domain .. ": " .. tostring(err)) end
    end
    print("[read_later] " .. count .. " matching vars")
end

-- Snapshot/compare: catches variables that change without a VarTransmit (client-side ones).
local varSnapshot = nil

local function readAllVars()
    local values, count = {}, 0
    for _, domain in ipairs(VAR_DOMAINS) do
        pcall(function()
            for k, v in pairs(var[domain]) do
                local config = type(v) == "string" and var[domain][v] or v
                local okName, name = pcall(function() return config.configName end)
                local okValue, value = pcall(function() return config.value end)
                if okName and okValue then
                    values[domain .. "." .. tostring(name)] = value
                    count = count + 1
                end
            end
        end)
    end
    return values, count
end

-- First call records every variable; the next call prints the ones that changed since.
local function RLVarSnapshot()
    if varSnapshot == nil then
        local count
        varSnapshot, count = readAllVars()
        print("[read_later] recorded " .. count .. " vars; change the setting, then press again")
        return
    end
    local now = readAllVars()
    local names = {}
    for name, value in pairs(now) do
        if varSnapshot[name] ~= value then names[#names + 1] = name end
    end
    table.sort(names)
    for _, name in ipairs(names) do
        print("  " .. name .. ": " .. tostring(varSnapshot[name]) .. " -> " .. tostring(now[name]))
    end
    print("[read_later] " .. #names .. " vars changed")
    varSnapshot = nil
end

-- While watching, every variable that actually changes is printed.
local function onVarTransmit(event)
    if not watching or event.oldValue == event.newValue then return end
    local ok, name = pcall(function()
        return tostring(event.var.configName) .. (event.var.isVarBit and " [varbit]" or "")
    end)
    print("[read_later] var " .. (ok and name or "?") .. ": " .. tostring(event.oldValue) .. " -> "
        .. tostring(event.newValue))
end

local function listLoaded()
    local list = loadedInterfaces()
    for _, interfaceID in ipairs(list) do print("  " .. interfaceLabel(interfaceID)) end
    print("[read_later] " .. #list .. " interfaces loaded")
end

local window = nil

function Probe.open(PrettyUI)
    if window ~= nil then
        pcall(function() window.root:MoveToFront() end)
        pcall(function() if window.titleDrag then window.titleDrag:MoveToFront() end end)
        return true
    end
    -- The top plugin layer, like the reader: above the game's own interfaces.
    local okLayer, parent = pcall(function()
        return ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP)
    end)
    if not okLayer or parent == nil then parent = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA) end
    if parent == nil then return false end

    window = PrettyUI.Window.new(parent, {
        title = "Read Later probe", x = 520,
        width = 300,
        height = 380,
        onClose = function() window = nil end,
        destroyOnClose = true,
    })

    window:AddText("Open a dialogue or book with Watch on. Output goes to the console (ALT + `).")
    window:AddSimpleButton("Watch", function(_, active) RLWatch(active) end, { toggleable = true, width = 120 })
    window:AddSimpleButton("Find guesses", function() RLFind() end, { width = 120 })
    window:AddSimpleButton("List loaded", function() listLoaded() end, { width = 120, inline = true, columnGap = 8 })
    window:AddSimpleButton("Fonts", function() RLFonts() end, { width = 120 })
    window:AddSimpleButton("Find vars", function() RLFindVars() end, { width = 120, inline = true, columnGap = 8 })
    window:AddSimpleButton("Var snapshot", function() RLVarSnapshot() end, { width = 120 })

    local nameField = window:AddTextField({ placeholder = "Interface name or id", maxLength = 80 })
    local function dumpField()
        local value = nameField:GetText()
        if value == nil or value == "" then return end
        RLDump(tonumber(value) or string.upper(value))
    end
    window:AddSimpleButton("Dump", function() dumpField() end, { width = 120 })
    window:AddSimpleButton("Find name", function()
        local value = nameField:GetText()
        if value ~= nil and value ~= "" then RLFind(value) end
    end, { width = 120, inline = true, columnGap = 8 })
    return true
end

local function onServerLogic()
    if not watching then return end
    local ok, err = pcall(watchScan, false)
    if not ok then
        watching = false
        print("[read_later] watch stopped after an error: " .. tostring(err))
    end
end

function Probe.start()
    buildInterfaceNames()
    Event.ServerLogic.Subscribe("read_later_probe", onServerLogic)
    Event.VarTransmit.Subscribe("read_later_probe", onVarTransmit)
end

function Probe.shutdown()
    Event.ServerLogic.Unsubscribe("read_later_probe")
    Event.VarTransmit.Unsubscribe("read_later_probe")
    if window ~= nil then window:Destroy() window = nil end
end

-- How the chatbox lets clicks through but keeps the wheel (scrolling it never zooms the camera): saved
-- once under "debug:scroll" (read from PluginData.db).
--   1. every property and method name the API's components have (from their metatables), to find one
--      for the wheel the docs don't list;
--   2. a list of likely names, read on a component;
--   3. the chatbox interfaces' containers (not their many text lines): clickthrough, enabled, size, and
--      any of those names they have.
local SCROLL_GUESSES = {
    "scrollthrough", "scrollThrough", "noScrollThrough", "noscrollthrough", "noClickThrough",
    "noclickthrough", "scrollClickthrough", "wheelClickthrough", "wheelthrough", "wheelThrough",
    "blockScroll", "blocksScroll", "ignoreScroll", "passScroll", "mouseWheelThrough", "scrollable",
    "isScrollable", "scrollX", "scrollY", "scrollWidth", "scrollHeight", "scrollSize", "opaque",
    "noClick", "clickMask", "inputMask", "acceptsInput",
}

local function metatableNames(value)
    local names, seen = {}, {}
    local function collect(t, depth)
        if type(t) ~= "table" or seen[t] or depth > 3 then return end
        seen[t] = true
        for key, entry in pairs(t) do
            if type(key) == "string" then names[key] = type(entry) end
            if type(entry) == "table" then collect(entry, depth + 1) end
        end
    end
    local ok, mt = pcall(getmetatable, value)
    if ok then
        if type(mt) == "table" then collect(mt, 0) else names["(metatable: " .. tostring(mt) .. ")"] = "?" end
    end
    local list = {}
    for name, kind in pairs(names) do list[#list + 1] = name .. ":" .. kind end
    table.sort(list)
    return list
end

local function guesses(component)
    local found = {}
    for _, name in ipairs(SCROLL_GUESSES) do
        local ok, value = pcall(function() return component[name] end)
        if ok and value ~= nil then found[#found + 1] = name .. "=" .. tostring(value) end
    end
    return table.concat(found, " ")
end

-- True once saved (a chatbox interface loaded).
function Probe.saveScrollInfo()
    local chats = {}
    for interfaceID, name in pairs(interfaceNames or {}) do
        if name:find("CHAT", 1, true) and ui.Interfaces:GetInterface(interfaceID) ~= nil then
            chats[#chats + 1] = interfaceID
        end
    end
    if #chats == 0 then return false end
    table.sort(chats)
    local lines = {}
    local sample = nil
    pcall(function() sample = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA) end)
    lines[#lines + 1] = "component names (metatable): " .. table.concat(metatableNames(sample), " ")
    lines[#lines + 1] = "guesses on the game area: " .. guesses(sample)
    print("[read_later] " .. lines[1])
    print("[read_later] " .. lines[2])
    -- Their properties, as pairs() lists them (the metatable's __pairs): each name and its value's
    -- type (and the value, if short). Also under "debug:pairs".
    local listed = {}
    local okPairs, errPairs = pcall(function()
        for key, value in pairs(sample) do
            local shown = type(value)
            if type(value) ~= "table" and type(value) ~= "function" and type(value) ~= "userdata" then
                local text = tostring(value)
                if #text <= 40 then shown = shown .. "=" .. text end
            end
            listed[#listed + 1] = tostring(key) .. ":" .. shown
            if #listed >= 1000 then break end
        end
    end)
    table.sort(listed)
    local pairsLine = "pairs on the game area (" .. #listed
        .. (okPairs and "" or ", stopped: " .. tostring(errPairs)) .. "): " .. table.concat(listed, " ")
    print("[read_later] " .. pairsLine)
    pcall(function() PersistentDB:SetString("debug:pairs", pairsLine) end)
    lines[#lines + 1] = pairsLine
    for _, interfaceID in ipairs(chats) do
        lines[#lines + 1] = "== " .. interfaceLabel(interfaceID)
        local labels = 0
        scanInterface(interfaceID, function(component, path)
            if isLabel(component) then labels = labels + 1 return end
            if not isVisible(component) then return end -- (only what's on screen)
            local parts = { path }
            local function add(label, read)
                local ok, value = pcall(read)
                if ok and value ~= nil then parts[#parts + 1] = label .. "=" .. tostring(value) end
            end
            add("type", function() return component.type end)
            add("size", function() return component.width .. "x" .. component.height end)
            add("shown", function() return component.visibleGlobal end)
            add("clickthrough", function() return component.clickthrough end)
            add("enabled", function() return component.enabled end)
            add("ops", function()
                local config, names = component.opConfig, {}
                for index = 1, config.numOpNames do names[#names + 1] = tostring(config:GetOpName(index)) end
                return #names > 0 and table.concat(names, "/") or nil
            end)
            local found = guesses(component)
            if found ~= "" then parts[#parts + 1] = found end
            lines[#lines + 1] = table.concat(parts, " ")
        end)
        lines[#lines + 1] = "(" .. labels .. " text labels left out)"
    end
    -- In parts of at most PART_SIZE characters, under "debug:scroll:1", ":2"... (one string of the
    -- whole wasn't saved: too big, it seems).
    local PART_SIZE = 40000
    local parts, part, size = {}, {}, 0
    for _, line in ipairs(lines) do
        if size + #line + 1 > PART_SIZE and #part > 0 then
            parts[#parts + 1] = table.concat(part, "\n")
            part, size = {}, 0
        end
        part[#part + 1] = line:sub(1, PART_SIZE - 1)
        size = size + #line + 1
    end
    if #part > 0 then parts[#parts + 1] = table.concat(part, "\n") end
    local saved = 0
    for index, text in ipairs(parts) do
        local ok, err = pcall(function() PersistentDB:SetString("debug:scroll:" .. index, text) end)
        if ok then saved = saved + 1 else print("[read_later] part " .. index .. " not saved: " .. tostring(err)) end
    end
    print(("[read_later] saved the chatbox's scroll setup: %d lines in %d of %d parts"):format(#lines, saved, #parts))
    return true
end

Probe.watch = RLWatch

return Probe
