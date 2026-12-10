-- The game interfaces for books, scrolls, letters and notes that src/game/documents.lua reads. The list was built
-- from interface names containing document words, and a debug build reports new candidates after a game update.
-- Listing a window that isn't really a document is harmless, because reads with too little text are never saved.
return {
    -- Windows that many items open, which are watched every server tick.
    common = {
        "BOOK_BIG",
        "RAND_BOOK",
        "BOOK_INDEXED",
        "MESSAGESCROLL",
        "MESSAGESCROLL_EXTENDED",
        "RAND_JOURNAL_INTERFACE",
    },
    -- Windows that only come up once or twice, mostly in quests, which are looked for only while the Books tab's
    -- scan is on.
    scanned = {
        "FT3_DOSSIER",
        "BLAST_FURNACE_PLAN_SCROLL",
        "CHAMPIONS_SCROLL",
        "OWEN1_SPELLBOOK2",
        "MAH4_FORT_LETTER",
        "BRUT_FOUND_DOC",
        "HUNDRED_SUBQUEST_JOURNAL",
        "GLO3_BOLRIES_DIARY",
        "LETTER_LJ",
        "WOM_SCROLL",
        "LOST_TRIBE_SYMBOL_BOOK",
        "MESSAGESCROLL2",
        "SLISKE1_LETTER",
        "CATCON_ENGINEER_LETTER",
        "SLISKE1_NOTEBOOK",
        "SUROK_LETTER1",
        "SUROK_LETTER2",
        "OLAF2_ULRIC_PARCHMENT",
        "QUESTSCROLL_VER3",
        "GLOMEM_DIARY_PAGE",
        "THE_FEUD_SCRAP_PAPER",
        "QUESTSCROLL_VER3_BIG",
        "SCROLL_GODFATHER",
        "TZHAAR3_NOTE",
        "KINGS_LETTER_V2",
        "ELEM2_MAINTENANCE_SCROLL",
        "MESSAGESCROLL_HANDWRITING_V2",
        "BARBASSAULT_SCROLL_PL1_B",
        "BARBASSAULT_SCROLL_PL2_B",
        "CONTACT_SCROLL_BLOOD",
        "PENG_CLOCKWORK_BOOK_INTERFACE",
        "QUEST_WENDLE_SECRETS_DEDUCTION_NOTES",
        "QIP_SOA_VARROCK_HERALD_NEWSPAPER",
        "MOM2_SCROLL_OF_THE_DEAD",
        "DND_SUMMON_BOOK",
        "KR_SCRAP_PAPER",
        "POG_BOLRIES_DIARY",
        "PARCHMENT_SCROLL",
        "KEN_KENT_NOTE",
        "DILLO_TZHAAR_NUMBER_SCROLL",
        "SIDEBOOK",
        "MAH3_TUNNELS_STONE_TABLET4",
        "GENERALJOURNAL_SCROLL",
        "MAH3_TUNNELS_STONE_TABLET3",
        "MAH3_TUNNELS_STONE_TABLET",
        "MAH3_TUNNELS_STONE_TABLET2",
        "QUEST_OUT0_SUBQUEST_JOURNAL",
        "CONQ_SCROLL_OVERLAY",
        "MYQ5_LETTER",
        "MYQ5_LETTER_OTHERSIDE",
        "MYQ5_DRAKAN_DIARY",
        "MYQ5_DRAKAN_DIARY2",
        "FMC_BOOK",
        "QUEST_NECROMANCY_CITY_BAND_SUBQUEST_JOURNAL",
        "AIF_MESSAGESCROLL",
        "OZAN1_SCROLLS",
        "QUEST_JOURNAL",
        "Q200_SUBQUEST_JOURNAL",
        "BLANK_SCROLLING_MODAL",
    },
    -- Per-window details: layouts read part by part, next page arrows, sheets read right side first. Every other
    -- window is read generically.
    layouts = {
        -- The big book layout, described by the names of its parts.
        BOOK_BIG = { parts = { title = "MAINMODAL_WINDOW_BORDER", pageNumbers = { "PAGENUM_RIGHT", "PAGENUM_LEFT" },
            firstLine = "LINE2A", lastLine = "LINE1F" }, nextPage = "RIGHT_ARROW" },
        -- The same layout with its title in a label of its own.
        RAND_BOOK = { parts = { title = "BOOK_TITLE", pageNumbers = { "PAGENUM_RIGHT", "PAGENUM_LEFT" },
            firstLine = "LINE1A", lastLine = "LINE1V" }, nextPage = "RIGHT_ARROW" },
        -- Indexed books: the chapter buttons show only on the index pages, and the button back to the index, which
        -- says "Index", on every page.
        BOOK_INDEXED = { nextPage = "RIGHT_ARROW", indexButton = "JUMPINDEX",
            chapterButtons = { prefix = "BUTTON", count = 30 } },
        -- A dossier whose sheets are read from the right side first.
        FT3_DOSSIER = { rightFirst = true },
    },
}
