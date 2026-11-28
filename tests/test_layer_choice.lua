-- Windows are made in the game area (under the game's interfaces, its dialogue box among them), all but the
-- one kept on top (WindowStyle.onTopLayer): the window the dialogue is picked in, with "replace native dialogue
-- UI" on (none with the game's full-screen dialogue boxes, which aren't replaced: main.lua's onTopLayer then
-- answers no).
id = { VarPlayer = {}, Component = { TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = "top", TOPLEVEL_V2__GAME_AREA = "game" } }
ui = { Interfaces = { GetComponent = function(_, c) return { name = c } end } }
local WindowStyle = require("src/ui/window_style")
local onTop = nil
WindowStyle.onTopLayer = function(key) return key ~= nil and key == onTop end -- (as main.lua sets it)

assert(WindowStyle.parentLayer().name == "game", "no key: the game area")
assert(WindowStyle.parentLayer("head:npc").name == "game", "nothing on top: the game area")
onTop = "customBox"
assert(WindowStyle.parentLayer("customBox").name == "top", "the window kept on top: the top layer")
assert(WindowStyle.parentLayer("reader").name == "game" and WindowStyle.parentLayer("head:player").name == "game",
    "the rest: the game area")
onTop = "reader"
assert(WindowStyle.parentLayer("reader").name == "top" and WindowStyle.parentLayer("customBox").name == "game", "follows the choice")
onTop = nil
assert(WindowStyle.parentLayer("reader").name == "game", "none kept on top: all in the game area")
print("ok")
