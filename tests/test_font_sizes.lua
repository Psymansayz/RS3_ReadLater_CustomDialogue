-- "Show the current dialogue in its own window": shown with a dialogue box (or always), takes the
-- game's box and the option picking from the reader, and shows only the dialogue in progress.
local F = require("tests/reader_fixture")()
local page, sliders, combos, texts, PrettyUI, Settings = F.page, F.sliders, F.combos, F.texts, F.PrettyUI, F.Settings
local Reader = F.Reader
Settings.values.size, Settings.values.nameSize = 16, 16 -- (written when both defaulted to 16)
assert(Settings.values.nameFamily == 7, "names default to Cinzel (the game's dialogue box)")
Settings.values.nameFamily = 3 -- (Noto Sans Bold, as saved: what follows starts from it)
F.init()
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end

-- combos[1]: books; [2] text font; [3] names font. sliders[1] text size, [2] names size.
local textCombo, nameCombo = combos[2], combos[3]
local textSlider, nameSlider = sliders[1], sliders[2]
-- A font changed: its slider given the new font's range in place (the page not made again).
local function changeFont(combo, entryID)
    local slidersBefore, combosBefore = #sliders, #combos
    combo.options.onChange(combo, entryID, nil, ui.SelectionChangeEvent.SELECTED)
    Reader.tick(0.05)
    assert(#sliders == slidersBefore and #combos == combosBefore, "the page not made again")
end
assert(textSlider.min == 9 and textSlider.max == 70, "Noto Sans: 9 to 70 (" .. textSlider.min .. "-" .. textSlider.max .. ")")
assert(nameSlider.min == 10 and nameSlider.max == 50, "names: Noto Sans Bold, 10 to 50 (" .. nameSlider.min .. "-" .. nameSlider.max .. ")")
assert(textCombo.selected == 1 and nameCombo.selected == 3, "the saved fonts selected: Noto Sans, Noto Sans Bold")
assert(Settings.values.nameFamily == 3, "the saved names font")
-- Menu entries: the name, then the sizes.
local function entryFor(combo, entryID)
    for _, e in ipairs(combo.entries) do if e.id == entryID then return e.label end end
end
local noto = entryFor(textCombo, 1)
assert(noto == "Noto Sans (9-70)", "entry: " .. noto)
assert(entryFor(textCombo, 8):match(" %(15%)$"), "one size: " .. entryFor(textCombo, 8))
for _, e in ipairs(nameCombo.entries) do assert(not e.label:find("Same as text", 1, true), "no \"same as text\" any more") end
assert(#nameCombo.entries == #textCombo.entries, "the names menu: the same fonts as the text's")
for _, e in ipairs(textCombo.entries) do assert(not e.label:find("<", 1, true), "no tags: " .. e.label) end

-- The two sizes are separate.
textSlider.options.onChange(textSlider, 20)
assert(Settings.values.size == 20 and Settings.values.nameSize == 16, "text size alone")
nameSlider.options.onChange(nameSlider, 30)
assert(Settings.values.nameSize == 30 and Settings.values.size == 20, "names size alone")
assert(Settings.nameFont().size == 30 and Settings.font(false).size == 20, "fonts follow")

-- A text font with a smaller range: the slider and the size come within it.
changeFont(textCombo, 5) -- Verdana: 11-15
assert(Settings.values.family == 5 and textSlider.min == 11 and textSlider.max == 15, "Verdana's range")
assert(Settings.values.size == 15 and textSlider.value == 15, "20 pulled in to 15")
-- The names' font is its own: the text's change leaves it (and its size) as it was.
assert(Settings.values.nameFamily == 3 and nameSlider.min == 10 and nameSlider.max == 50 and Settings.values.nameSize == 30,
    "names left alone")
-- A one-size font: its slider can't move.
changeFont(nameCombo, 8) -- Museo Sans Heavy Italic: 15
assert(nameSlider.disabled == true and Settings.values.nameSize == 15, "one size: slider off")
for i = #texts, 1, -1 do -- (the newest: the Settings page may have been made again)
    local t = texts[i]
    if t.content and t.content:find("^Names and headings size") then
        assert(t.content:find("comes in one size"), "note: " .. t.content)
        break
    end
end
changeFont(nameCombo, 7) -- Cinzel 12-90
assert(nameSlider.disabled == false and nameSlider.min == 12 and nameSlider.max == 90, "Cinzel 12-90")
assert(Settings.values.nameSize == 15, "15: a Cinzel size, kept")
-- + and -: the next size Cinzel has (12 13 15 18 25 35 48 72 90), as PrettyUI's buttons do it (value + 1).
local function press(slider, direction)
    slider.value = slider.value + direction
    slider.options.onChange(slider, slider.value)
end
nameSlider.value = 15
press(nameSlider, 1)
assert(Settings.values.nameSize == 18 and nameSlider.value == 18, "+ from 15: 18, got " .. Settings.values.nameSize)
press(nameSlider, 1)
assert(Settings.values.nameSize == 25 and nameSlider.value == 25, "+ from 18: 25")
press(nameSlider, -1)
assert(Settings.values.nameSize == 18, "- from 25: 18")
press(nameSlider, -1) press(nameSlider, -1) press(nameSlider, -1) press(nameSlider, -1)
assert(Settings.values.nameSize == 12, "down to the smallest, and no further: " .. Settings.values.nameSize)
-- A click on the track: the nearest size.
nameSlider.value = 40 nameSlider.options.onChange(nameSlider, 40)
assert(Settings.values.nameSize == 35 and nameSlider.value == 35, "clicked at 40: 35")
nameSlider.value = 60 nameSlider.options.onChange(nameSlider, 60)
assert(Settings.values.nameSize == 72, "clicked at 60: 72 (nearer than 48)")
-- A drag: the nearest as it goes, even one step at a time (no jumping ahead).
nameSlider.dragStart = { value = 72, mouseX = 0 }
nameSlider.value = 71 nameSlider.options.onChange(nameSlider, 71)
assert(Settings.values.nameSize == 72 and nameSlider.value == 72, "dragged to 71: stays at 72")
nameSlider.value = 50 nameSlider.options.onChange(nameSlider, 50)
assert(Settings.values.nameSize == 48, "dragged to 50: 48")
nameSlider.dragStart = nil
-- A font without the size: moved to its nearest.
changeFont(textCombo, 6) -- Palatino: 14, 18
assert(Settings.values.size == 14 and textSlider.value == 14, "15 in Palatino: 14, got " .. Settings.values.size)
press(textSlider, 1)
assert(Settings.values.size == 18, "+ from 14: 18")
press(textSlider, -1)
assert(Settings.values.size == 14, "- from 18: 14")
print("ok")
