-- The next page arrows of the document windows read generically (src/game/capture.lua), by the game's names:
-- interface name -> its arrow parts' names (the part of "PARCHMENT_SCROLL__NEXT_PAGE" after the "__"). While
-- one shows, the book has pages not read yet. Found during development: a debug build lists each document
-- window's parts when it first opens ("document <NAME> parts: ..."); add the arrow's name here. (BOOK_BIG has a
-- known layout of its own, arrow included.)
return {
    FT3_DOSSIER = { "NEXT_LAYER" }, -- (shown on every page but the last, with its back button from the second)
    BOOK_INDEXED = { "RIGHT_ARROW" }, -- (Captain Dulcin's Journal; seen shown on its index page)
}
