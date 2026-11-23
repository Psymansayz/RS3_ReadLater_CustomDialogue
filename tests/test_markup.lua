local T = require("src/data/text_clean")
assert(T.markup("Plain text.") == nil, "no colour: nil")
local m = T.markup("Bring me <col=ff0000>three</col> bones<br>now.")
assert(m == "Bring me <col=ff0000>three</col> bones now.", m)
m = T.markup("<COL=00FF00>Green</COL> is <lt>3 <img=3>")
assert(m == "<COL=00FF00>Green</COL> is <lt>3 <img=3>", m)
-- Only escapes and line breaks: no formatting.
assert(T.markup("x <lt>3<br>y") == nil, "escapes and breaks alone: nil")
-- Underlines kept too (the Fairy dossier's names, seen in game), with or without a colour of their own.
m = T.markup("<u>Ork teeth:</u> <br><br>Crude and brutal.")
assert(m == "<u>Ork teeth:</u> Crude and brutal.", m)
m = T.markup("<u=ff0000>Red line</u> and <col=00ff00>green</col>")
assert(m == "<u=ff0000>Red line</u> and <col=00ff00>green</col>", m)
-- Any other formatting the game draws is kept as it gave it.
m = T.markup("<str>Crossed out</str> and <shad=000000>shadowed</shad>")
assert(m == "<str>Crossed out</str> and <shad=000000>shadowed</shad>", m)
assert(T.plain("<u>Ork teeth:</u> rest") == "Ork teeth: rest")
assert(T.plain("Bring me <col=ff0000>three</col> bones.") == "Bring me three bones.")
assert(T.plain("x <lt>3 y") == "x <3 y", T.plain("x <lt>3 y"))

-- Chat may come from players: only look-changing tags survive, everything else goes or is escaped.
m = T.safeMarkup("<col=ff0000>Red</col> <u>u</u> <str>s</str> <shad=000000>sh</shad>")
assert(m == "<col=ff0000>Red</col> <u>u</u> <str>s</str> <shad=000000>sh</shad>", m)
m = T.safeMarkup("<img=3>Hi <col=ff0000>there</col> <size=99>big</size> <col=red>x</col>")
assert(m == "Hi <col=ff0000>there</col> big x</col>", m) -- A stray closing tag only ends a colour.
m = T.safeMarkup("a < b <col=00ff00>c</col> > d")
assert(m == "a <lt> b <col=00ff00>c</col> <gt> d", m)
m = T.safeMarkup("<<col=ff0000>>x\6img=1\7")
assert(m == "<lt><col=ff0000><gt>ximg=1", m)
assert(T.safeMarkup("<img=3>Only an icon") == nil, "no safe tags: nil")
print("ok")
