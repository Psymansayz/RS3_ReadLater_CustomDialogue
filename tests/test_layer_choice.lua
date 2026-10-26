-- Windows are made in the game area (under the game's interfaces, its dialogue box among them), all but the
-- one kept on top (WindowStyle.onTop): the window the dialogue is picked in, with "replace native dialogue
-- UI" on. The game's full-screen dialogue boxes: all in the game area.
id = { Component = { TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = "top", TOPLEVEL_V2__GAME_AREA = "game" } }
ui = { Interfaces = { GetComponent = function(_, c) return { name = c } end } }
local WindowStyle = require("src/ui/window_style")

assert(WindowStyle.parentLayer().name == "game", "no key: the game area")
assert(WindowStyle.parentLayer("head:npc").name == "game", "nothing on top: the game area")
local onTop = "active"
WindowStyle.onTop = function(key) return key == onTop end
assert(WindowStyle.parentLayer("active").name == "top", "the window kept on top: the top layer")
assert(WindowStyle.parentLayer("reader").name == "game" and WindowStyle.parentLayer("head:player").name == "game",
    "the rest: the game area")
onTop = "reader"
assert(WindowStyle.parentLayer("reader").name == "top" and WindowStyle.parentLayer("active").name == "game", "follows the choice")
WindowStyle.behindGame = true
assert(WindowStyle.parentLayer("reader").name == "game", "full-screen boxes: all in the game area")
WindowStyle.behindGame = false
print("ok")
