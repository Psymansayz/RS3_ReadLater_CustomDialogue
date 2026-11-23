-- The "next page" arrows of the generic document windows, by interface name, which show that a book still has unread
-- pages. A debug build lists each document window's parts when it first opens, so new arrows can be added here.
return {
    FT3_DOSSIER = { "NEXT_LAYER" },
    BOOK_INDEXED = { "RIGHT_ARROW" },
    -- These come from the parts' names and haven't yet been seen hiding on a last page.
    LOST_TRIBE_SYMBOL_BOOK = { "LOST_TRIBE_RIGHT_ARROW" },
    SLISKE1_NOTEBOOK = { "SLISKE1_TURN_PAGE_RIGHT" },
    DND_SUMMON_BOOK = { "NEXT_LAYER" },
    NXTWT_BOOK = { "RIGHT_ARROW" },
    SIDEBOOK = { "PAGEPLUS" },
}
