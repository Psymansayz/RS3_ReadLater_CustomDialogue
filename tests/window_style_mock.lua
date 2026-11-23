-- A test's stand-in for src/ui/window_style.lua: the real module, with the parts the test replaces (those that
-- reach the game, or that it checks) put over it, so the real module's own calls use them too.
return function(replacements)
    local WindowStyle = assert(loadfile(TESTS_DIR .. "/../src/ui/window_style.lua"))()
    for name, value in pairs(replacements) do WindowStyle[name] = value end
    return WindowStyle
end
