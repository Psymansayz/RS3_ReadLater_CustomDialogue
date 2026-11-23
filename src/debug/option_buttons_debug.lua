-- The option buttons' debug hooks (Dev.optionButtons), debug builds only: how the game's dialogue box
-- and its buttons are found and laid under the reader, logged to the console (ALT + `).

local Dev = require("src/dev")

local OptionButtonsDebug = {}

-- True leaves the moved chat area visible under the reader, to see where the game draws it.
OptionButtonsDebug.showMoved = false

-- TEMPORARY (OptionButtons.continuePressed): every read while a continue box shows, its CLICK_CONTINUE_BUTTON_HIT
-- layer's state (pressedID: its static id, or nil; pressed: what continuePressed says), logged when it changes, to
-- see whether the game shows its continue pressed for the space bar as it does for a click:
-- "CONTPRESS|<box> HIT <static> layer shown children 0=hidden pressed=false".
local lastContinueState = nil
function OptionButtonsDebug.continueState(interfaceID, pressedID, pressed)
    local state
    local layer = pressedID and ui.Interfaces:GetComponent(interfaceID, pressedID)
    if pressedID == nil then
        state = interfaceID .. " has no CLICK_CONTINUE_BUTTON_HIT"
    elseif layer == nil then
        state = interfaceID .. " HIT " .. pressedID .. " missing"
    else
        local children = {}
        pcall(function()
            layer:IterateDynamicComponents(function(child)
                children[#children + 1] = tostring(child.dynamicID) .. "="
                    .. (child.visibleGlobal == true and "shown" or "hidden")
                return false
            end)
        end)
        state = ("%d HIT %d layer %s children %s"):format(interfaceID, pressedID,
            layer.visibleGlobal == true and "shown" or "hidden", table.concat(children, ","))
    end
    state = state .. " pressed=" .. tostring(pressed)
    if state == lastContinueState then return end
    lastContinueState = state
    Dev.log("CONTPRESS|" .. state)
end

return OptionButtonsDebug
