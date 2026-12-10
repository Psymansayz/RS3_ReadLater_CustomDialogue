-- The prompts that options boxes show above their options when they aren't asking anything of their own.

local OptionPrompts = {}

-- The prompt the game's options box shows when it has none of its own. Our windows show it for a line saved with
-- no prompt.
OptionPrompts.DEFAULT = "Select an Option"

-- Prompts that only mean "pick one", which are not saved as text.
OptionPrompts.UNSAID = { [OptionPrompts.DEFAULT] = true, ["Select an option"] = true,
    ["Choose an option . . ."] = true, ["Choose an option:"] = true,
    ["What would you like to say?"] = true, ["What would you like to say"] = true }

return OptionPrompts
