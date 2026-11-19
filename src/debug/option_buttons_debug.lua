-- The option buttons' debug hooks (OptionButtons.debug), debug builds only: how the game's dialogue box
-- and its buttons are found and laid under the reader, logged to the console (ALT + `).

local OptionButtonsDebug = {}

-- True leaves the moved chat area visible under the reader, to see where the game draws it.
OptionButtonsDebug.showMoved = false

function OptionButtonsDebug.log(message)
    print("[read_later] option buttons: " .. message)
end

return OptionButtonsDebug
