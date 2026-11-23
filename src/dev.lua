-- The debug builds' hooks into the plugin's modules, in one place. A release build has no src/debug, so this table
-- stays empty: each hook is looked up where it would be used (`if Dev.log then ... end`), so nothing for it is built
-- or run. In debug builds, src/debug/debug.lua fills it once the modules are loaded:
--   log(message): prints a line to the console (ALT + `), "[read_later] " first;
--   capture: what capture and documents read from the game's interfaces (src/debug/capture_debug.lua);
--   optionButtons: how the game's dialogue box is laid under our windows (src/debug/option_buttons_debug.lua);
--   reader: the debug controls on the Settings page (src/debug/reader_debug.lua).

return {}
