-- What options boxes say above their options when it isn't a question.

local OptionPrompts = {}

-- The game's options box's own title, shown when a box asks no question of its own.
OptionPrompts.DEFAULT = "Select an Option"

-- Titles that only mean "pick one", not kept as an options line's text (Capture).
OptionPrompts.UNSAID = { [OptionPrompts.DEFAULT] = true, ["Choose an option . . ."] = true }

-- Prompts that are kept but say nothing about the options: their heading while they're listed, not a line of text.
OptionPrompts.GENERIC = { ["Choose an option:"] = true, ["Select an option"] = true,
    ["What would you like to say?"] = true, ["What would you like to say"] = true }

-- The most options the game's options box shows at once (its rows: OPTION_TEXT_1 to _5, OPTION_1_HIT to _5_HIT).
OptionPrompts.MAX_OPTIONS = 5

return OptionPrompts
