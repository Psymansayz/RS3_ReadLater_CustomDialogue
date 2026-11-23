-- "Show the current dialogue in its own window": shown with a dialogue box (or always), takes the
-- game's box and the option picking from the reader, and shows only the dialogue in progress.
local F = require("tests/reader_fixture")()
local windows, pages, checkboxes, spriteNames, Settings = F.windows, F.pages, F.checkboxes, F.spriteNames, F.Settings
local History, Reader = F.History, F.Reader
History.addLine({ role = "npc", speaker = "Hans", text = "Hello." }, true)
History.addLine({ role = "npc", speaker = "Bob", text = "Axes!" }, true)
F.init()
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end



local reader = windows[1]
local function checkboxFor(value)
  for _, c in ipairs(checkboxes) do
    for _, item in ipairs(c.items) do if item.value == value then return c, item end end
  end
end
-- (No "let clicks through the reader" any more: the reader takes clicks; its panels that open and close too.)
assert(reader.clickThroughOn ~= true, "the reader takes clicks")

-- An empty Dialogue tab: a "nothing here yet" panel, closed for good with its X.
History.clearDialogue(require("src/ui/reader_state").stillGoing)
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
local function welcomeText()
  for _, c in ipairs(pages[1].content.children) do
    if not c.destroyed and type(c.content) == "string" and c.content:find("Nothing here yet", 1, true) then return c end
  end
end
assert(welcomeText() ~= nil, "the panel says so")
local x
for _, c in ipairs(pages[1].content.children) do
  if not c.destroyed and c.spriteID and spriteNames[c.spriteID] == "RS3_BTN_MODAL_WINDOW_1_CLOSE_NML" then x = c end
end
assert(x ~= nil and x.hooks and x.hooks.ONCLICK, "it has an X")
x.hooks.ONCLICK()
for _ = 1, 3 do Reader.tick(0.5) end
assert(welcomeText() == nil and Settings.values.welcomeDismissed == true, "closed: gone, and remembered")
-- Still gone after more clearing and redrawing.
History.clearDialogue(require("src/ui/reader_state").stillGoing)
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(welcomeText() == nil, "not back")
print("ok")
