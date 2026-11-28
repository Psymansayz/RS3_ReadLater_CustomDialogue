-- Gives the callbacks that main.lua and the reader always set at load a no-op stand-in, for tests that set none.
-- Usage: require("tests/callback_stubs")(), after requiring the modules; it fills in only modules already loaded.
local CALLBACKS = {
    ["src/game/capture"] = { "onLine", "onLineChanged", "onConversationChanged", "onConversationEnded",
        "onHeadsChanged" },
    ["src/game/cutscene"] = { "onChanged" },
    ["src/game/option_buttons"] = { "onHover", "onPress" },
    ["src/game/box_state"] = { "onContinueChanged" },
}
return function()
    for name, callbacks in pairs(CALLBACKS) do
        local module = package.loaded[name]
        for _, callback in ipairs(module and callbacks or {}) do
            module[callback] = module[callback] or function() end
        end
    end
end
