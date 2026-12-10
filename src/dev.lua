-- The place where debug builds hook into the plugin's modules. A release build has no src/debug folder, so this table
-- stays empty and every check for a hook (such as `if Dev.log then`) simply skips the debug work. In debug builds,
-- src/debug/debug.lua fills it in with a console logger and the debug helpers for capture, the dialogue box and the
-- Settings page.

return {}
