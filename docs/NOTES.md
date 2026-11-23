# Read Later: developer notes

Background that was too long for code comments: how the code is laid out, what's been learned about the
game's plugin API, measurements, and problems that are still open.

## Layout of the code

| Folder | What it holds | Review |
|---|---|---|
| `src/game/` | Reads from the game: the dialogue boxes (`capture`, with `interface_text` for reading interfaces, `dialogue_heads` for their chat heads, `option_picks` for which option was picked, `box_state` for whether a box is on screen), books (`documents`), chatbox dialogue (`chatbox`), cutscenes (`cutscene`), the game's dialogue style (`dialogue_style`), the game's dialogue buttons moved under our windows (`option_buttons`, with `rects`), Quest Helper's highlights (`quest_helper`), the player (`player`), and the game's constants by name (`game_ids`). The game's components are read directly where they're known to exist; `pcall` guards only what can fail. | Depends on the game's interface ids and behaviour (by the game's names, seen in game). |
| `src/data/` | Saved state and fixed data: `history`, `settings` (with `fonts`, the font families), `delayed_save`, text cleaning (`text_clean`), the options boxes' prompts (`option_prompts`), and the document windows and their arrows (`document_windows`, `document_arrows`). | |
| `src/ui/` | The plugin's own windows. `reader.lua` holds the window, tabs and public API; it is split by feature into `reader_state` (the shared `State` table and helpers), `flow` (text layout), `dialogue_tab`, `books_tab`, `settings_page`, `search_bar`, `search_text`, `name_colours`, `dialogue_flash`, `window_sizes` (the windows' smallest sizes), `active_window` (the current dialogue's own window, with `native_plus` and `banded_sprite`) and `pass_through` (the game's box laid under a window, and clicks let through to its buttons). There are also `chat_heads` (with `head_view`) and `window_style` (shared window behaviour: the layer, opaque windows, invisible panels, click-through; PrettyUI 1.4.0 does the lock, transparency, showing and hiding). | |
| `src/debug/` | Debug-only tools: logging, the interface probe, and debug settings. | Never on `main`. |

### Style

The code follows the `rsplugin` skill (the user's rules for every plugin): nothing runs every frame unless
it must; the plugin's own components and data are trusted (`pcall` only round the game's components, its
variable, font, sprite and cursor tables, PersistentDB, and making a PrettyUI window); ids are preferred to
names, and name-derived data is made static when it is stable or costly to derive (the two name scans here,
document interfaces and continue buttons, run once over a few hundred names and the set changes with game
updates, so they stay at runtime); dev-only code stays on `dev`. `main.lua` catches an error once per
event handler and prints each distinct message once.

What runs every frame (`Event.Draw` in `main.lua`): the look for the dialogue box on screen, only in the 8 frames
after a server tick (the game shows and changes its boxes on a tick, seen in game) and while a box is up (it can go
at any frame); it's kept in `BoxState`, shared by the option buttons, the chat heads, the current dialogue window and
the tab flash. The read of that one box while it's up (the options box by its option parts, where the game names
them), and once more as it goes; the server tick only counts the dialogue's quiet time. The reader's
tick (the replace lock, the current dialogue window, the dialogue flash and chevron clipping while there's something
to do, the game's box and buttons under the window while a box is up, pending renders of what's on screen, and the
cutscene hiding when what it depends on changes); delayed jobs (`Later`), and the chat heads' tick.

### Debug builds

`main.lua` has `local DEBUG = true`. When it's on, `src/debug/debug.lua` installs a `debug` hook table on
each module (`Capture.debug`, `OptionButtons.debug`, `ChatHeads.debug`, `WindowStyle.debug`, `Reader.debug`).
Modules call their local `log()`, which does nothing when no hook is set.

The release (`main`) has no `DEBUG` flag and no `src/debug/`: `main.lua` differs between the branches there,
so edits to it are applied to each. (At the time of writing `main` still carries both; stripping them is
open.) 

## Workarounds

Code that works around a quirk of the game or of PrettyUI is marked with a `Workaround:` comment. List
them all with:

```
grep -rn "Workaround:" src main.lua
```

The main groups:
- **Game interfaces** (`src/game/`): boxes the game opens without showing them; options boxes laid out
  again after their text arrives; continue buttons a plugin can't identify; the game moving its boxes back
  into place.
- **PrettyUI** (`src/ui/`): resize handles and title drag areas that are siblings of the window; the title
  bar is fixed at 32 high; the categories' headers are 20 high; checkbox rows are one line; slider ranges
  are set only when the slider is made; extra hook listeners on PrettyUI controls don't fire.
- **Engine**: no `os` library; PersistentDB stores numbers as 32-bit floats; model rotation can't be read
  or set; the camera type has a different name from the docs; canvases aren't clipped by scroll areas.

## Game interfaces (found with src/debug/probe.lua)

| Interface | Id | Components |
|---|---|---|
| CHAT_V2_LEFT (NPC line) | 1184 | 4 speaker, 10 text, 8 head model, 15 continue button |
| CHAT_V2_RIGHT (player line) | 1191 | as 1184 |
| CHOICE_V2 (options) | 1188 | 3 title (a dynamic child). Each option has five same-sized components (8-12, 13-17, ...). |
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

The reader's defaults copy the game's native dialogue box:

| Part | Font | Colour |
|---|---|---|
| Text | `NOTOSANS_12` | black |
| Speaker | `CINZEL_12PT_BOLD` | `F0BE79` |
| Options | `MUSEO_SANS_11PT` | `E3D7CF` |

The background is `CCBA9A` (`activeBackground`).

## Window sizes

- **PrettyUI 1.2.0 window frame:**
  - 32-high title bar, 8-wide borders, 16-wide corners;
  - the tab row is 42 high and starts 4 below the title bar;
  - the close button is 20 square, 8 from the right edge and 7 down.
- **Window the dialogue is picked in** (`WindowSizes.minHeightFor`, src/ui/window_sizes.lua), with "replace native dialogue UI" on:
  - minimum height 121: the game's box needs 113, plus the 8-unit border;
  - the reader also adds its tab row;
  - any shorter, and the game's option buttons overlapped and stopped taking clicks.
- **Current dialogue window:** its header is truncated to one line, so it never grows past the minimum.
- **Box placement:** the game's box laid under a window starts a few units below the window's top
  (`BOX_TOP_INSET`). From the very top, its frame showed as a thin line above the window's border.

## Continue arrow (Flow:Chevron)

The ">" beside the dialogue waiting to be continued is drawn on a canvas, so it scales to any size.

- **Shape:**
  - Each arm is a filled parallelogram. Slanted lines look jagged and leave a notch where they meet.
  - The arms share the point.
- **Colour:**
  - The game can't shade triangles, so the shape is cut into narrow upright strips, each one colour.
  - The colour runs from `9D7736` at both ends to `FAD794` just left of the middle.
- **Outline:**
  - The whole ">" is drawn black first, then the gold over it, shrunk in by `OUTLINE`.
  - The game draws slanted edges as hard steps, so a ">" `FADE` units larger is drawn behind it in
    see-through black, each unit out fainter.
- **Triangles:**
  - See-through pieces are fanned from one corner, since overlapping see-through triangles show darker.
  - Solid pieces are fanned from two corners, so there's no seam inside them.
- **Clipping:** canvases aren't clipped by the scroll area, so every piece is cut to the visible part of
  the page each frame (`Flow:ClipChevron`).
- **Size and position:**
  - In "native in reader" mode (replace native UI on, current dialogue window off), it is 5 lines tall,
    or the panel's height if that's less. It sits at the bottom of the panel, or the top with "newest at
    top".
  - In the current dialogue window, it is centred vertically.

## Open problems

### Books dropdown doesn't follow the opened book

The Books tab shows a new book's text, but the dropdown (PrettyUI ComboBox over `ui.ComboField`) keeps
showing the old title. These fixes were tried and reverted:
1. Re-selecting by position.
2. `Select(id, true)` with a suppress flag, which caused an endless flip between two books.
3. Checking `root.selectedLabel`.
4. Filling the game's combo directly.
5. Retrying a few frames later.
6. `root:Select(id, true)` with a guard against stray events.

The current approach covers the closed box with our own title text (`titleCover`). One idea not tried
yet: recreate the combo box with the book already selected.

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

"Replace native dialogue UI" doesn't work with the game's full-screen dialogue boxes:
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
