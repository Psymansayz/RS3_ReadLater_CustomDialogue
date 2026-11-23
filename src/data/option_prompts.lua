-- The titles that options boxes show above their options when they aren't asking a real question.

local OptionPrompts = {}

-- The title the game's options box shows when it has no question of its own.
OptionPrompts.DEFAULT = "Select an Option"

-- Titles that only mean "pick one", which are not saved as text.
OptionPrompts.UNSAID = { [OptionPrompts.DEFAULT] = true, ["Choose an option . . ."] = true }

-- Prompts that are saved but say nothing useful, so they are shown as a heading rather than a line of dialogue.
OptionPrompts.GENERIC = { ["Choose an option:"] = true, ["Select an option"] = true,
    ["What would you like to say?"] = true, ["What would you like to say"] = true }

-- The most options the game's options box can show at once.
OptionPrompts.MAX_OPTIONS = 5

return OptionPrompts
