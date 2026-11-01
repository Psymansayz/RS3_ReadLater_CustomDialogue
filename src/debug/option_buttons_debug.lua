-- The option buttons' debug hooks (OptionButtons.debug), debug builds only: how the game's dialogue box
-- and its buttons are found and laid under the reader, logged to the console (ALT + `).

local TextClean = require("src/data/text_clean")

local OptionButtonsDebug = {}

-- True leaves the moved chat area visible under the reader, to see where the game draws it.
OptionButtonsDebug.showMoved = false

function OptionButtonsDebug.log(message)
    print("[read_later] option buttons: " .. message)
end

-- Every component of an interface (statics and their dynamic children), once per interface, to see
-- where a continue button that wasn't found is. component(interfaceID, staticID): the module's lookup.
local dumped = {}
function OptionButtonsDebug.dump(interfaceID, component)
    if dumped[interfaceID] then return end
    dumped[interfaceID] = true
    local function describe(control, name)
        local ok, text = pcall(function()
            local position = control.xyGlobal
            local ops = {}
            pcall(function()
                local config = control.opConfig
                for index = 1, config.numOpNames do ops[#ops + 1] = tostring(config:GetOpName(index)) end
            end)
            local content = ""
            pcall(function()
                if control.type == ui.ComponentType.LABEL then
                    content = " '" .. TextClean.plain(control.content) .. "'"
                end
            end)
            local parent = ""
            pcall(function() parent = " in " .. control.parent.interfaceID .. "/" .. control.parent.staticID end)
            return ("%s type %s %s %s,%s %sx%s%s ops [%s] clickthrough %s%s"):format(name, tostring(control.type),
                control.visibleGlobal and "shown" or "hidden", tostring(position.x), tostring(position.y),
                tostring(control.width), tostring(control.height), parent, table.concat(ops, ", "),
                tostring(control.clickthrough), content)
        end)
        OptionButtonsDebug.log(interfaceID .. " " .. (ok and text or (name .. " unreadable: " .. tostring(text))))
    end
    for staticID = 0, 120 do
        local control = component(interfaceID, staticID)
        if control ~= nil then
            describe(control, tostring(staticID))
            pcall(function()
                local n = 0
                control:IterateDynamicComponents(function(child)
                    n = n + 1
                    describe(child, staticID .. "." .. n)
                    return false
                end)
            end)
        end
    end
end

-- Continue buttons the game's own component names call continue buttons (id.Component ..._CONTINUE...),
-- by interface, read once: the static id for interfaceID, or nil. Each one found is logged, to be added
-- to KNOWN_CONTINUE in src/game/option_buttons.lua (the release reads no component names).
local namedContinue = nil -- interfaceID -> static id
function OptionButtonsDebug.continueByName(interfaceID)
    if namedContinue == nil then
        namedContinue = {}
        pcall(function()
            for name, value in pairs(id.Component) do
                if type(name) == "string" and name:find("CONTINUE", 1, true) then
                    pcall(function()
                        local control = ui.Interfaces:GetComponent(value)
                        if control ~= nil and namedContinue[control.interfaceID] == nil then
                            namedContinue[control.interfaceID] = control.staticID
                            OptionButtonsDebug.log(("continue button named %s: [%d] = %d, -- add to KNOWN_CONTINUE")
                                :format(name, control.interfaceID, control.staticID))
                        end
                    end)
                end
            end
        end)
    end
    return namedContinue[interfaceID]
end

-- Where the game lays out an options box's buttons in its chat area as it is now (each button's top and
-- height from the chat area's top): measured to size the window the box goes under.
-- host: the chat area's rect; buttons: option index -> button; globalRect(control): its screen rect.
function OptionButtonsDebug.layout(host, buttons, globalRect)
    local rows = {}
    for index, button in pairs(buttons) do
        local r = globalRect(button)
        rows[#rows + 1] = ("%d: %d+%d"):format(index, r.y - host.y, r.height)
    end
    table.sort(rows)
    OptionButtonsDebug.log(("options box in a chat area %dx%d: buttons at %s"):format(host.width, host.height,
        table.concat(rows, ", ")))
end

return OptionButtonsDebug
