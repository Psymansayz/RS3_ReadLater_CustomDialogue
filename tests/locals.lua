-- A module's local (a function or value it doesn't export), found by name among the upvalues of the module's
-- functions and of the functions those reach, for tests of what the module keeps to itself. Uses Lua's debug
-- library, which the tests have (the game doesn't), so the release files need no hooks for tests.
-- Usage: local splitPart = require("tests/locals")(History, "splitPart")
return function(module, name)
    local queue, seen = {}, {}
    for _, value in pairs(module) do
        if type(value) == "function" then queue[#queue + 1] = value end
    end
    local index = 1
    while queue[index] ~= nil do
        local fn = queue[index]
        index = index + 1
        if not seen[fn] then
            seen[fn] = true
            for n = 1, 255 do
                local upName, value = debug.getupvalue(fn, n)
                if upName == nil then break end
                if upName == name then return value end
                if type(value) == "function" then queue[#queue + 1] = value end
            end
        end
    end
    error("no local named " .. name)
end
