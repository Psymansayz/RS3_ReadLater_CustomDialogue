-- The game's document interfaces read generically by capture (src/game/capture.lua, Documents): scrolls,
-- letters, notes and the like, with no known layout, as { [interfaceID] = true }. Books with a known
-- layout (BOOK_BIG) are capture's own specs, not listed here.
--
-- Generated data: the debug build scans id.Interface for document words (src/debug/capture_debug.lua,
-- documentScan) and prints, as a table like this one, every interface it finds that isn't here. Paste
-- those in; the release only loads this list. Names are comments: the release never reads one.
return {
    [220] = true, -- MESSAGESCROLL
}
