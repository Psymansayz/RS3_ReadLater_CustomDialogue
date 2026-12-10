# Read Later: developer notes

Background that was too long for code comments: how the code is laid out, what's been learned about the
game's plugin API, measurements, and problems that are still open.

## Terms

The code and its comments use one name for each thing:

| Term | Meaning |
|---|---|
| dialogue box | One of the game's own boxes (`src/game/dialogue_boxes.lua`): a speech box, a message box (messages and items), an options box, or a cutscene's subtitles. |
| part | A named component of a box (its text, its continue button), looked up by the game's name and held as a static id. |
| component | One of the game's or PrettyUI's interface components. |
| on screen / read | A box is on screen as soon as the game shows it (`BoxState.onScreen`), and read once capture could read its text (`BoxState.readInterface`); it can be on screen a while before it is read. "Up" means on screen. |
| line, role | A line of dialogue. Its role is `npc`, `player`, `narration` (the story told with no speaker), `message` (the game telling the player something) or `options` (an options box, with its prompt as the text). `source` is only set for `subtitle` and `chat` lines. |
| prompt | What an options box asks above its options. |
| conversation | The lines grouped together. It is in progress while its box is up, joinable while new dialogue would still be added to it, and not ended while either holds or its chatbox scene goes on. Only an ended conversation is saved or pruned. The current conversation is the one new lines go to. On the Dialogue tab a conversation is ongoing while lines can still be added to it: it is in progress, or its chatbox scene goes on. |
| scene | A run of chatbox dialogue (`chatbox.lua`). A cutscene is always called a cutscene. |
| book, document | A document is one of the game's windows (`documents.lua`); a book is what is saved from it, with pages. `openedFrom` is the item or object it was opened from. |
| reader | The main window, with its Dialogue, Books and Settings tabs. |
| separate window | A tab's own window, when its setting is on (a PrettyUI NIS panel). |
| custom dialogue box | Our own dialogue box (`custom_box.lua`, `State.customBox`), in the "custom" and "nativePlus" modes. |
| our window, target | Whichever of those three the dialogue is picked in (`State.targetWindow`); the game's box is laid under it. |
| replacing, stands in | The mode replaces the game's box (`Settings.replacing`); the conversation, panel or box shown in its place stands in for it. |
| chat area | The game's container holding a dialogue box, which is what gets laid under our window. |
| panel | A conversation's panel on the Dialogue tab, or a chat head panel. Never a separate window. |
| side | The NPC's or the player's half of a box: its chat head panel, or its head ring in Native +. |
| pickable | Options that can be picked in our window now. |
| view, render | A view is something rendered again when it changes: the Dialogue tab, the Books tab, the custom dialogue box. |
| reading place | Where the player has scrolled to on the Dialogue tab, kept while it is rendered again. |
| page | A PrettyUI page a tab is built on (`tabPage`), or a book's page. |
| rectangles in `pass_through.lua` | `windowRect` is our window's rectangle, `scrollArea` the page's scroll area, `boxBounds` where the game's box goes, `optionArea` the component an option is clicked on, and `clickRects` the rectangles clicks are let through. |
| onFrame, onServerTick | Work done every frame, and every server tick (about 0.6 s). |
| camelCase / PascalCase | Our own functions are camelCase; a PascalCase call is PrettyUI's or the game's. |

## Layout of the code

| Folder | What it holds | Review |
|---|---|---|
| `src/game/` | Reads from the game: the dialogue boxes (`capture`, with `dialogue_boxes` listing each box and its parts by the game's names, `interface_text` for reading interfaces, `dialogue_heads` for their chat heads, `option_picks` for which option was picked, `box_state` for the box on screen and what capture read in it), books (`documents`), chatbox dialogue (`chatbox`), cutscenes (`cutscene`), the game's dialogue buttons moved under our windows (`option_buttons`, with `rects`), Quest Helper's highlights (`quest_helper`), the player (`player`), and the game's constants by name (`game_ids`). The game's components are read directly where they're known to exist; `pcall` guards only what can fail. | Depends on the game's interface ids and behaviour (by the game's names, seen in game). |
| `src/data/` | Saved state and fixed data: `history`, `settings` (with `fonts`, the font families, and the game's full-screen dialogue option), text cleaning (`text_clean`), the options boxes' prompts (`option_prompts`), and the document windows with their layouts (`document_windows`). | |
| `src/ui/` | The plugin's own windows. `reader.lua` holds the window, tabs and public API; it is split by feature into `reader_state` (the shared `State` table and helpers), `flow` (text layout), `dialogue_tab` (with `continue_arrow`), `books_tab`, `settings_page` (both with `page_controls`, for changing a PrettyUI page after it is made), `search_bar`, `search_text`, `name_colours`, `reader_flash` (flashing the tab or arrow that leads to new dialogue or book pages), `window_sizes` (the windows' smallest sizes), `custom_box` (the custom dialogue box, with `native_plus`, `stand_in_options` (the option buttons every stand-in draws) and `banded_sprite`) and `pass_through` (the game's box laid under a window, and clicks let through to its buttons). `src/later.lua` runs delayed jobs: saves, rebuilds, search box closing, cache clean-up. The three tab modules have one shape (`build(page, search)`, `forget()`, `render()` for Dialogue and Books, their flow or scroll state in `State.flows`), so `reader.lua` builds, forgets and draws them by looping over its tab list; a page's place is restored on the next frame with `Flow.scrollNextFrame`, and a page laid out again (a new line followed at the newest end) is scrolled in the same frame too (`Flow:scrollNow`), so no frame shows the taller content at the old scroll position. There are also `chat_heads` (with `head_view`) and `window_style` (shared window behaviour: the layer, opaque windows, invisible panels, click-through; PrettyUI 1.4.0 does the lock, transparency, showing and hiding). | |
| `src/debug/` | Debug-only tools: logging, the interface probe, and debug settings, hooked in through `src/dev.lua` (empty without them). | Never on `main` (`src/dev.lua` is). |

### Style

The code follows the `rsplugin` skill (the user's rules for every plugin): nothing runs every frame unless it must;
the plugin's own components and data are trusted (`pcall` only round the game's components, PersistentDB writes,
making a PrettyUI window, and each event handler); ids are preferred to names, and name-derived data is made static
when it is stable or costly to derive (the two name scans here, document interfaces and continue buttons, run once
over a few hundred names and the set changes with game updates, so they stay at runtime); dev-only code stays on
`dev`. `main.lua` guards each event handler, and each step of the tick and frame handlers, printing each distinct
error once.

What runs every frame (`Event.Draw` in `main.lua`), in order: delayed jobs (`Later`), so work asked for during a
frame waits for the next one; then `Capture.onFrame`, the look for the dialogue box on screen, only in the 8 frames
after a server tick (the game shows and changes its boxes on a tick, seen in game) and while a box is up (it can go
at any frame); it's kept in `BoxState`, shared by the option buttons, the chat heads, the custom dialogue box
and the tab flash. Then the read of that one box while it's up (the options box by its option parts' text, where the
game names them, and only until its options are taken or in the frames just after a tick, as the game changes an
options box only by rebuilding it; their places are read only on a click), and once more as it goes, which records
what it found in `BoxState` (a box on screen it can't read yet is still laid under the window, for its first 5
seconds) and tells the chat heads what changed (`Capture.onHeadsChanged`, told only while a box is up and its heads' values
differ from the last change, kept as flat values so an unchanged frame makes no tables); a line already taken is
compared field by field, with no signature string made (options boxes, reread only near a tick, compare a
signature). Then the reader's frame step (the replace lock, the custom dialogue box, the dialogue flash while there's
something to do, the game's box and buttons under the window while a box is up (placed when our window or lines
change, and otherwise checked only in the frames after a server tick, as the game never moved its box between ticks
in play), pending renders of what's on screen; a cutscene hides and shows the windows when it starts and ends,
`Reader.cutsceneChanged`, and when a box comes or goes during one), and last
the chat heads' frame step. On the server tick, capture only counts ticks (for quiet time, key picks and subtitle gaps).

### Debug builds

`main.lua` has `local DEBUG = true`. When it's on, `Debug.install()` (`src/debug/debug.lua`) fills the one table
of debug hooks, `src/dev.lua`, once the modules are loaded: `Dev.log(message)` (a console line, `[read_later] `
first; dev logs put their tag first, `TAG|...`), and a table per module that needs more than a log: `Dev.capture`
(capture's and documents' interface dumps: layouts and document parts, plus DOCLAYOUT and LABELNAMES, which stay
off until `logLayouts` or `logLabelNames` at the top of `src/debug/capture_debug.lua` is set), `Dev.optionButtons`
(`showMoved`) and `Dev.reader` (the debug controls on the Settings page). Every use looks its hook
up where it would run, `if Dev.log then Dev.log(...) end`, so with no hooks set (a release build) no message is
built and nothing runs. `src/dev.lua` itself ships on `main`: it is an empty table there.

The release (`main`) has no `DEBUG` flag and no `src/debug/`: `main.lua` differs between the branches there,
so edits to it are applied to each. (At the time of writing `main` is older: it has no `src/dev.lua` and still
carries both; stripping them is open.)

## Workarounds

The main groups:
- **Game interfaces** (`src/game/`): boxes the game opens without showing them; options boxes laid out
  again after their text arrives; continue buttons a plugin can't identify; the game moving its boxes back
  into place.
- **PrettyUI** (`src/ui/`): resize handles and title drag areas that are siblings of the window; the title
  bar is fixed at 32 high; the categories' headers are 20 high; checkbox labels wrap only with `maxLines`; slider ranges
  are set only when the slider is made; extra hook listeners on PrettyUI controls don't fire.
- **Engine**: no `os` library; PersistentDB stores numbers as 32-bit floats; model rotation can't be read
  or set; the camera type has a different name from the docs.

## Game interfaces (found with src/debug/probe.lua)

| Interface | Id | Components |
|---|---|---|
| CHAT_V2_LEFT (NPC line) | 1184 | 4 speaker, 10 text, 8 head model, 15 continue button (CLICK_CONTINUE); 11-14 the button's art: CLICK_CONTINUE_BUTTON, _ON, _OVER, _HIT (pressed: its sprite shows) |
| CHAT_V2_RIGHT (player line) | 1191 | as 1184 |
| CHOICE_V2 (options) | 1188 | 3 title (a dynamic child). Each option has five same-sized components (8-12, 13-17, ...): OPTION_1 (the button), OPTION_1_ON, _OVER, _HIT (pressed), OPTION_1_TEXT; its text label is OPTION_TEXT_1. The option buttons are found by these names. Seen in game: CHOICE_V2, CHOICE_V2_OVERLAY and CHOICE_V2_FREM
name OPTION_1-5 and OPTION_TEXT_1-5 (FREM has OPTION_n_HIT only for 1-4); CHAT_V3_CHOICE and MULTICHOICE name none.
A box without named buttons (MULTICHOICE; the full-screen box is never replaced) stays in its own place, and one
whose options don't match its buttons within 3 seconds is given back to the game. A pick, by key or click (on the game's box or on a button moved under the reader), is read from the _HIT layer showing; only boxes without pressed layers take it from the click's text or row (`OptionPicks`). |
| CHAT_V2_PAIR | 1187 | two heads, no speaker label |
| MESBOX_V2 / OBJBOX_V2 / OBJBOX_OVERLAY_V2 | 1186 / 1189 / 1190 | 1189: continue button 20 |
| CHAT_V3 / CHAT_V3_CHOICE / CHAT_V3_OVERLAY (full-screen) | 327 / 387 / 416 | 387: 8 prompt, 19 player name, 22 options |
| BOOK_BIG | 960 | 79 title, 77/78 page numbers, 30-59 lines, 75 next page arrow |
| MESSAGESCROLL | 220 | read generically |

Game variables (read by name through `var.VarPlayer`; `Event.VarTransmit` changes are compared by id, the
ids resolved once from `id.VarPlayer`):
- `OPTION_TOGGLE3` bit 23: "use full screen dialogue boxes" (values seen: 8397073 <-> 8465).
- `TOPLEVEL_V2_SKINS_VARP`:
  - bit value 2 is the interface lock (25 unlocked, 27 locked);
  - bit value 16 is "click-through chatbox" (9 <-> 25).
- `TOPLEVEL_V2_TRANSPARENCY`: 0 to 255.
- `CHAT_V3_UPDATE_INTERFACE` (id 8180): set as a dialogue box changes (not read now: the per-frame scan finds the
  boxes).

## The game's dialogue box style

The game's native dialogue box (the custom dialogue box's defaults borrow its text colour, title gold and background):

| Part | Font | Colour |
|---|---|---|
| Text | `NOTOSANS_12` | black |
| Speaker | `CINZEL_12PT_BOLD` | `F0BE79` |
| Options | `MUSEO_SANS_11PT` | `E3D7CF` |

The background is `CCBA9A` (`boxBackgroundColour`).

## Window sizes

- **PrettyUI window frame:**
  - 32-high title bar, 8-wide borders, 16-wide corners;
  - the tab row is 42 high and starts 4 below the title bar;
  - the close button is 20 square, 8 from the right edge and 7 down.
- **Window the dialogue is picked in** (`WindowSizes.minHeightFor`, src/ui/window_sizes.lua), while the game's box is replaced:
  - minimum height 121: the game's box needs 113, plus the 8-unit border;
  - the reader also adds its tab row;
  - any shorter, and the game's option buttons overlapped and stopped taking clicks.
- **Current custom dialogue box:** its title takes at most `Flow.TITLE_LINES` (2) lines, like the other titles, and
  with the game's box under it only as many as leave room for the text, so the window never has to grow past the
  minimum; the title's text component cuts a longer one short (`maxLines`).
- **Box placement:** the game's box laid under a window starts a few units below the window's top
  (`BOX_TOP_INSET`). From the very top, its frame showed as a thin line above the window's border.

## Continue arrow (src/ui/continue_arrow.lua)

The arrow beside the dialogue waiting to be continued is the game's own sprite, `BUTTON_ARROW_DIALOGUE_NEXT` (the
full-screen dialogue box's, 64x64 there), so no shape is drawn by the plugin.

- **Look:** half see-through (`alpha` 0.5), and made before the panel's text, so it's drawn behind it. No room is
  kept for it: the text takes the panel's whole width, and the windows' smallest width doesn't count it.
- **Resizing:** a page is laid out again only a moment after its window is resized (`State.RENDER_INTERVAL`), so
  the arrow is anchored to the right edge of the scroll area's content (`Flow:keepRight`, applied in `Flow:finish`
  once the scrollbar's share of the width is known), which PrettyUI moves at once. The panel and its text follow
  at the next layout. A height-only resize that shows or hides the scrollbar moves it 18 across till then.
- **Clipping:** a sprite on the page is cut off by the scroll area like the panels' icons, so nothing is done per
  frame (the old canvas arrow had to be cut to the view every frame).
- **Size and position:**
  - With the Dialogue box set to "In the reader", it is 3 lines of text tall and
    as wide, or the panel's height if that's less. It sits at the bottom of the panel.
  - In the custom dialogue box, it is centred vertically.
- **Showing and hiding:** on the Dialogue tab, a panel that can show the arrow (the dialogue in progress, continued
  there) always has it, hidden while the game's continue button is away. The button comes and goes about twice a
  line, so `BoxState.onContinueChanged` only shows or hides it (`ContinueArrow.matchContinueButton`) instead of drawing the
  tab again; the tab is drawn again only if the options drawn in it can no longer be picked. The custom dialogue
  box makes its arrow the same way, but is still drawn again.
- If the game doesn't know the sprite's name, no arrow is shown.

## Dialogue tab panels (src/ui/dialogue_tab.lua)

The tab shows the oldest conversation at the top and the newest at the bottom, and follows the bottom while the
player is there. (A "Newest at the top" setting was removed.) Each render reuses the panels that didn't change,
found by a key of everything a panel is drawn from (`keepKey`), and moves them into place in `DialogueTab.render` (the
first panel goes in with no gap above it). Panels beside a separate window's search button and the welcome panel
are always made again.

The conversation in progress isn't made again for each new line: its key leaves out the lines, and its panel keeps
its layout (the "writer": the lines drawn, the labels added, the last speaker, the lines' end) so the next render
adds only the new lines at its end, grows its background and places the arrow again. Its icons are
made before its lines, so the lines are always the end of its components. It is made again when its lines changed
other than by new ones at the end: `History.lineChanged` (a pick, a line named late) and dropping the
oldest line both bump `History.revision` without adding a line, so the revision is compared with the line count.
Options whose look can change without their line changing (pickable here or not) record their look, and the panel
is made again if any look changed. tests/test_dialogue_append.lua
checks that each new line makes only its own labels and that the result matches drawing the tab whole.

## Open problems

### Books dropdown doesn't follow the opened book

The Books tab shows a new book's text, but the dropdown (PrettyUI ComboBox over `ui.ComboField`) kept
showing the old title: its closed box doesn't show a selection made by code. These fixes were tried and
reverted:
1. Re-selecting by position.
2. `Select(id, true)` with a suppress flag, which caused an endless flip between two books.
3. Checking `root.selectedLabel`.
4. Filling the game's combo directly.
5. Retrying a few frames later.
6. `root:Select(id, true)` with a guard against stray events.

Covering the closed box with our own title text (`titleCover`) came next. It has been replaced by the idea
not tried before: the dropdown is made again with the shown book selected as it's made (`BooksTab.render`,
with `PageControls.replace`, as the Settings page's Dialogue box menu already does), whenever its entries
change or its selection isn't the shown book. Checked in game: it works.

Making a control on a PrettyUI page lays the page's own controls out again, which sets the page's content
height to theirs (here only the dropdown's) and cuts its scroll to fit. Done after the book's text was laid out,
it left the book with no scrollbar, at its top (seen in game, most plainly as the Books tab moved to its own window
and back). So the dropdown is made first, the flow's height set after it (`Flow:finish`), and the book put back
where it was scrolled to (tests/test_book_scroll.lua).

### Books saved twice, and the Fairy dossier never complete

Two causes, both seen in the saved books:
- A generic document window's own title (dynamic child 0.14) can show a tick after its text. Its first pages were
  saved under the item's name meanwhile ("Captain Dulcin's journal" beside "Captain Dulcin's Journal", "Construction
  guide" beside "Guide to Player-Owned Housing", each from one item). Pages saved under a stand-in title (the item's
  name or the first line) are remembered while the window is open; if its own title then shows, they are taken back
  out (`History.removePage`, by their exact paragraphs, deleting the stand-in book once empty) and saved again under
  that title. After a later interface update the title came with the text every time it was logged (frame by frame,
  2026-12-10: BOOK_INDEXED, BOOK_BIG, RAND_BOOK), so this is now only a safety net; it replaced a general rename that
  merged books and moved parts. Books already saved twice stay so: delete the stray one.
- A document window still shows the page it was left on when it opens, until the game fills it a tick later (seen
  with FT3_DOSSIER: its last sheet, then its first with no click between). Read, that view numbered the dossier's
  last sheet as its first pages, so it never counted as complete; a window's first view is now skipped.

### Pages without page numbers

Many documents show no page numbers. Such a page used to be saved as page 0, so each new view replaced the last,
and only the Fairy dossier numbered its sheets as first seen while open (which started again each time it opened,
so a sheet seen first on a later opening took a number already used). Now Documents reports such a page with no
number, and `History.setBookPage` adds it after the book's pages unless the same paragraphs are already saved in
that part, in which case that page is kept. A numbered page still replaces the page of its number. Two sides of a
sheet without numbers are still joined into one page first. A book of just its first page shows no "Page 1" label.

### Which document windows are watched

Most of the 60-odd listed document windows come up once or twice, in quests. Looking for every one of them on every
server tick cost about 66 interface lookups per tick for windows that are almost never open. So only the common ones
are watched every tick (`common` in `src/data/document_windows.lua`, which also holds the layouts of the windows
read part by part). The rest are looked for only while the Books tab's scan (the magic book beside its search) is
on. The game gives plugins no way to list the open interfaces, so the scan still goes through the list. It goes on
until it reads a document, however many clicks that takes (the click opening the book among them), and then until
the player clicks something outside the document, the same click that ends a conversation (a click inside any listed
document window, such as a page arrow, doesn't count), or the document closes. The scan then turns itself off and
the book goes back to its inactive sprite. Turning the scan off, by hand or by itself, also stops reading a window
that only the scan looks for. RAND_BOOK stays loaded with nothing in it (seen in game), so it is usually the window
being watched; an empty window is looked past soon after a click and all through a scan. A click inside a document
window also keeps what the document was opened from: the Fairy dossier has no title, so a page turned before the
scan found it used to leave it nameless, and it wasn't saved. Whether a book has been read to the end is told only
for the common windows that list a next page arrow (the three book windows: BOOK_BIG, RAND_BOOK and BOOK_INDEXED):
the rare ones come in too many layouts, many without page numbers, to tell reliably, so they are never marked
incomplete. A common window whose next page arrow the game no longer names is still read (by its layout, if it has
one) but is never marked incomplete either. Documents are read once per tick only: some windows skip pages that are
clicked through too fast, which no reading speed can catch, so reading every frame wasn't worth it. A scan is
usually started after the document is open, so the document is named after the last thing acted on, however long ago
that was.

### Dragging over higher layers (GitHub issue #1)

When a window is dragged or resized and the mouse passes over an element in a higher layer, the window
stops following the mouse. A tracking fix was tried and reverted.

### Click-through with a scrolling wheel

A page can't let clicks through to the game and also scroll with the wheel, because the game has one
switch for both. Copying the chatbox's own setup didn't help:
- the chatbox's text area has `clickthrough = true` and `enabled = false`;
- given the same settings, a plugin window still zooms the camera on the wheel.

Component properties can't be listed: `pairs` on a component errors.

### Full-screen dialogue boxes

Replacing the game's dialogue box doesn't work with the game's full-screen dialogue boxes:
- the full-screen options box picks by mouse hover over its own rows;
- hover never reaches the game's rows through a plugin window.

Plugins can't change the game's setting, because var properties are read-only.

### PrettyUI hooks

A second listener (with its own id) added to one of PrettyUI's own controls never fired. To react to a
click on a PrettyUI control, lay a layer of our own over it instead.

### Chat heads' shadow when turned (GitHub issue #2)

Our chat heads are turned by moving the camera round them, because a plugin can't turn the model. The
game turns the head itself, so its light stays in front of the face. Ours stays put, so a head looking
left shows its shadowed side.

Changing the model's light had no visible effect in game:
- the light's direction, through `environment.sunDirection` and through `SetLighting`;
- its strength, through `ambient` and `contrast`.

The game reads back every value exactly as set, but the head looks the same. A head's light as made
comes from (-50, 10, -50), with ambient 0.9 and contrast 1.4.
