# Read Later: hand-off

Committed on `dev` only (never on `main`). The state of the work, what is tested, what is open, and the
history of each review round below it, oldest first. Last updated 2026-12-10.

## Now (2026-12-10)

- `main` and `dev` are the same branch from 2026-12-10 (user's choice): main was merged into dev keeping dev's
  files (`git merge -s ours main`), then main fast-forwarded to dev. Work on dev, then fast-forward main
  (`git push origin dev:main`, or `git branch -f main dev` and push both). Both carry tests/, docs/, tools/ and
  this file.
- Official releases get their own branch (`release/<version>`), cut from main. A release branch needs, unlike
  dev: plugin.json's PrettyUI dependency pinned to its mod.io id (6398181 or newer; dev's points at the local
  prettyui folder), src/debug and the DEBUG lines removed, and probably tests/, docs/, tools/ and this file
  removed. See "Open" (release blockers).
- Offline: 69 of 69 tests pass, luacheck clean, no line over 120.
- The user checked the history save rework (8b2d67c) and the targeted simplifications (880a197) in game during
  development (2026-12-10). The list in the last section, "2026-12-10", is what those changes touch.
- No temporary dev logs are in the code.

## Branches and uncommitted work (2026-11-02 to 11-17, historical)

- `dev` (on disk, what the game loads): HEAD 075c259. The 2026-10-31 review commits (0cb4055 onwards) have
  now been run in game a few times (2026-11-01/02 logs): dialogue capture, chat heads, the current dialogue
  window and box placement all worked. The checklist further down has the parts not yet tried.
- `main`: the release, last updated 2026-10-26 (53dda52). Not touched. Still carries `src/debug/` and
  `DEBUG = true`; stripping them is open.
- **2026-11-17:** all of the below committed in six commits on `dev` (HEAD 985b2fc) and pushed. Then every
  commit on all branches was rewritten to drop the Claude co-author line, and `main` and `dev` were
  force-pushed (hashes above this line are the old ones). Items:
  1. PrettyUI 1.3.0 prep: our resize cursors and bigger resize corners removed from
     `src/ui/window_style.lua` (1.3.0 has both), with `moveByTop` (the copied layout dropped the top
     handle under a move grip). `tests/test_resize.lua` deleted; `tests/test_move_grip.lua` updated.
     `plugin.json` on `dev` now depends on the local PrettyUI folder
     (`{ "prettyui": "prettyui" }`, `../prettyui`, 1.4.0; 2026-11-17); `main` still pins mod.io `6398181`.
  2. Fix: the current dialogue window stuck on screen after the dialogue ended. A closed box (seen: 1191)
     stayed loaded but detached from the chat area, still reporting itself visible.
     `Capture.isAttachedBox` (`src/game/capture.lua`) now requires a box's parents to lead out of its own
     interface, in both `boxOnScreen` and `pollDialogue`. New `tests/test_detached_box.lua`; 15 tests' mocks
     give component 0 a parent in interface 1477.
  3. TEMPORARY debug log in `src/ui/active_window.lua` (`ACTIVEDBG`, in `hideActive` and `tickActive`).
     Remove once fix 2 is confirmed in game.
  4. `history.lua` review (below).
  5. Issue #3 (2026-11-17): with Dialogue in its own window and "current dialogue window" off, closing the
     reader's last tab (Settings) closed the whole reader (`wantOpen` false), so the still-visible Dialogue
     window no longer counted as shown and "replace native dialogue UI" stopped. Now only the reader is
     hidden (`State.readerClosed`, `src/ui/reader.lua`); closing the last own window then closes the reader,
     and opening it from the ribbon page brings everything back. Test added to `test_separate_windows.lua`.
- Offline: 59 of 59 tests pass, luacheck clean, no line over 120 columns.

- **Uncommitted (2026-11-17): window workarounds left to PrettyUI 1.4.0.** `window_style.lua` no longer does
  the interface lock, transparency, bring-to-front, show/hide or move grips; windows use `Window:Show/Hide`,
  native lock (default on), `SetUseNativeTransparency` (off = kept opaque), `hideCloseButton` (current
  dialogue window). Chat head panels' small X removed. The game's "click-through chatbox" is no longer
  read: "let clicks through the reader" is a plain setting, off by default (`readerClickThroughChosen`
  gone); `src/game/game_settings.lua` deleted, and nothing of ours listens to the window variables. `test_move_grip.lua` deleted; mocks given `Hide`/`SetUseNativeTransparency`. 58/58 pass.
  The "Hide title bars" setting is removed too (redundant once we use NIS panels: GitHub issue #5);
  `test_title_bars.lua` deleted. 57/57 pass.
  Known: the background now
  fades fully at the game's maximum transparency (our 0.2 floor is gone); unlocking the interface while
  "only the heads" is on turns resizing back on for the invisible panels.

## To try in game

- **PrettyUI 1.4.0 windows:** lock the interface: no moving or resizing (reader, own windows, current
  dialogue window, chat head panels); unlock: both back. Transparency slider: backgrounds follow; the
  window the dialogue is picked in stays opaque. Windows come and go cleanly mid-drag. The current
  dialogue window has no X. "Only the heads": panels invisible and not movable.
- **Issue #3:** Dialogue (and Books) in their own windows, current dialogue window off, close the reader's
  Settings tab: talk to an NPC; options and continue should work in the Dialogue window, the game's box laid
  under it. Close the Dialogue (and Books) window too, then "Open reader": everything back.
- **Fix 2:** hold the current dialogue window's title bar while the dialogue ends: it should show "No
  dialogue right now", then hide. Also NPC lines, player lines, an options box and a message box are still
  captured and laid under the window. **The game's full-screen dialogue boxes** (327, 387, 416) are
  assumed to be attached the same way; if they stop being captured, `isAttachedBox` is wrong for them.
- **History review:** conversations and books load as before; a new line saves; deleting a conversation
  and the "conversations kept" number still work.
- **Still untried from the 2026-10-31 review:** the game settings followed by variable id (interface
  lock, transparency, click-through chatbox, full-screen dialogue setting); fonts and sizes in Settings;
  unload with `prl` without a pause; the move grip dragging both chat head panels and the reader (then remove
  the Grip `log(...)` calls and `addMoveGrip`'s name argument in `window_style.lua`).

## File-by-file review (started 2026-11-02)

One file at a time, for efficiency, simplicity and readability, following the `rsplugin` skill. The user
is the only user, so **code kept only for old saved data can be removed** (decided 2026-11-02). Each file's
changes are offline-tested and listed for the user before committing.

**Done:**
- `src/data/history.lua` (2026-11-02):
  - The version 1 save migration and the index `version` field are removed.
  - The timestamps are removed (`line.time`, `startedAt`, `updatedAt`, `now()`): they were always nil in
    game. GitHub issue #4 is to add them back once the API offers a clock. `panelKey` in `dialogue_tab.lua`
    is now the id alone.
  - `addLine` and `appendTo` share `appendLine`.
  - `loadList` trusts its own index (`math.tointeger` only).
  - Renamed: `indexKey`, `conversationEntryKey` and `bookEntryKey` (each entry's save key); `bookID` is the
    local in `setBookPage` (formerly `key`, which hid the module's).
  - A failed delete is reported like a failed write.
  - One-at-a-time trims are `if`, not `while`.
  - The keep limit is in one place: `Settings.KEEP_MAX` (the user's choice, for consistency). `history.lua`
    requires settings and trims to it; the settings default, the Settings page and `main.lua` use it too.
    (Settings must never require history: they'd load each other.) The settings `keepConversations`
    migration is removed with its test.

**Suggested order** (data, then game reading, then UI; the small files are quick):
`settings.lua`, `text_clean.lua`, `player.lua`, `heads.lua`, `game_settings.lua`, `main.lua`,
`capture.lua`, `option_buttons.lua`, `window_style.lua`, `reader_state.lua`, `flow.lua`, `number_field.lua`,
`pass_through.lua`, `books_tab.lua`, `dialogue_tab.lua`, `active_window.lua`, `chat_heads.lua`,
`settings_page.lua`, `reader.lua`, then the `src/debug/` files (dev only).

**Notes gathered for files not reviewed yet:**
- `settings.lua`: old-data code still to remove:
  - In `migrate()`: names with no saved size take the text's size, and `Settings.SAME_FAMILY` ("same as
    text (bold)", no longer offered) is read as the default.
  - In `storedColour`: a colour saved as a number is made opaque.
  - The tests for these are in `tests/test_history_entries.lua` (the `nameSize` part), and colours may be
    tested elsewhere: grep.
  - Before removing them, check that the user's saved settings are current. Any change to a setting re-saves
    them all.
- `dialogue_tab.lua`: old-data code:
  - `conversationTitle`: "lines saved before sources were recorded count as game messages".
  - The narration branch: "box filler saved before capture skipped it is left out".
  - These change how the user's existing saved lines show, so check with the user (or clear old
    history) before removing.
- `main.lua`:
  - `History.prune` runs every server tick over up to 200 conversations even when nothing changed. It only
    needs to run when a conversation finishes (Capture's conversation-changed callback) or the "kept"
    setting changes.
  - The ServerLogic handler also copies about a dozen settings into Capture and ChatHeads every tick; they
    could be set when a setting changes instead (`Settings.set`).
- `src/debug/debug.lua:32`: its `Draw` subscription (saving two scans once) is never dropped. Unsubscribe
  once both are saved.
- `option_buttons.lua`:
  - A loaded box that can't be placed logged "no chat area found" (and "containers ... 0x0") on every poll:
    `OptionButtons.showing` clears `unmovable[id]` each time capture reports the box. With
    `isAttachedBox` in capture that box should no longer be reported; if the spam returns, look here.
  - Many `pcall`s around the game's components are boundaries (keep them); check each.
- `capture.lua`:
  - `isAttachedBox` is new; `boxOnScreen` still scans components 0..2 after it.
  - `pollDocuments` checks about 56 document interfaces each tick (one lookup each: fine).
- `window_style.lua`:
  - `RESIZE_BORDER` and `CORNER_SIZE` now only place the move grip; check them against PrettyUI 1.3.0's
    handle sizes.
  - `setHandleCursor` and `cursorID` serve only the grip.
- `active_window.lua`: remove the `ACTIVEDBG` log (see uncommitted item 3).
- Tests: the PrettyUI part mocks are per-file copies (~18); the interface mocks are 15 copies of the same
  `GetComponent` stand-in. A shared `tests/mocks.lua` would cut a lot, but the test runner gives each file a
  fresh Lua state, so it would be required per file (ask the user first).

## Full review pass (2026-11-17, six read-only review agents)

**Round 1 applied, uncommitted (2026-11-17):** B1-B17 and B19 fixed (B18 waits for NIS panels, issue #5),
plus the dead code and old-data code below, except `continueByName` (needs one dev log to see whether
`pairs` on `id.*` finds anything). The keep box was kept, with a delayed prune (`Settings.settledKeep`, 5
ticks). 57/57 pass, luacheck clean. Left for round 2: empty the history in memory at logout (B11 still
shows the old character's history for about a tick if the name isn't known at state 30); VarTransmit
compares `id.VarPlayer` ids without checking the variable domain; NOTES.md is stale about the error
guards and `WindowStyle.debug`. To try in game: a ghosted panel with the lock toggled (stays unresizable);
logging out while the Dialogue tab flashes; closing the separate Dialogue window, then changing a layout
setting (stays closed); toggling "let clicks through the reader" while options are live; typing a new
"conversations kept" value (nothing deleted until it settles); log out and in on another character.

**Teardown left to PrettyUI (2026-11-17, user's preference: leave as much destroying to PrettyUI as possible).**
Close paths no longer destroy a window's contents by hand: the reader's flows, the current dialogue window's
flow and backdrop, the chat head models and the search bar's layer all go with their window's Destroy. Still
destroyed explicitly: PrettyUI parts the window doesn't own (`State.tabs`, made with `Tabs.new`; the search
box and button, through their own `Destroy`, which unbinds tooltips). Round 3 candidate: make the tabs with
`window:AddTabs` so the window owns them (changes their placement to PrettyUI's flow: test in game).
Destroys while a window lives stay: re-renders, flashes, pass-through blockers, chat head slots, the settings
page rebuild.

The rest of this section was written before round 1. "Checked" means the main session read the code path and agrees. Line numbers are
as of the uncommitted tree on 2026-11-17.

**Bugs, checked:**
- B1 `settings_page.lua:445` + `main.lua:209`: "Old conversations to keep" is set on every keystroke and
  pruned on the next tick. Typing 150 over 200 passes through 1: every finished conversation but one is
  deleted for good. Commit on Enter, or prune only once the value has been still for a few ticks.
- B2 `settings_page.lua:67-74`: if PrettyUI's Confirm window can't be made, "Clear dialogue/books"
  runs at once without asking. Fail safe (print, do nothing).
- B3 `dialogue_tab.lua:657-700`: `Reader.flash` outlives `Reader.destroy`. Logging out while the
  Dialogue tab flashes makes `unflash` call `State.tabs:_UpdateTab` on nil every frame. That stops
  `ChatHeads.tick`, `History.tick` and `Settings.tick` (one `guarded` wraps all of Draw). Fix: module-local
  flash state, forgotten in `Reader.destroy`.
- B4 `reader.lua:511-532`: `State.tabs` is never destroyed (made with `Tabs.new` on content, not
  `window:AddTabs`). Each tab page's scroll `thumbDrag` layer sits on the window's parent, so every
  rebuild leaks 3 layers until unload.
- B5 `capture.lua:1118`: a book's signature leaves out `more` (the next page arrow). An arrow appearing a
  tick after the text is never sent, so the book stays marked complete.
- B6 `history.lua:227-239`: a source adopted for the newest, unchanged book is never saved (early
  `return false`).

**Bugs, plausible (not proven):**
- B7 `reader.lua:257-370`: a separate window closed with its X comes back on any rebuild. `own.closed`
  is lost in `destroy`; keep it in `Reader.closedTabs`.
- B8 `window_style.lua:106` (known): unlocking the interface re-enables resizing on "only the heads"
  panels. Fix: `SetRespectInterfaceLock(false)` while ghosted.
- B9 `window_style.lua:59-96`: the ghost click-through saves viewport/content twice, so turning ghost off
  leaves them click-through (masked today by chat_heads).
- B10 `main.lua`/`chat_heads.lua`: chat head panels aren't gated on being in game. After logout the next
  tick re-creates them in the lobby, or retries and prints every tick.
- B11 `main.lua:45-57`: `character` isn't cleared on logout, so a character switch can show the old
  history if the name isn't known yet at state 30.
- B12 `main.lua:232`: one `guarded` around the whole Draw/ServerLogic handler, so one module's error stops
  the rest. Guard each step.
- B13 `active_window.lua:51` + `settings.lua:251` (`headRect`): saved positions aren't fitted to the
  screen (the reader and separate windows are), so a smaller client can open them off screen.
  The current dialogue window has no X.
- B14 `active_window.lua:251`: `utf8.codes` errors on Latin-1 text in a long speaker name.
- B15 `option_buttons.lua:367`: `restoreAll` (error path only) clears a continue session's button, and it
  is never found again until the box changes.
- B16 `pass_through.lua:57-88`: writes `clickthrough` on components the last render destroyed, and its
  restore can undo the "let clicks through the reader" setting on the window root.
- B17 `capture.lua:472-481`: `pluginLayerIDs` is cached once under pcall; if empty, reader clicks
  split conversations. The interface ids come straight from `id.Component.X >> 16`.
- B18 `chat_heads.lua:204,220`: models are in each panel's `window.content` (two regions). The skill says
  that flickers; not reported here yet. Watch when moving to NIS panels (issue #5).
- B19 `reader.lua:579`: the saved Dialogue scroll position (conversation id) carries over to another
  character.

**Dead code / old data:** `OptionButtons.tick` + `session.age` (never read); `continueByName` (pairs on
`id.Interface` likely finds nothing: log once); `refreshReplaceOption` + `Reader.dialogueStyleChanged`
(the rebuild covers it); `settings.lua` `migrate`/`SAME_FAMILY`/number colours/`toColour`; `sizesOf`;
`number_field` `refresh`/`setValue`; dialogue_tab:75 and active_window:27 (chat conversations are never
current); books_tab:181 blank-with-wanted branch; `extraNames` in `setClickThrough`; the `Reader.debug`
pass-through log in dialogue_tab:420 (dev code in a shipped file); `ACTIVEDBG`; `WindowStyle` argument
to `Debug.install`; debug: the forever Draw, saveLayers/saveScrollInfo/saveFonts, the `style` and
`layout` hooks, camera sliders + `ChatHeads.cameras`, `VarBit` in VAR_DOMAINS.

**Constants (rule 3):** capture's and option_buttons' interface ids → `id.Interface.*` in one shared
`dialogue_boxes.lua`; MiniMenu/GameKey/ChatType/ModelType enums; `id.VarPlayer` (no fallback number);
`GameState.GAME`; `ui.ComponentType.LAYER`; settings' font id 30; `Heads.PLAYER_HEAD`; `id.*` reads -1,
so the pcalls and nil checks for sprites, fonts and components go.

**Per-frame / per-tick → events:**
- `Settings.onChange` + one `applySettings()` in main, instead of copying 12 settings every tick (also
  makes `checkOnTop` and the ghost check event-driven).
- `History.prune` on conversation end / keep change, not every tick.
- `History.tick`/`Settings.tick` on ServerLogic.
- `NumberField.tick` (or replace the box with a slider).
- `boxOnScreen`: no closure per call, one walk for attached + visible.
- The reader closed with X still ticks and renders: skip it.
- `tickReplacing`'s per-frame `setOpaque` → `useNativeTransparency` at creation.
- `tickPageInput`, `keepDialogueMinimums` and `ClipChevron` string keys.
- Pass-through recreates every blocker each drag frame.
- Chat heads `clearHeads` every tick while hidden.
- `orthographic` writes every tick.

**Consolidation:**
- `State.dialogueInProgress()` replaces 4 copies of the rule.
- One `WindowStyle.FRAME` table for PrettyUI's frame sizes (4 copies, comments say 1.2.0).
- `windowPage`/`ownWindowPage`: pass the window as the page.
- Option buttons: `placeAll` uses the cover's host.
- One scan of an interface instead of 5 loops.
- `heads.lua` folded into capture's `readHeads`.
- `TextClean.CONTINUE_PROMPTS` shared.
- One delayed-save helper (settings and history).
- `saveAndClose()` and `rebuildWindows()` in main.
- `Flow.ArrowWidth`/`LineHeight`.
- `State.brightness`.
- `addPanel` options table.
- `buildSettings` split per category.
- The Books combo built in books_tab.
- The title-drag fix in one `WindowStyle.keepTitleDrag`.
- Debug: one log wrapper.

**Naming/comments:** long lists per file in the agents' reports (e.g. `own` → `separateWindow`,
`chatGroup` → `chatScene`, `cover` → `coveredBox`, `bare` → `boxOnly`, the `RL*` debug globals). Comments:
the "1.2.0" ones, history-of-discovery text, colon-chained fragments, and "a window's Destroy pauses
unload", which contradicts the skill's 2026-11-10 test.

**Release blockers:** `main` still has `src/debug` + `DEBUG`; `plugin.json` version 0.0.1, the contact
email (the skill says psymanplays@), and `main` must pin the mod.io PrettyUI ≥1.4.0; tests/README's
`src/*.lua` should be `src/*/*.lua`.

**Needs the user's call:**
- Replace the number box with a slider (deletes number_field.lua).
- Dialogue_tab old-data branches.
- Chat heads blank when Dialogue capture is off (intended?).
- `rebuild` brings back a chat head panel closed with X.
- A search moves the Books selection permanently.
- Moving the chat head models out of content (high risk; maybe wait for NIS panels).

## Second review pass (2026-11-17): patterns, inefficiencies, complexity, fallbacks

Six read-only agents. "Checked" = the main session read the code and agrees.

**Applied, uncommitted (2026-11-17, on top of 168e112):** the likely bugs, the hot-path items and the
unlikely fallbacks below, plus the plain chat head path removed (user's choice). 58/58 pass, luacheck clean.
Removing the `utf8 ~= nil` guard in text_clean.lua broke loading in game (no utf8 library there). The game's
text is Latin-1, so every utf8 use is gone: text_clean swaps only byte 160, the title cut counts bytes, and the
tests' UTF-8 strings are now Latin-1.
Native head models hidden while the box is under the reader (user's request, to stop the two-region model
flicker): OptionButtons.cover hides the box's shown model components every frame (again if the game shows them),
shows them on uncover; capture counts them as shown (OptionButtons.hidesHead). The model scan moved from capture
to OptionButtons.modelsOf. To try: replace native UI on, a speech box with chat head panels open: no flicker,
heads still copied; turn the setting off mid-box: the native head comes back.
Bug (user, 2026-11-17): closing the Dialogue tab with replace native UI on during an options box brought the game's
box back without its options. Cause (OBDBG dump, now removed): the options box opened while the chat area was
already stretched under the reader (422x538), so the game spaced the options for that size (centred, 28 px apart)
and doesn't lay them out again at 522x146. A re-centring fix was tried, then reverted (user reported clicking the
box no longer progressed dialogue; cause not found, possibly the re-centring or the native head hiding). Fix now
(user's choice): the window the dialogue is picked in has no X while a box is under it (OptionButtons.covering,
WindowStyle.setCloseHidden, Reader.tick; State.closeLocked). Not covered: switching to another tab in the reader
mid-dialogue also takes the box away. To try: X gone during dialogue, back after; clicking the box progresses.
The title bar's right end (the X's frame) is swapped for the left end flipped while the X is hidden, as PrettyUI
builds a window without an X. The "clicks not taken" report was this change erroring every frame on the current
dialogue window, which has no X (hideCloseButton): Reader.tick stopped before placing the buttons. Fixed;
test_ghost covers it with the real WindowStyle.
Reader still didn't take clicks (log 16:52: no errors, continue button found and placed). Round 2a's pass-through
"nested containers inside the content compared unscrolled" change reverted: only the content's own children are
compared unscrolled, as before (that worked in game; with a scrolled reader the new rule left the panel's text
catching clicks). Not yet confirmed in game.
Also from that log: the player's name has the UTF-8 nbsp pair (fixed again in text_clean), and
ui.ModelCameraTransition exists.
The reader's X is hidden only while it shows the Dialogue tab (user's request: Books and Settings stay closable;
the separate dialogue window still loses its X). Closing another tab rebuilds the reader, uncovering the box for
that frame: watch for the options-missing bug there.
Reader.rebuild no longer blinks (user's request): the old windows stay on screen (swap in reader.lua) while
the new ones are made hidden and drawn; once nothing waits to be drawn and the Dialogue view is restored (at
least 2 frames, at most 10) the new ones are shown and the old destroyed in one frame. The game's box is left
where it was during the swap (placeBox skipped; uncovered at once if the setting went off). Unknown: whether
PrettyUI lays out and scrolls a hidden window; if not, the 10-frame cap swaps anyway. Not yet tried in game.
PrettyUI 1.4.0 NIS panels (2026-11-18, uncommitted, not tried in game): separate Dialogue/Books are NisPanels
with ids read_later:dialogue, :books (PrettyUI keeps place, docking, enabled; dialogueWindow/booksWindow are
first-use only). Reader, current dialogue window and chat heads stay Windows (chat heads were NIS panels
briefly; switched back on the user's request, 2026-11-18). Content is built in buildContent and forgotten in its cleanup (reader.lua forgetTab). The Dialogue panel goes to the top plugin layer while it's the replace target (user's choice: no
docking then); separate panels survive reader rebuilds, remade only on a layer change (dropSeparate before the
reader's tabs, addSeparate after: one live panel per id). WindowStyle.attachPanel wraps _LayoutBody,
_SyncChrome, _SyncContent and _SetBackgroundTransparency to re-apply ghost (only while locked), click-through,
hidden X and opaque. Search in a separate panel: top row of its page (SEARCH_ROW). Default ribbon icons (no
tabIcon). Restore defaults no longer moves these panels. tests/nis_stub.lua stands in for NisPanel.
Dynamic category IDs (PrettyUI 1.3.0): every raw ui.*.new is PrettyUI.NewComponent, every separately made
PrettyUI root has categoryID = "auto" (NisPanels default to it).
"Replace native dialogue UI" can't be toggled during a dialogue (user's request): main.lua's replaceLockStep locks
it while a box is up and frees it once none has been up for WindowStyle.HIDE_DELAY; Reader.setReplaceLocked greys
the checkbox in place (SetDisabled, State.settingsControls.replaceNative). Restore defaults keeps the setting as it
is while locked (Settings.restoreDefaults(keepReplace)). Not yet tried in game.

Not done:
- the complexity items (round 3);
- `bindWheel`, `pairs(id.*)` and `ModelCameraTransition` (need a game check);
- heads.lua's pcall (kept);
- `slider:Refresh()` (test mocks lack it);
- the lazy `LABEL` read (test_logic needs `ui` before require).

Behaviour changes:
- Settings save 3 s after the last change (was 2 s); the keep box settles on the saved value.
- With "always show", chat heads stay while the box shows and clear 1.5 s after it leaves.
- An old `nameFamily` id that isn't listed loads as the default (Cinzel).
- A full-screen save no longer forces dialogue capture on.
- The continue search tries once per poll, up to 33 polls.
- A failed read now drops a whole scan, retried next poll.

To try in game:
- options and continue boxes under the reader, including one laid out late;
- the wheel over a laid-out button;
- click-through on option lines while the Dialogue tab is scrolled;
- chat heads turn and fit;
- resizing the reader or the Books window renders only what's shown;
- "let clicks through the reader" toggled with a separate window that has a scrollbar;
- fonts in Settings.

**Likely bugs:**
- `settings.lua:290` (checked): an unknown `id.Font` name reads -1, which passes `type == "number"`, so a
  missing font can be cached as found and the size/weight/Museo fallbacks never run. Check `fontID >= 0`.
- `option_buttons.lua:154,729` (checked): `discover` retries an 81-component scan every frame with no limit
  while an options box can't be matched (`discoverTries` only logs). Limit by ticks.
- `option_buttons.lua:603`: CONTINUE_TRIES counts 30 frames (0.2 s at 144 fps, under one server tick).
- `option_buttons.lua:325-343`: the wheel hook stores `onWheel` at hook time (hover reads it live).
- `chat_heads.lua:366-412`: two HIDE_DELAY timers. While `idleFor` runs, the synthetic pending fires every
  frame; if `create` fails for an always-shown kind, it fires (and prints) every frame for good.
- `pass_through.lua:107-114` (plausible): only content's direct children use the unscrolled rect.
- `dialogue_tab.lua:694` (plausible): the flash catcher's click indexes `livePanel` without a nil check.

**Wasted work (hot paths):**
- `reader.lua:622,641` (checked): any width change or separate-window resize re-renders every tab plus the
  current dialogue window. `:630`: a height drag with one conversation re-renders every frame (renderSoon
  skips the throttle). Mark only the affected keys pending.
- Capture polls build markup, line and `playerName()` before comparing with the last line (C2). An open book
  rebuilds title, sorts, paragraphs and signature every tick before comparing (C4). Four input counters
  could be one flag (C1).
- `placeAll`/`cover`/`startPassThrough`/chat heads/separate windows/active window: string keys and tables
  built every frame only to compare. Compare numbers.
- Font lookups: `fontIn` copies and sorts sizes 3 times per render; memoise per (family, bold, size).
- `refreshSizes` relabels both 22-entry menus on every font change.
- `history.setBookPage` rewrites a whole unchanged older book (only the index needs writing).
- Books render: no early exit in search, `bookKey` strings rebuilt per book, the shown book found twice.
  `lineMatches` re-cleans already plain text (and breaks searches for a literal `<`).
- `hasLiveOptions` scans lines backwards up to 5 times per panel per render; `isLockedOpen` repeats
  `keptBySearch` (D1).
- Every render stops the pass-through, even the other window's (D3).
- `searchText`, `Measure("A")` and `latestActive()` are recomputed per panel.
- `bindWheel` on every click-through Flow component (plausible: hundreds of dead subscriptions per render;
  needs a wheel test in game).
- Chat heads: each new head is built as a plain model, destroyed, then rebuilt as an orbit slot.
- `useCurrentCharacter` re-reads the name on every captured line and chat message.
- `Flow.Measure`/`TextWidth`, the scans in capture and option buttons: one pcall closure per call.
  Use `pcall(fn, args)`.

**Complexity:**
- Three "closed with X" sets (`Reader.closedTabs`, `State.closedWindows`, `State.readerClosed`): make them one
  `State.closed` keyed like `targetKey()`.
- `firstDialogueRender`, `savedView`, `pendingView` and `flow.first`/`followNewest`: collapse to `pendingView`.
- `settledKeep`'s three variables could be "the value last saved".
- The `pickOptionsInReader and not gameFullScreenDialogue` rule: enforce it once in `load`.
- `placed` mirrors `hooked`; `CONTINUE` mirrors `session.continue`.
- `findChain` walks the parents twice.
- `hostOf` runs twice on a box change.
- `cover.failed` is a second "leave it alone" path next to `unmovable`.
- number_field redoes TextField options and replaces PrettyUI's content hook; its arrows are always "small".
- `addPanel`'s identity tests mean `not bare`.
- active_window `placeHeader` repeats `keepMinimum`.
- reader_state's 30-line re-export block.
- The two flash state machines.

**Fallbacks:**
- Unlikely (remove):
  - window_style's guards on titleDrag/resize/_scroll and the always-nil top border names;
  - the `Reader.X ~= nil` hook guards (give stubs instead);
  - `dt or 0`, `scrollY or 0`, `flow.panels or {}`;
  - `type(clickX)`;
  - the plugin's own line data guards;
  - `window.resize` checks;
  - `familyByID or FAMILIES[1]` per render (check once at load);
  - `#sizes == 0`;
  - `eventType == nil`;
  - `Plugin.HasPermission` pcall;
  - `ui.ModelCameraInfo or ui.ModelCamera`;
  - `SIDE[...] or 0`;
  - heads.lua's second pcall;
  - `utf8 ~= nil` checks.
- Unlikely, worth deciding:
  - chat heads' plain-slot path (only the tests use it; without it a broken camera API shows no heads);
  - `scrollShift`'s second engine branch.
- Needs a log in game:
  - `pairs(id.Interface)` in `buildDocuments`, `continueByName` and the probe (the existing "watching for
    documents in:" line answers it);
  - `ui.ModelCameraTransition` (the nested pcall).
- Needed (keep): PersistentDB, PrettyUI window creation, game component reads across frames, `Player.GetEntity`
  in the lobby, the 400 width fallback in `Flow:Width`, history's `indexKey == nil` and `oldest == current`.
- Numbers from PersistentDB may load as floats (`20.0` in labels?): `math.tointeger` once in `load`.

## Open

- Strip debug from `main`: `main.lua` without the `DEBUG`/`Debug` lines, no `src/debug/`, no
  `ChatHeads.cameras`/`refreshCameras`. The recipe: `git checkout main`, `git rm -r src`,
  `git checkout dev -- main.lua plugin.json src .gitignore .gitattributes`, then edit `main.lua` and delete
  `src/debug` by hand, commit. Ask before pushing.
- GitHub issues:
  - #1: drag tracking over higher layers.
  - #2: chat head shadow when turned.
  - #3: "replace native" in the reader doesn't work when the Settings tab is closed and hidden.
  - #4: timestamps, once the API offers a clock.
- Books dropdown not following the opened book (`docs/NOTES.md`, "Open problems").
- A box not placed under the window for a while (2026-11-01 log): box 1184 loaded at 0x0, detached, until
  the game laid it out. Probably the same family as fix 2; watch for it.

Chat heads are plain PrettyUI panels (2026-11-18, uncommitted, not tried in game; user's request): PrettyUI.Panel
(thin 4px frame, Alt+drag to move, edges resize: PrettyUI's own, unchanged) plus our small X (chat_heads.lua
addClose: a ui.Sprite in the panel's root, 14x14, 4 in from the top right, calls Panel:Close). No titles any
more; while a panel holds no heads it shows "NPC Chatheads"/"Your Chatheads" + "Alt + drag to move" (addLabel,
refreshLabel; hidden while fully transparent). "Transparent chat head panels" is now a slider (chatHeadTransparency
0-100, step 5; WindowStyle.setPanelTransparency: backgroundAlpha = 1 - amount, at 100 the old ghost: frame+X hidden,
locked, unless that panel is always shown: frame, X and text kept); ChatHeads reads it each frame so dragging is
live. Chat head panels no longer follow the game's transparency (slider only). "Hide chat head panel headers" setting removed (defunct). WindowStyle.attachPlainPanel; setGhost now
only for plain panels (hides dock frame parts + X, SetRespectInterfaceLock(false) + _SetLocked(true)); the old
Window and NIS ghost code and WindowStyle.show are gone (reader calls :Show()). tests/panel_stub.lua.

Options prompt + current dialogue text colour (2026-11-18, uncommitted, not tried in game): "What would you like
to say?" added to dialogue_tab GENERIC_PROMPTS (exact text assumed; check in game). Generic prompts: dropped once
an option is picked; while options are listed they're the heading in place of the player's name
(DialogueTab.promptHeading; also the current dialogue window's title, active_window boxTitle), never a text
line. activeTextColour label "Current Dialogue text color"; now also used for the in-progress panel picked in
the reader (addLines standIn).
Separate panels' search glass (2026-11-18, uncommitted, not tried in game): no SEARCH_ROW strip any more. The
glass sits at the right of the page's first row (reader.lua placeSearchRow): level with the first conversation's
icons (Dialogue; flow.corner makes that panel keep its icons/first line left of the glass, only if they'd overlap,
i.e. while the scrollbar shows) or with the Books dropdown (narrowed by the glass's room). raisePageSearches after
each render keeps it above the panels. The right-hand "strip" the user saw is SCROLLBAR_RESERVE (22) + PAD, kept
on every page incl. the reader; offered to remove/shrink it, not done.
Features from the suggestions review (2026-11-18, uncommitted, not tried in game; user picked 5, 13, 14, 16, 17):
- Books: "Delete this book" SimpleButton at the end of a book (Flow:Button, History.removeBook); dropdown blank
  first then A-Z by label (fallback book shown = most recently read listed); each book reopens where it was left
  (books_tab places, per session, via flow.follow applied in Reader.tick; forgotten on historyReloaded).
- "Shown on the Dialogue tab": showMessages/showNarration/showChatbox (view only); searching finds every kind,
  hidden ones and capture-off ones included (dialogue_tab renderDialogue, hiddenChat).
- Open/close key: Settings.readerKey (GameKey names), KeybindField in Settings > Interfaces > Windows; main.lua
  KeyDown -> Reader.toggle (Reader.hide hides reader + separate panels) when PrettyUI KeybindField.IsDown, in
  game only. Unknown: whether the game also acts on the key.
- Open questions to the user: MAX_LINES_PER_CONVERSATION (no technical reason found); how to detect merges (#9);
  #18 (large history) to revisit.
Review fixes (2026-11-18, uncommitted, not tried in game):
- "Let clicks through the reader" removed (user: it never worked well). Reader and separate panels always take
  clicks; chat heads stay click-through (WindowStyle.setClickThrough is plain-panel only now). tickPageInput,
  applyClickThrough, NIS scroll click-through bookkeeping deleted (fixes 2a/1c).
- 2b forgetFlashes restores the separate panel's frame and destroys its overlay. 2c tickActive only in game
  (Reader.tick(dt, inGame)), and a current dialogue window that can't be made is retried every OPEN_RETRY.
  2e takeWindows forgets closeLocked only for windows it takes.
- 1a/3a: checkOnTop (per frame) and the per-tick OptionButtons.enabled copy removed; Reader.targetChanged()
  (from the replace and current-dialogue-window checkboxes) sets layoutPending once if the on-top window changed;
  create() records State.madeOnTop; onRebuildAll refreshes OptionButtons.enabled first.
- 1b: no chat heads with the game's full-screen dialogue (ChatHeads.enabled false, checkbox greyed); the
  ChatHeads.rebuild on full-screen toggles removed. 1d dead exports removed.
- 3b: placeBox runs only for 30 frames after its inputs change (boxStateChanged: target, shown, size/place,
  scroll, flow.renders, tab, box on screen, OptionButtons.pollCount, enabled). Watch in game: a box the game
  re-lays later than 30 frames without a new capture read would stay misplaced.
- 3d search bars raised on open and tab change (PrettyUI raises tabs in SetActive), not per frame. 3e books
  dropdown updated once after the page settles. MAX_LINES_PER_CONVERSATION 500.
- Not done: 2f (not seen), 2g (explained), 3c (explained: proposal pending), merging.
2g fixed: NumberField.stopAll() from destroyWindows (held arrows let go). Interface-open events: the docs'
Event list (core/events.html, 42 events) has none; the component hook ui.Hook.ONSUBCHANGE ("a sub-interface
loads") is untested and could be tried on the dialogue area (1477:760) as a dev experiment.
Named constants (2026-11-18, uncommitted): capture/option_buttons interfaces now by id.Interface name via the new
src/game/game_ids.lua (unknown names dropped, listed in GameIDs.unknown); tests/interface_names.lua gives the
tests' id.Interface the names. Component static ids (4/10 speaker/text, 15/20 continue, CHOICE_V2 3, CHAT_V3_CHOICE
8/19/22, BOOK_BIG 30-59/75/77/78/79) still numbers: TEMPORARY src/debug/names_log.lua prints NAMES| lines with the
game's names for them and every component of CHOICE_V2_OVERLAY / CHOICE_V2_FREM / CHOICE_V2 (to add those two
boxes). Remove names_log once replaced.
CHOICE_V2_OVERLAY and CHOICE_V2_FREM added to capture's CHOICES (read generically like MULTICHOICE: a non-default
prompt would come out as an extra option until their layout is known; debug builds log their labels' static ids
via Capture.debug.layout). Not tried in game; the NAMES| log will show whether the game knows both names.
Named constants done (2026-11-18, uncommitted, from the NAMES| log): every interface, part (CHAT_V2_*__TITLE_TEXT/
CHAT_TEXT/CLICK_CONTINUE, CHOICE_V2*__BORDER, CHAT_V3_CHOICE__TITLE_TEXT/CHAT_RIGHT_NAME_TEXT, BOOK_BIG__MAINMODAL_
WINDOW_BORDER/PAGENUM_*/LINE2A..LINE1F/RIGHT_ARROW), MiniMenuEntryType/MiniMenuActionType value, GameKey (_1.._9,
SPACE) and ui.ModelType is looked up by name (GameIDs, partID in capture). CHOICE_V2_OVERLAY (580) and CHOICE_V2_FREM
(1193) use BORDER for their prompt like CHOICE_V2. names_log removed; debug builds log GameIDs.unknown at install.
Left as numbers: the document frame title's dynamic child index (0, 14: dynamic children have no names) and scan
ranges. tests/interface_names.lua holds the names -> numbers for the tests.
TEMPORARY src/debug/var_log.lua (installed by Debug.install): VARLOG| lines with every VarTransmit (name, id,
old -> new, "(same)") and every dialogue box open/change/close, by frame and server tick, to see whether a var
always precedes a box opening (per-frame checks only after it). test_debug_install ignores its subscriptions.
Remove once answered.
Var log removed (answer: CHAT_V3_UPDATE_INTERFACE/PAGEPOS come with speech and message boxes only; CHOICE_V2 menus,
yes/no after a message, and OBJBOX item boxes often open with no var, closes never have one). User: keep the
per-frame box check for now. Books (2026-11-18, uncommitted): documentTitle returns nil with no title and no
subject (no more "Untitled: ..." pages from non-book interfaces); generic documents find their next page arrow by
the game's part names (NEXT/FORWARD/RIGHT_ARROW/ARROW_RIGHT, scanned once per interface; debug logs "document X
next page arrows: ...") so older book windows can be marked incomplete. Unverified in game: which older interface
the user meant and its arrow's name.
Arrow lookup moved to dev (user: no lookups left to the end user): src/data/document_arrows.lua (interface name ->
arrow part names, empty until found) is resolved to spec.nextPageIDs in buildDocuments; debug builds log
"document <NAME> parts: ..." once per window (CaptureDebug.documentParts). Same pattern still in the release, to
raise with the user: buildDocuments' id.Interface word scan and option_buttons' continueByName id.Component scan.
TEMPORARY BOOKPARTS| log (CaptureDebug.bookParts, called from emitDocument in debug builds): window, own title,
item + source, saved name, page numbers, more, first lines per page; for combining books split by "part/page N"
with a "missing parts" note between gaps (user to open such books). Remove once implemented.
Books in parts (2026-11-18, uncommitted, not tried in game): History.setBookPage splits "... page N" / "... (Part N)"
/ "... part N" titles (splitPart, any case) into one book (source dropped: parts are separate items) with
book.partFormat and page.part; pages sorted by part then number. Books tab: each part's title as a heading, "X not
read yet" for missing parts (parts start at 1), incomplete if a part is missing or a part's last page had more.
RAND_BOOK is now a known layout (BOOK_TITLE, LINE1A..LINE1V, PAGENUM_*, RIGHT_ARROW); document placeholders
("Book Title", "^%l+%d+$" like line15/lj63) mean still loading (fixes the Untitled: Book Title capture at login).
BOOKPARTS log removed; CaptureDebug.documentParts stays (dev). Old separately saved parts aren't merged (sole user:
delete them with "Delete this book").
Incomplete changed (user): only a page read with its next page arrow showing whose next page (same part) isn't
saved; missing parts and gaps with no arrow seen don't count. The "not read yet" notes in the text stay.
Incomplete arrows: one after each page whose next page can still be read (books_tab incompletePages), not one at
the end of the book.
TEMPORARY src/debug/interface_log.lua: INTERFACES| lines for every interface opening/closing (per server tick,
names from id.Interface, "(watched)" for documents capture reads), to find an unwatched book window. Remove after.
BRUT_FOUND_DOC added to KNOWN_DOCUMENTS (read generically; its parts will be listed by documentParts when opened).
interface_log also prints, on the first tick, every unwatched interface whose name has a document-like word (to
review into a static document list).
Books keep the game's line breaks and colours (2026-11-18, uncommitted): capture's labelLines splits each label
at <br> ("\n" in the text, a blank line = new paragraph) and keeps TextClean.markup; paragraphs carry markup
(saved as paragraph.markup); the Books tab shows markup with "keep the game's colours" on, one label per "\n"
line. BRUT_FOUND_DOC (Scabarite notes) is one scrolling label: this is what it needed. The interface log's
document-like list (144 names) is in that log for review.
Kept from the candidates (user): KEN_KENT_NOTE, TZHAAR3_NOTE, KR_SCRAP_PAPER, THE_FEUD_SCRAP_PAPER,
QUEST_WENDLE_SECRETS_DEDUCTION_NOTES, QIP_SOA_VARROCK_HERALD_NEWSPAPER, MAH3_TUNNELS_STONE_TABLET(2-4),
OWEN1_SPELLBOOK2 (KNOWN_DOCUMENTS, generic). Rejected: GRAVESTONE_PLAQUE (player graves), SOPS_EXAMPAPER,
SLUG2_RESSEMBLING_TORN_PAPER, AFR_NEWSPAPER_INTERFACE, other plaques/signs, QUEST_NOMEL_*, SCAB_WALL_CLUE,
SLAYER_POD_CODEX, FAIRY2_MESSAGE; MESSAGE1-5 unknown. interface_log now prints every interface name ("INTERFACES|
all a-b of n") on the first tick, for temp2.
temp2 (gitignored): 1691 interface names not yet watched or reviewed, from the INTERFACES|all log. TEMPORARY
CaptureDebug.documentLayout/documentClosed: DOCLAYOUT| dump of every component (name, type, shown, place, raw
text, dynamic children) of a document window on its second poll after opening, to give odd windows (KEN_KENT_NOTE,
KR_SCRAP_PAPER, TZHAAR3_NOTE, QUEST_WENDLE_SECRETS_DEDUCTION_NOTES, QIP_SOA_VARROCK_HERALD_NEWSPAPER, MAH3 tablets,
OWEN1_SPELLBOOK2, NXTWT_BOOK, PARCHMENT_SCROLL...) a layout. Remove after.
FT3_DOSSIER and GRIM_SHEET_MUSIC (untested) added to KNOWN_DOCUMENTS. CUTSCENE_SUBTITLE_PANEL: user wants it
maybe as dialogue; it can't join DIALOGUE/NARRATION (replace native UI would lay it under the reader, the current
dialogue window would show). interface_log logs its text part by part on change ("INTERFACES|text ...") to design
a light read of it.
FT3_DOSSIER: countPages (KNOWN_DOCUMENTS flag): unnumbered pages numbered in the order first seen while open
(countedPages, reset on close), arrow NEXT_LAYER in document_arrows.lua. GRIM_SHEET_MUSIC removed (no text).
TEMPORARY src/debug/cutscene_log.lua: CUTSCENE| lines for top-level (TOPLEVEL_V2) parts hiding/showing per server
tick and cutscene-like VarTransmit changes, to detect cutscenes (user: hide windows not needed during them).
CUTSCENE_SUBTITLE_PANEL added to capture's DIALOGUE list (generic read; anyStyle: doesn't set the full-screen
style; noContinue: never a box to continue, it advances by itself). Replace native UI lays it under the reader like
the others. Not tried in game; no offline test (its id isn't known to tests/interface_names.lua). Debug builds log
its labels (Capture.debug.layout) and interface_log its text, to pin the layout (speaker?) down.
Subtitles (from the cutscene log): CUTSCENE_SUBTITLE_PANEL has TEXT (3) and TEXT_DROPSHADOW (2), no speaker; known
layout (text = "TEXT", speaker optional now), source "subtitle", first line of a cutscene emit(line, "new"), the
rest "join" (subtitleScene, cleared when the panel closes); not dropped with narration off; titled "Cutscene".
Capture.boxOnScreen counts the open panel even between lines (only with no other box). emit's second argument is
now a place ("join"/"new"). tests/test_subtitles.lua. Cutscene signals seen once: CUTSCENE_VAR 256 -> 423 -> 256,
TOPLEVEL_V2_PARENT_LOCK(_2/_3) changing, CUTSCENE_SUBTITLE_HIDE 1 -> 0, HUD interfaces (and TOPLEVEL_V2_PLUGIN_CONTENT)
closing; hiding our windows in cutscenes not done yet.
Cutscene detection (2026-11-18, uncommitted, unverified beyond one cutscene): Capture.inCutscene from CUTSCENE_VAR's
low byte (256 outside, 423 inside seen once), via Capture.onVarTransmit, read at login/load (Capture.readCutscene),
Capture.onCutsceneChanged hook (unused yet: for hiding windows). Subtitles only count/read while inCutscene (fixes
the current dialogue window staying after a skipped cutscene). Debug log: "cutscene var N: ..." on every change.
Cutscene hiding (2026-11-18, uncommitted, not tried in game): main's Capture.onCutsceneChanged -> Reader.cutsceneChanged
(State.inCutscene) and ChatHeads.inCutscene. Reader.hiddenForCutscene(key): every window hidden but the replace target
while a box is on screen; reader.lua tickCutscene hides/shows the reader and separate panels (only ones showing,
remembered in cutsceneHidden; NIS panels via Hide/Show, which flips PrettyUI's saved enabled state meanwhile);
active_window's wanted includes it; chat heads: followCutscene keeps a panel only while panel.talking.
cutscene_log now also scans varbits 0..70000 (5000 per server tick, var.VarPlayer.FromID(-n-1)) for those on
CUTSCENE_VAR and prints them with masks; each CUTSCENE_VAR change prints binary, bits on/off and those varbits'
values; their own changes are logged too. For working out the bits across cutscene types.
2026-11-18 log of 3 cutscene types: CUTSCENE_VAR changed only in the real one (t787-832; varbits on it:
CUTSCENE_STATUS, _AID_OLD, _HIDETOPLEVELFEATURES, _ALLOW_MOUSECAM, _REMOVE_ROOFS, _TARGET_STATUS, _KEEP_UI, _HIDE_CHAT,
_LAYOUT_ID; masks lost to the log limit). IMAGE_SEQUENCE (94) slideshow cutscene now counts as one (Capture.poll).
The gods' auto-advancing CHAT_V2_LEFT dialogue changed nothing; its CLICK_CONTINUE layer still reads visible, so the
continue arrow showed: temporary BOXPARTS| log (capture_debug.boxParts) to find what differs. Subtitle panel counts
as a box only while its text shows (+3 ticks gap). Log on/off bits fixed (xor precedence).
Resolved 2026-11-18: self-advancing speech boxes hide CLICK_CONTINUE_BUTTON (11, plus _ON/_OVER/_HIT) while
CLICK_CONTINUE (15) stays: DIALOGUE specs' continueButton -> waitsToContinue gates shownContinue. CUTSCENE_VAR bits:
STATUS 0, AID_OLD 1, HIDETOPLEVELFEATURES 2, ALLOW_MOUSECAM 3, REMOVE_ROOFS 4, TARGET_STATUS 5, KEEP_UI 6, HIDE_CHAT 7,
LAYOUT_ID 8-12. Capture.readCutscene reads var.VarPlayer.CUTSCENE_STATUS on each CUTSCENE_VAR transmit. BOXPARTS log
removed; cutscene_log.lua still temporary.
Keep-UI test cutscene (Stone of Jas memory): CUTSCENE_VAR 256->262 (AID_OLD + HIDETOPLEVELFEATURES), STATUS 0,
KEEP_UI 0, HIDE_CHAT 0; HUD still closed. inCutscene now = (STATUS or HIDETOPLEVELFEATURES) and not KEEP_UI.
2026-11-18 fix (uncommitted): in the Stone of Jas cutscene the subtitle panel (1372, loaded with an old hidden line)
was laid under the reader instead of MESBOX_V2: pollSpeech counted it open with hidden text and DIALOGUE is polled
before NARRATION. Now: subtitles open only while text shows (+3 ticks), and lose to any other box (pollDialogue);
subtitleScene resets when a cutscene starts/ends, not when the panel stops showing.
NPC name colours (2026-11-18, uncommitted): hue = hash % 360, then from hash // 360 two 11-bit parts giving a
saturation anywhere in 0.45-1.00 and a brightness anywhere in 0.80-1.00. Dark blues (hues 220-260) are held to 75%
saturation (they read too dark above it). Range judged in game with a temporary colour window, since removed.
Fix 2026-11-18 (uncommitted): CHAT_V2_RIGHT (role player) naming someone else -> role npc (cutscene gods).
2026-11-18 blind-review fixes (uncommitted, offline tests pass, not tried in game): 2,4,5,7,8,9,10,11,12,14,15,16,
17,18,19,20,21. Kept Dialogue panels (dialogue_tab keepKey/takeKeptPanels/placeKeptPanel, History.revision,
State.renderGeneration, Flow:Move); pass-through keeps blockers (placeBlockers) and chain per window/line/flow;
placeAll skips chain when in place; settings rules in Settings.applyRules + Settings.onChanged -> main syncModules;
GamePlayer caches the name; new src/game/rects.lua. #6: BOXNAMES dev log added, waiting on the user's paste.
2026-11-18 (uncommitted): #13 search cache (State.entryMatches, per-entry lower text keyed by History.revision,
dropped after 300 s unused); #22 swapped windows made hidden (State.swapping); custom number_field.lua deleted,
"Old conversations to keep" is a PrettyUI text field with ui.InputFieldFilterMode.NUMERIC (clamped to 200);
the conversation in progress always at the newest end of the Dialogue tab (a separate message panel no longer
pushes it up).
2026-11-18 blind review 2 fixes (uncommitted, 58/58 offline): click/key no longer start fast polls; a new box
seen per frame does (main boxStep) + the var. Heads read once (values passed to heads.lua), NPC names cached,
label text memo (plainOf), document parts cached per opening, outer components reused in boxOnScreen,
GameIDs.variable, IMAGE_SEQUENCE single, merged continue scans, LAYER from ui.ComponentType, pass-through keyed
on the lines' parent, Rects.bounds, Dialogue render loops only the layout, Flow:Clear(keep), Flow:ApplyFollow,
Flow.scrollState, renderSoon no longer redraws the active window, highlight carries colour, settledKeep gone,
DelayedSave (src/data/delayed_save.lua), trackWindow quiet, enterGame(), inGame guards, minimums only on
settings/window change (Reader.settingsChanged), one box-gone timer (Reader.boxGoneFor) for active window +
replace lock, font change rebuilds the settings page, SettingsPage.tick, frame sizes in WindowStyle, book labels
cached + dropdown SetEntries skipped when unchanged, History.touch looks in current first.
TEMPORARY logs to read: POLL| (line timing, 27), CHAINLOG| (25), EQLOG| (26), BOXNAMES| (6).
2026-11-18 log results: EQLOG == true across fetches (rawequal false: table keys still by object), so components
compared with ==; BOXNAMES -> KNOWN_CONTINUE lists every continue box's CLICK_CONTINUE (overlays CHAT_V3_OVERLAY and
OBJBOX_OVERLAY_V2 have none and aren't looked in); continueByName/op/layout/text fallbacks deleted; CHAINLOG fired
(1189/2 put back while the chat area stayed) -> placeAll checks session.containerSet too. POLL: a message box's next
message in the same box was late (~1 s): main boxStep now also watches the box's text part (Capture.boxText; MESBOX_TEXT
/ OBJBOX_TEXT) -> requestPoll("text"). Options boxes (CHOICE_V2) never triggered "box": cause unknown;
TEMPORARY BOXCHECK| (Capture.logChoiceStates) + BOXSEEN| (main boxStep) logs added. POLL| still in.
2026-11-18 (user's call): no triggers any more. Capture.pollFast(boxShown) reads every frame while a box is on screen
or the last read found dialogue, plus 30 frames after; requestPoll, the CHAT_V3_UPDATE_INTERFACE watch, the text
trigger (Capture.boxText) all removed. main Draw order: boxStep then fastPollStep. POLL| now says "read on a frame"
or "on a server tick" (a box the per-frame reading missed). BOXCHECK|/BOXSEEN| still in for the options box.
2026-11-18: placeBox back on change tracking; OptionButtons.boxRevision (bumped when the read box changes or on a server tick's read) replaces pollCount. Continue/option-button retry limits and dump removed.
2026-11-18 blind review 3 (uncommitted, 58/58 offline, not in game): POLL readingFast declared before use; box
revision bumps on a tick only while a box is up + setting on; Reader skips box placement when nothing to place;
placeAll builds on the cover (cover owns the chat area; placeAll only containers + buttons; needs covering());
button artwork resizing REMOVED (test: click all over long/wrapped options); heads.lua deleted (capture passes plain
values, Capture.takeHeadsChange -> ChatHeads.update only on change); boxOnScreen checks every box and the frame's
read reuses it (scanAttached); readAttached reuses one table; chat heads: contentSize from PrettyUI Lua sizes,
transparency via ChatHeads.settingsChanged, cutscene via ChatHeads.cutsceneChanged; settings page rewrap waits for
its tab; active window per-frame work moved to a titleDrag overlay layout (_RegisterOverlay); title pieces copied
from PrettyUI 1.4.0's no-close layout; useNativeTransparency as a window option; window_style no _LayoutBody wrap;
GameIDs.sprite; Settings.onChanged(key) -> minimums only for MINIMUM_KEYS; restore saves once; font change one
set; hiddenKind; test hooks removed (tests/locals.lua finds locals via debug.getupvalue); GameIDs.unknown only on
dev (main.lua sets it). NOT done: document name scan kept (rule 3 allows it); bookKeys (characters switch only via
logout, plugin reboots).
TEMPORARY logs added: BOXCHECK/BOXLOADED/GETLOG (Capture.debugBoxChecks), BOXSEEN, HEADSLOTS, HEADLOG, REPLACELOG,
SHIFTLOG, PICKLOG, FULLSCREENLOG, BGCLICK, FOLLOW, WIDTH0, MEASURELOG, ROOMLOG, SELECTLOG, INTLOG, FONTLOG; POLL kept.
2026-11-18: component == is NOT reliable (two different components compared equal; continue broke): option_buttons compares by ids again (sameIds/sameComponent, incl. isInside, indexOf, walkChain top); test stubs' components now have __eq always true. Also guarded windowChanged for a replaced active window and placeAll for a changed cover host.
2026-11-18: FOLLOW answered (one frame enough for new lines/window open): FOLLOW_FRAMES 1, log removed. Picks fell back to 'the row' after the id compare: dynamicID nil/-1 normalised (dynamicOf); click log now shows the clicked dynamic id. Subtitled cutscene keeps Capture.inConversation till it ends.
2026-11-18: books dropdown picks fixed (forgetPlaces no longer replaces bookKeys; test picks after Reader.historyReloaded).
2026-11-18: 'Shown on the Dialogue tab' filters no longer hide the conversation standing in for the game's box (standsInForBox) until its dialogue is over (test in test_search).
2026-11-18: subtitle panel counts as on screen from its first line till the cutscene ends (subtitleShowing uses subtitleScene); log showed BOXSEEN 1372 -> nil ~3 ticks after the last line, before the cutscene ended.

## Review 4 (2026-11-18, uncommitted)

Done (58/58 offline): box placement checks only run with a box up (or for the one clean-up after); boxOnScreen
looks at the subtitle panel only in a cutscene and walks a box's parents only once it shows (scanAttached gone);
inChain gone (pass_through); dialogueMinWidth cache gone; PassThrough.release; one "in place" check in placeAll;
hasLiveOptions folded into standsInForBox; firstDialogueRender -> pendingView { stick = true }; titleColour;
latestActive by id; books' Select fallback and SELECTLOG gone; History.touch one loop; chat heads: no camera
pcall/false slots, refreshVisible, ChatHeads.tick takes Reader.boxGoneFor(); small dead checks and comments.

New temporary probes: BUTTONLOG (option button statics + names), CHAINLOG (chat area = first parent outside the
box?), PUTBACKLOG (component replaced before put back?), HEADPARTS (head model parts + names), GETLOG (part of an
unloaded box), LAIDOUTLOG (options box laid out again under the reader), FOLLOWLOG (a later follow frame moved the
view). Not done yet: #2 (chat head panels' per-frame place saving and turning), waiting on the user.

## Round 5 (2026-11-19, uncommitted)

- Chat head panels: place saved and heads turned only when PrettyUI moves/resizes them (dockBounds
  RememberPosition / onResize wrapped: watchPlace), new heads turned in mirror, the toggle in settingsChanged.
- Reader and separate panels: place/size followed through WindowStyle.onLaidOut (wraps _SyncOverlays), not per
  frame. Test window stand-ins now call _SyncOverlays from Show/SetSize.
- Answered and removed: PUTBACKLOG (only "gone": putBack now just checks the box is loaded), CHAINLOG (chat area
  is the parent of the first one outside the box: guess stays), PICKLOG (row match used), LAIDOUTLOG (guard
  needed), HEADSLOTS (NPC panel empties for each options box between lines). BOXSEEN/STANDIN only in cutscenes.
- Still waiting: BUTTONLOG, HEADPARTS for CHAT_V2_LEFT/overlays/V3, GETLOG unloaded, FOLLOWLOG, FULLSCREENLOG,
  BOXLOADED (full-screen), BOXCHECK, cutscene logs, older ones.

## Round 6 (2026-11-19, uncommitted)

- Fixed: windows not deleted on unload. WindowStyle.onLaidOut hooks ran during PrettyUI's Destroy (it stops a
  drag, which lays the window out) and errored on the cleared State.window, aborting Destroy. Hooks now return for
  a window that's no longer current; test stand-ins' Destroy lays out first, as PrettyUI's does.
- From the logs: capture reads the game's components directly (no pcall wrappers; GETLOG: missing/unloaded parts
  read nil); chat heads found by part name (spec.heads -> headIDs; OptionButtons.setHeadParts replaces the
  121-read modelsOf scan; overlays' names guessed as their base box's: unknown ones get reported); the full-screen
  guess from the box style removed (onDialogueStyle, fullScreen/anyStyle flags); follow is one frame everywhere
  (frames counter gone); CUTSCENEWIN removed (separate panel and reader hid correctly).
- Still waiting: BUTTONLOG with a 2- or 3-option box (then options by CHOICE_V2__OPTION_n), the end of a
  subtitled cutscene (STANDIN/ACTIVEWIN/BOXSEEN), the reader standing in during a cutscene (current dialogue
  window off), BOXCHECK, NISLOG, HEADLOG, SHIFTLOG, BGCLICK, WIDTH0, MEASURELOG, ROOMLOG.

## Round 7 (2026-11-19, committed)

- Fixed: dialogue not updating, so lines needed two or three clicks. Round 6 removed the pcall in capture's
  dynamicChildren, but some of the game's components have no IterateDynamicComponents: every read threw as a box
  changed (reported once, then silent). Guard back; test_dialogue has a text part without the method.
- Confirmed in game: window positions/sizes saved through the PrettyUI hooks; one click per line (CLICKLOG); the
  options are CHOICE_V2__OPTION_1-5 (8/13/18/23/28) whatever their number (BUTTONLOG; options could be found by
  name instead of matched to lines: not done yet); a hidden head is sometimes shown again (HEADLOG: re-hidden
  each frame, kept); xyGlobal sometimes includes the scroll (SHIFTLOG: check kept). End of a subtitled cutscene
  fine (subtitle panel unloads 2 ticks before the cutscene flags clear). Those logs and PLACELOG removed.
- Issue #8 opened: an indicator when the box can't be continued (subtitles, overlays).
- Still waiting: unload on disable (Destroy fix) in game, the reader standing in during a cutscene with the
  current dialogue window off (STANDIN/ACTIVEWIN/BOXSEEN), BOXCHECK, NISLOG, BGCLICK, WIDTH0, MEASURELOG, ROOMLOG.

## Round 8 (2026-11-19, uncommitted): single-caller and complexity review

- Applied (two review agents): GETLOG probes, cutscene_log.lua and logChecks removed (INTLOG: saved numbers come
  back as integers, so the math.tointeger conversions went; FONTLOG: every named font measures, so resolveNamed's
  fallback went); option_buttons reads components directly; capture's head reading is one loop with no stored
  component; capture() takes a place (subtitles use it); chat helpers merged; history indexOf; settings
  snapSize fallback and sizesByDistance gone; Reader.settingChanged folded into settingsChanged;
  WindowStyle.destroy; chat head functions read panel.kind (panelFor); NIS panel wrapping inlined into
  attachPanel; isLockedOpen alias, labelCache, several one-line wrappers and impossible nil checks removed;
  startPassThrough takes rects and the lines' holder.
- New dev log: CHATTYPELOG (does ChatType exist in game, with GENERAL/PUBLIC/NPC_CHAT = 0/2/116?). If so, capture
  uses the names.
- Also done: capture tells option_buttons each box's CLICK_CONTINUE part (OptionButtons.setContinuePart; the
  second list of names gone; full-screen boxes never matter, replacement is forced off with them); id.Interface
  read as number -> name only (capture's document list, interface_log).
- To test: CHATTYPELOG; dialogue continue in each box kind (speech, message, item box) still one click.

## Round 9 (2026-11-19, uncommitted)

- In game: disabling during dialogue fine. ChatType exists (GENERAL 0, PUBLIC 2, NPC_CHAT 116): capture uses the
  names; tests/run.py sets the global. The player's scripted lines come as PUBLIC, never NPC_CHAT.
- Rule (user): chatbox lines are only grouped with chatbox lines, never with a dialogue box's conversation (both the
  "join while a box is up" path and the short-lived "after a box" fix removed). Names are never taken from head
  models (speakerFromHeads, npcName/config.NPC gone): models only draw the chat head panels. Chatbox scenes last 100 quiet ticks (~60 s),
  counted through dialogue boxes too. Pair boxes: line.speakers (the pair box's name split on "and" / ",", the player by name) colours each name
  on its own in the reader (not in the current dialogue window's title, which is cut by characters).
- BOOK_INDEXED's RIGHT_ARROW added to document_arrows (incomplete detection never existed for it); check it hides
  on the last page.
- New dev logs: DOCARROWLOG (arrow-like part names of every watched window, at load); CHATTYPELOG per player line
  now shows the filtered name's first bytes (typed "A" wasn't seen as typed: the icon gap isn't an ASCII space?).

- Fixed (REOPENLOG confirmed): talking to the NPC again while its options box is up rebuilds the box, still open,
  with NEW components (the old handles keep reading where they were put). placeAll's in-place check now also
  compares each held static part with a fresh read (anyReplaced) and lays out the new ones. The earlier "never
  replaced while open" fact was wrong. Confirmed in game; REOPENLOG removed.
- Rules (user): "Clear dialogue" keeps conversations still going (Reader.stillGoing, same test as pruning).
- Uncommitted: ARCH_JOURNAL and FMC_JOURNAL_* excluded from document watching (menus, user's call); the Varrock
  Herald newspaper is a scroll (no paging). Next page arrows added from DOCARROWLOG, unverified on a last page:
  LOST_TRIBE_SYMBOL_BOOK, SLISKE1_NOTEBOOK, DND_SUMMON_BOOK, NXTWT_BOOK, SIDEBOOK (opener unknown).
- Pair box (seen in game, DOCLAYOUT/PAIRNAMELOG): TITLE_TEXT always empty, the game shows only heads. Its spec has
  namedByHeads: the one box whose speakers are named from its heads' NPC data (speakerFromHeads/npcName restored for
  it only). Legacy overlays and the pair box read by their known parts (TITLE_TEXT, CHAT_TEXT). BOXPARTSLOG,
  PAIRNAMELOG removed; DOCLAYOUT per box kept for the full-screen boxes' name parts (CHAT_LEFT/RIGHT_NAME_TEXT).
- Typed chat (CHATTYPELOG answered): a typed line's filtered name starts with "<sprite=" (the chat icon; the console
  draws it as a gap), a scripted one's with "<col=" (the title). hasIcon looks for <sprite= / <img=; the old
  leading-space rule (a console artefact) is gone; CHATTYPELOG removed. Chatbox scenes end after 50 quiet ticks
  (~30 s). AUTOLOG added: speech box text/shown/attached changes (a box detached mid-minigame, still full size).
- Watching keypresses to spot typed chat: tried and removed (user: too invasive). Don't retry.
- No-icon accounts (seen): typed and scripted player lines are identical in every chat field; kept as is (taken in a
  scene or just after a dialogue). Titles don't separate them (scripted lines carry the title too); only the icon.
  User wants the icon read from the chatbox before any message: CHATNAMELOG (interface_log, once after login) lists
  every label holding the player's name, raw, to find where the chat input shows name + icon.
- Chat icon (seen): typed lines carry an icon tag (<sprite=/<img=) before the name; scripted never do; titles (before
  or after) on both. hasIcon(tagged, name) looks only before the player's name. At login the chat input's name label
  (CHATDEFAULT__PLAYER_NAME, e.g. "<img=11>Psyman Plays <col>title</col><img=3>:"; the trailing <img=3> is on every
  account) is read once per character: an icon before the name sets the saved flag before anything is sent. Mage
  Lady's sprite icon doesn't show there (learned from her first typed line). CHATNAMELOG removed.
- Player chat lines (user's rules): icon known (chat input at login, or a typed line; saved per character as
  History.chatIcon) -> icon-less lines are scripted, taken, and can start a scene like NPC lines; typed (icon) never
  taken. No icon known -> taken only inside a scene an NPC line started (no more "just after a dialogue").

## 2026-11-20 (committed dad602b on dev, not pushed)
- Capture settings Dialogue / Game messages / Narration removed: always captured, the Dialogue tab's "Shown" filters
  decide what shows. New setting readDialogueBoxes ("Dialogue boxes", Transcribed text): off stops box polling
  (after letting go of the conversation), and masks replace, the current dialogue window and chat heads
  (Settings.replacing / activeWindowOn / chatHeadsOn). Full-screen boxes now mask replace instead of overwriting it.
- Scene timeout restarts only on NPC lines; Capture.forgetCharacter on leaving the game; chat input icon read
  counts only once the label shows the player's name.
- Pair box: saved at once, named in place when heads show (Capture.onLineChanged, was onChoiceMade), title set
  then (History.touch). Window title colours each pair name (DialogueTab.speakersMarkup).
- Message box during a cutscene = narration. Window kept up HIDE_DELAY between boxes in cutscenes.
- Number key picks count only when the options box goes within 3 ticks (typing a digit in chat no longer picks).
- Options box rebuilt with fewer options = a new box (OptionButtons.rebuilt).
- Issue #9 filed: potential stale hidden head (unverified).
- Separate panels for boxes removed: a box joins the open conversation unless the player interacted elsewhere
  (placement). "You have just been handed this item!" is saved as shown, then replaced in place by the real line if
  one follows in the same box (fillerShown); kept if the box is continued without one.
- Open: an unread box (placeholders only) stays covered past EARLY_FRAMES (cover isn't called again).

## 2026-11-20 later (committed 516269f, 83d96bc, 95972b4 on dev, not pushed; main not updated)
- 516269f: reader hidden in cutscenes only when its Dialogue tab is closed.
- 83d96bc: one "Dialogue box" menu (Settings.dialogueMode: native / reader / window / nativePlus; masked to native
  with full-screen boxes or Dialogue boxes off). "Always show dialogue box" (was "always show that window"); third
  mode labelled "Custom dialogue box". "Use the game's dialogue background" (gameBackground): RS3_UI_DIALOGUE_BACKGROUND
  behind the custom box (in a backing layer: fill then picture) and the reader's stand-in panel. Reader resize
  recursion fixed (the updated client PrettyUI lays overlays out again on a scroll refresh: readerLaidOut notes the
  size first). Scrollbar takes the transcript's right margin's place.
- 95972b4: Native + (src/ui/native_plus.lua). Heads in rings (resources/head_ring.png, a copy of the game's ring
  measured from a clean screenshot by tools/make_head_ring.py --measure; dev only: tools/). Head drawing shared in
  src/ui/head_view.lua (lift, scale, yaw overrides; clip planes; even sizes; camera shift mirrored against the
  side it was tuned on). Banded drawing shared in src/ui/banded_sprite.lua (title bar, option buttons). Options on
  AIF_NPC_CHAT_SELECTBTN_1_0..8 (hover/pressed via hooks on the game's buttons: OptionButtons.onPress etc.),
  numbers at the left end, continue RS3_BTN_GAME_DIALOGUE_CONTINUE_0..2, text centred across and down.
- Learned: the client only finds a plugin's resources/ folder when it starts (restart after adding one).
  PrettyUI is the client's built-in copy and was updated (world_map module etc.); D:\...\prettyui is older.
- Issues filed: #10 item boxes (model + ring for Native +), #11 item destroy confirmation boxes.
- Confirmed in game (2026-11-20): no dotted edge on heads (even sizes fixed it), mirrored right NPC, heads not cut
  off or vanishing, Native + in cutscenes. Optional: high-res option button copy (banded ends look squarer on tall
  buttons).
- Still TEMPORARY on dev: DOCLAYOUT sprite/font fields (for #10), ACTIVEWIN/STANDIN/BOXCHECK/AUTOLOG.
- Release: main needs resources/ with the code (not tools/ or tests/). Menu "i" wording to revisit.
- Offline: 60 of 60 tests pass, luacheck clean, no line over 120.
- e7a4f17: review fixes (continue press let go on the next box, Native + layout/camera once, shared menu-disabled
  rule), cutscene start/end always ends the conversation, two-sided unnumbered documents (clockwork book) as one page,
  settings with no effect in a mode greyed out (and shown unticked).
- f25f826: "Show Quest Helper highlights": Quest Helper's option highlight (a category-224 rectangle at an option text
  in CHOICE_V2, from its source v0.3.0) read by src/game/quest_helper.lua and marked on our options. Not a
  dependency. Confirmed in game. If Quest Helper changes how it draws (category, or no rectangle), this stops working;
  an API on its side (isWantedDialogueOption(text, index)) would be the clean fix.

## 2026-11-28 review (uncommitted on dev, on top of e87eb72 and the earlier uncommitted comment edits; untested in game)
- Fixed: a conversation saved this session, then deleted with "this session's dialogue only" on, came back
  (History forget no longer skips it; dropConversation takes its id out of storedConversationIDs). A book saved under
  a part title (the item's name) and then retitled left a duplicate (History.retitleBook splits the old title: only
  that part's pages move, renamed in place when it was the only part). Restoring the defaults now has load's font
  fallback (Settings snapFonts, shared). A half-made chat head panel is destroyed. The search cache's countdown is
  renewed once per render (SearchText.query, was SearchText.plain). Chatbox cleans the sender's name only when
  capturing.
- Deliberate, not a bug: restoring the defaults forgets chatIcon, so a player whose icon changed can clear it
  (comment at KEPT_ON_RESTORE; tests/test_chat_input_icon.lua covers it).
- Inlined: InterfaceText.getComponent, InterfaceText.isLoaded, State.isSelected.
- PAGEROOT log answered (2026-11-28, in game): on the reader's tabs page.root and page._scroll.root were the same
  width at every draw through a resize. So Flow:Width reads page._scroll.root, windows and panels are passed to the
  flows as they are, and State.pageOver and the log are gone. To check in game: the custom dialogue box, Native +
  and a separate Dialogue and Books panel still wrap and scroll their text, also after hiding and reshowing a panel.
- Option button timeouts count seconds, not frames (BoxState.seconds, summed from dt): EARLY_SECONDS = 5 (a box
  laid under the reader before its text is read), FIND_SECONDS = 3 (looking for an options box's buttons). Frames
  kept on purpose: BoxState TICK_FRAMES, the reader's SWAP_MIN/MAX_FRAMES, Flow.scrollNextFrame.
- Not done: Capture.readBox as a lookup (drafted: same length, fiddlier conditions).
- Offline: 69 of 69 tests pass (new: test_restore_fonts.lua; additions in test_history.lua and
  test_history_entries.lua; test_option_retry.lua and test_search.lua follow the changes), luacheck clean, no line
  over 120.

## 2026-11-28 later: consolidation round (uncommitted on dev, on top of c835bd8; untested in game)
- c835bd8 holds the review fixes above (not pushed, main not updated).
- New src/game/dialogue_boxes.lua: every dialogue box and its parts by the game's names (the spec tables and their
  load-time lookups, moved from capture.lua). DialogueBoxes.all / byInterface / subtitles; each spec has kind
  (speech, narration, choice), headIDs, continueButtonID (the shown button), continueClickID (the layer laid under
  the reader), continuePressedID. Capture, OptionButtons and DialogueHeads read the specs: OptionButtons.setHeadParts
  and setContinuePart are gone and OptionButtons.begin takes only the interface and the line.
- What capture read is in BoxState (setRead, readInterface/readContinue/readSignature, readVersion, continueShowing,
  newlyUp, onContinueChanged), not OptionButtons (setShowing and its six variables gone). A box that can't be laid
  under the reader is marked with BoxState.readVersion, so a new box or line gives it one more try. Dropped with it:
  the endContinue() capture's "no box" read used to cause; uncover() and placeContinue() still end the session.
- Mode tests say Settings.dialogueMode() == "reader"; State.targetFlow() replaces select(2, State.targetWindow());
  the dialogue window's title uses Flow.Measure.
- Cutscene hiding is event-driven: main's Cutscene.onChanged calls Reader.cutsceneChanged, and Reader.tick's
  "box came or went" block follows a box during a cutscene. No per-frame compare. The dialogue window shows when a
  box is up, or always (if set) outside a cutscene.
- To test in game: (1) continue and pick options in each mode (reader, custom box, Native +), including a quick
  click on a box just as it appears, and the space bar showing Native +'s button pressed; (2) a box that goes, with
  the continue arrow or button hiding with it; (3) chat heads hidden under the reader and back after; (4) a
  cutscene with dialogue: windows hide at its start, the dialogue window or reader shows with each box, all come
  back at its end; (5) an options box whose buttons can't be found is given back after 3 seconds and retried on the
  next box.
- Offline: 69 of 69 tests pass, luacheck clean, no line over 120.

## 2026-11-28 naming round (uncommitted on dev, on top of 0606727; untested in game, behaviour unchanged)
- 0606727 holds the consolidation round above, confirmed in game by the user. Issue #14 filed (chosen NPC colours).
- One name per concept:
  - Per-frame work is onFrame (Later, Reader, ChatHeads, DialogueFlash, ActiveWindow; Capture already), per
    server tick is onServerTick (Chatbox, Documents, Cutscene, BoxState; Capture already). No "tick" or "poll"
    function names; main.lua has frameSteps and serverTickSteps.
  - Options box, not choice: openOptions, lastOptionsLine, optionLooks, OPTIONS_BOXES, kind "options",
    readOptionsBox. The saved line role stays "choice".
  - Message boxes, not narration boxes: MESSAGE_BOXES, kind "message", readMessageBox (readSpeechBox too;
    READ_BOX by kind). "narration" is only a line's saved role and the Dialogue tab's kind.
  - An options box's prompt: spec.prompt / promptID (was title / titleID). CONTINUE_TEXTS (was NARRATION_SKIP).
  - A game component is `component` (was `control` in src/game); the chat area is chatArea (was host).
  - A tab's own window is a "separate window" (separateRecord, kind "separate", separateClosed, raiseSeparate,
    WindowStyle.attachNisPanel). "Panel" is left for a conversation's panel and the chat head panels.
  - Rendering: renderTab, State.renderWhenShown, renderIfChanged. Where the player is reading is the reading
    place (flow.readingPlace, State.savedReadingPlace, readingPlace()); "view" is what gets rendered.
  - standsIn everywhere; "the dialogue window" in comments (code still says active: saved setting keys).
  - Capture's dialogueShowing is gone: it was BoxState.readInterface ~= nil.
- Left as they are, because the names are saved data: settings keys (activeWindow..., readDialogueBoxes beside
  captureBooks/captureChatbox, family/size beside nameFamily/nameSize) and line roles ("choice", "narration").
- Offline: 69 of 69 tests pass, luacheck clean, no line over 120.

## 2026-11-28 naming round 2 (uncommitted on dev with round 1, on top of 0606727; untested in game)
- SAVED NAMES CHANGED (the user is the only user and said not to keep them). Settings saved under an old key go
  back to their default; a saved dialogueMode that is no longer offered ("window") falls back to the default
  (checked in Settings.load). Conversations saved before this keep their old roles: an old "choice" line shows as
  a plain line without its options, and old game messages show as narration. "Clear dialogue" removes them.
  Books are unaffected (an old book's `source` is simply taken again as `openedFrom` on its next read).
- The dialogue's own window is the custom dialogue box: src/ui/custom_box.lua (was active_window.lua), CustomBox,
  State.customBox, window key and view "customBox", Settings.customBoxOn(), mode value "custom" (was "window").
  tests/test_custom_box.lua (was test_active_window.lua).
- Settings keys: customBoxWindow, customBoxAlways, boxBackgroundColour, boxTextColour (were active...),
  readerWindow, readerOpen (were window, windowOpen), npcHeadPanel, playerHeadPanel (were ...HeadWindow),
  separateDialogueWindow, separateBooksWindow (were dialogueWindow, booksWindow), captureDialogueBoxes (was
  readDialogueBoxes), textFamily, textSize (were family, size). Label "Dialogue box text" (was "Current Dialogue
  text color").
- Line roles: "options" (was "choice"), and "narration" and "message" are separate roles (were both "narration",
  told apart by source). line.source is now only "subtitle" or "chat". A book's origin is book.openedFrom (was
  source).
- A conversation is in conversation / in progress while its box is up (Capture.inConversation), joinable while
  new dialogue would still be added to it (Capture.conversationJoinable, was conversationGoing), and not ended
  while either holds or its chatbox scene goes on (State.notEnded, History's notEnded parameter; were stillGoing,
  isGoing).
- Options that can be picked are pickable (OptionButtons.isPickable, pickableInterface, flow.pickableOptions; were
  isLive, liveInterface, liveOptions); the current conversation's panel is flow.currentPanel (was livePanel).
- Also: State.readerDismissed (was readerClosed), inSubtitledCutscene, Chatbox.sceneConversation /
  lastSceneConversation, tabPage in books_tab, chat head and head view `side` (was kind; SIDES), DialogueHeads
  addToSides / sides(), a chat head panel's `wanted` (was shown, beside visible).
- To test in game: everything once, since nearly every file changed names: each dialogue mode, options and
  continue, chat heads, separate windows, books (open one, turn pages), search, the Settings page (each control,
  and that changes save and survive `prl`), a cutscene.
- Offline: 69 of 69 tests pass, luacheck clean, no line over 120.

## 2026-11-28 readability pass (uncommitted on dev with the two naming rounds, on top of 0606727; untested in game)
- docs/NOTES.md has a Terms section: the one name for each thing. Read it first.
- Comments brought to the current terms; "under the reader" in the game modules is "under our window" (the reader,
  the separate Dialogue window or the custom dialogue box).
- Flow's methods are camelCase (flow:add, flow:rect, Flow.measure, flow:finish, ...): our own functions are
  camelCase, so a PascalCase call is always PrettyUI's or the game's.
- custom_box.lua: sizes and placeContent/keepDragArea come before the window that uses them (no forward
  declarations). reader_state.lua regrouped (windows and target, layout, colours, pages, sprites and rendering).
  Section headings added in option_buttons, capture, dialogue_tab and reader. settings_page names the label, key,
  title and build function where it used to index lists by position.
- 15 tests lost a two-line header copied from the custom box's test that didn't describe them.
- Offline: 69 of 69 tests pass, luacheck clean, no line over 120.

## 2026-11-28 second readability review (uncommitted on dev, on top of 8861c85; untested in game)
- 8861c85 holds the two naming rounds and the first readability pass.
- Three fresh readers reviewed the code cold. FIXED A BUG FROM 8861c85: reader.lua's swap record was written with
  `view =` but read as `swap.readingPlace`, so a rebuild or destroy during a rebuild lost the Dialogue tab's
  reading place.
- Renamed (misleading names): State.scrollArea (was viewArea), replaceTargetKey / madeOnTopKey, PageControls and
  src/ui/page_controls.lua (was ViewLayout), TAB_WINDOWS and taken.reader in reader.lua, slot.modelID,
  layoutSlots / headsFromBox / offCentre in chat_heads, scrollY in pass_through (was shift), panel.standsIn (was
  colour), current / lastScene in DialogueTab.render, `listed` in BooksTab.render, applyLook on Native +'s buttons,
  `unavailable` in the Settings page's conditions (was off), BoxState.withinEarlyTime (was newlyUp),
  DialogueBoxes.subtitleBox, OptionButtons.releaseButtons (was clear) and isOpenAndReplacing,
  DialogueHeads.takeChange (was changed), Settings.textFont (was font), capture's IN_PROGRESS_TICKS / JOINABLE_TICKS
  / recordPick (was choose), documents' allWindows / commonWindows / labelBlocks, history's titleFrom /
  gainsOpenedFrom, Cutscene updatePlaying.
- Added: a field list on every shared record (session, coveredArea, openOptions, openDocument, a box spec, a flow,
  the window records, State.customBox, a head slot, a chat head panel, windowStates, quest, the flashes, a search),
  and one-line notes on contracts that were invisible (emit's joinsLast, recordPick with no pick, what a box reader
  returns, takeChange recording the frame, flow.pendingScroll, the REACTIONS fields, the tab modules' optional
  hooks).
- NOT done from the reviews (see the reports' themes): moving state and constants next to their users file by
  file, per-block comments in walkChain / placeAll's settled-recheck part / setSessionOnly / Fonts.snapSize, the
  area-bounds-rect naming in pass_through, "view" in dialogue_tab's comments, the three "top" coordinate systems in
  dialogue_tab, named locals for the remaining bare boolean arguments, interface_text's label function names.
- Offline: 69 of 69 tests pass, luacheck clean, no line over 120.

## 2026-11-28 per-file readability work (uncommitted on dev with the second review, on top of 8861c85; untested in game)
- Four editors, one per group of files, did the items left from the second review: state and constants moved next
  to their users or into one commented block (capture, documents, option_buttons, chatbox, custom_box,
  settings_page, window_sizes, books_tab, reader), section headings (history, settings, main, documents, capture),
  per-block comments in the hard functions (walkChain, placeAll, setSessionOnly, retitleBook, snapSize, readBox,
  emitDocument, placeContinueButton), bare arguments named, magic numbers named or commented, callbacks saying who
  sets them. Comments, ordering and local names only; a few and/or chains became if/else where provably the same.
- Names changed in this step: InterfaceText.labelContentAndPlace / labelComponent (were visibleLabel / findLabel),
  pass_through's windowRect / scrollArea / boxBounds / optionArea / clickRects and its `active` record, reader's
  RESTYLE_ALL / RENDER_DIALOGUE / RETARGET reaction constants and local continueChanged, dialogue_tab's expanded /
  chosenText / ongoing (ongoing is now in the Terms), main.lua's event keys read_later_server_tick and
  read_later_mini_menu.
- Suggested but NOT done (each touches several files): History.saveBooks (it also writes deletions and the index),
  State.customBox.shown -> wanted, the side keys "npc"/"player" (they are left and right positions),
  HeadView.CAMERAS.sign as its own by-side table, NativePlus.optionWidth/addOption (used by every stand-in, not only
  Native +), Flow.new's bare `true` (besideScrollbar), OptionButtons' rects/bounds parameters to match pass_through.
- Possible bugs reported, NOT verified or fixed: History.setSessionOnly(true) drops an unsaved change to a loaded
  conversation; History.retitleBook renaming one part to another part of the same book skips the duplicate-page
  check; walkChain relies on a throw (caught by findChain's pcall) for a button with no parent; readSpeechBox's
  generic path returns without DialogueHeads.addToSides when it finds no labels; BooksTab.build leaves room for the
  scan button even when its sprites are missing.
- Offline: 69 of 69 tests pass, luacheck clean, no line over 120.

## 2026-11-28 bug fixes and multi-file renames (uncommitted on dev, on top of 8861c85; untested in game)
- History.retitleBook: the duplicate-page check now also runs when the pages stay in the same book (a part
  retitled as another part of its book, or a whole book retitled as one of its own parts). Test added.
- walkChain returns nil for a button with no parent instead of throwing into findChain's pcall.
- readSpeechBox's generic path (CHAT_V3, or a box whose parts the game doesn't name) treats a box with no labels
  like the text path treats blank text: forgets the taken line, adds the heads, returns true. NEEDS A GAME CHECK
  with full-screen dialogue: an empty CHAT_V3 now counts as read (was not read).
- The session-only report was not a bug: loaded conversations have ended, so they never change.
- Renames: History.saveBooksAndIndex (was saveBooks); State.customBox.wanted (was shown); Flow.new(page, { top,
  bottom, besideScrollbar }); the option button drawing moved out of native_plus.lua into
  src/ui/stand_in_options.lua (StandInOptions.buttonWidth / .add, were NativePlus.optionWidth / .addOption).
- NOT renamed, on purpose: the side keys "npc"/"player". DialogueHeads puts heads on a side by whose head it is,
  and the chat head panels float anywhere, so left/right is only true in Native +. Its comment was corrected
  instead. In the game's CHAT_V2_PAIR box the player's head can be on either side (user, 2026-11-29), but
  DialogueHeads.addToSides always puts it on the "player" side, so Native + can show a pair the other way round
  from the game. Left as it is on purpose (user, 2026-11-29): players barely notice, and the player's head needs
  placing by hand to look right, so it stays on one side.
- Still open from the list above: HeadView.CAMERAS.sign, OptionButtons' rects/bounds parameters, BooksTab's scan
  button room.
- Offline: 69 of 69 tests pass, luacheck clean.

## 2026-12-01 one list of stock option prompts (uncommitted on dev; untested in game)
- OptionPrompts.GENERIC is gone: its four prompts joined OptionPrompts.UNSAID, so no stock prompt is saved as a
  line's text. The Dialogue tab heads an unchosen options line that has no prompt with OptionPrompts.DEFAULT
  ("Select an Option"), where it used to head it with the saved generic prompt or the player's name.
- Conversations saved before this keep their generic prompt as text, which now shows as a line.
- Tests updated to save options lines with an empty prompt. Offline: 69 of 69 pass, luacheck clean.

## 2026-12-10 history saving, books, and targeted simplifications (committed 8b2d67c, 880a197; pushed)

8b2d67c also holds everything uncommitted above it (the 2026-11-28 to 12-01 rounds).

**History (`src/data/history.lua`):**
- PersistentDB is read only at boot (History.load). A conversation is written once it has ended, a book when one
  of its pages is new or changed (once per read of the document window), and the index only when an entry is added
  or deleted. A book moving to the top as it is read again is not written (the dropdown is alphabetical; the order
  only picks the book shown first and the one dropped past 200).
- "This session's dialogue only": turning it on asks first (Settings page, confirmOn) and deletes every saved
  conversation. The ones from before this session leave the history; this session's stay in memory (id >=
  firstSessionID, set at the end of load) and are saved again if it is turned off. Nothing is loaded mid-session.
- Pruning: while there are more conversations than the number kept, delete ended ones from the oldest. Ones still
  going on count towards the number but are never deleted. Main prunes before saving, so a conversation that won't
  be kept is never written (keep 0 writes nothing).
- PersistentDB's calls go through Lua functions (setEntry, deleteEntry) inside pcall. Making pcall call
  PersistentDB.SetStructuredData directly seemed to crash the game when saving (suspected: the client finds the
  calling plugin from the Lua stack). UNCONFIRMED: check that saving a conversation and a book page no longer crashes.
- Books are found by exact title and openedFrom (a book saved with no source no longer takes one later; old data).

**Books (`src/game/documents.lua`, `src/ui/books_tab.lua`):**
- Retitling is gone: a frame-by-frame log (2026-12-10: BOOK_INDEXED, BOOK_BIG, RAND_BOOK) showed the window's own
  title arriving with its text every time, so neither History.retitleBook nor a smaller safety net was kept.
  Issue #15 (parked) is about when an item's name should be used over a book's title. Not checked: the Construction
  guide (Guide to Player-Owned Housing), the other book once saved twice.
- BOOK_INDEXED's "Index" button (JUMPINDEX) is left out of the text except on the index pages, where the chapter
  buttons (BUTTON1-30) show (src/data/document_windows.lua). Pages saved before keep "Index" until read again.
- Pages skipped in a book (indexed books let the player jump ahead) get a note, "Pages 17-20 not read yet", like
  the missing-part note; the arrow only follows the book's last saved page. A page followed by another part gets
  "The rest of <part> not read yet".
- The Books tab flashes like the Dialogue tab while a page saved off screen waits and its book is open in game
  (src/ui/reader_flash.lua, renamed from dialogue_flash.lua; State.bookWaiting, Documents.documentOpen).

**Targeted simplifications (880a197, from a read-only review of over-general code):** chat heads split into sides
inside DialogueHeads.read (addToSides gone); one head slot per chat head panel; History.appendTo without the
deleted-conversation check (an ongoing conversation can't be deleted); the old saved dialogue mode check gone;
GamePlayer.name used instead of DialogueTab.playerNameIn; close-button hiding kept off the custom box (it has none);
the tab table's single-user hooks called directly (BooksTab.scanToggle, SearchBar.setScan,
ReaderFlash.dialogueTabFlashing); the colour rows written directly (colourRow); placeBlockers walks option numbers
1-5 (DialogueBoxes.MAX_OPTIONS). Kept on purpose: the confirmOn checkbox option, because PrettyUI wraps a checkbox's
onChange for its paired panels, so replacing it after creation would skip the wrapper.

**To try in game:**
1. Saving: finish a conversation and turn a book page: no crash. Relog: both are there.
2. Session-only: tick it: the confirmation shows, the box stays unticked until confirmed; confirmed, conversations
   from before this session go. Untick, finish a conversation, relog: it is there.
3. Old conversations to keep: set 2, have three conversations: during the third only the previous one is listed.
4. Books: an indexed book (Captain Dulcin's journal) shows "Index" only on pages 1-2; skipped pages get the note;
   the Books tab flashes while a page waits with the reader on another tab, and stops when the book closes or the
   tab is opened. The Construction guide saves under one title only.
5. Chat heads: a pair box shows one head per panel; resizing refits; heads go when the conversation ends.
6. Option buttons: clicks reach the game's options, also with the top options scrolled out of view; the custom
   box and Native + still continue and pick.
7. Settings: the Dialogue boxes checkbox greys out while a box is open; the accent colour's label changes with NPC
   name colours; "Show options on the game's buttons" sits after the options colour.
