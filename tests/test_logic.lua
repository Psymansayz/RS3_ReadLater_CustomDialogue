store = {}
PersistentDB = {
  GetStructuredData = function(_, k) return store[k] end,
  SetStructuredData = function(_, k, v) store[k] = v return true end,
}
id = { Interface = {}, Font = setmetatable({ NOTOSANS_16 = 211, NOTOSANS_BOLD_16 = 171 }, { __index = function() return -1 end }) }
config = { Font = { FromID = function(i) return { baseline = 18 } end } }
local function show(s) return (tostring(s):gsub("[\128-\255]", function(c) return "\\" .. c:byte() end)) end
local function eq(a, b, what) if a ~= b then error(what .. ": got [" .. show(a) .. "] want [" .. show(b) .. "]", 2) end end

local T = require("src/data/text_clean")
eq(T.plain("Mage\160Lady"), "Mage Lady", "nbsp")
eq(T.plain("Mage\194\160Lady"), "Mage Lady", "the player's name's UTF-8 nbsp")
eq(T.plain("sell it in<br>Varrock  for a <col=ff0000>profit</col>."), "sell it in Varrock for a profit.", "tags")
eq(T.plain("caf\233 ok"), "caf\233 ok", "keeps Latin-1 e-acute")
eq(T.escape("a<b"), "a<lt>b", "escape")
eq(T.markup("<col=ff0000>Mage\160Lady</col>"), "<col=ff0000>Mage Lady</col>", "markup nbsp")

id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
Player = { GetEntity = function() return { displayName = "" } end }
local C = require("src/game/capture")
local Chatbox = require("src/game/chatbox")
local Documents = require("src/game/documents")
local function poll() C.readBox(C.boxOnScreen()) C.onServerTick() Chatbox.tick() Documents.poll() end -- (as main.lua's server tick)
-- (each line as capture gives it: { text, markup })
local function asLines(texts)
  local out = {}
  for i, text in ipairs(texts) do out[i] = { text = text } end
  return out
end
local p = Documents.joinParagraphs(asLines{"-- Ticker --", "", "Tick! This device can count", "whatever you want; just tick", "it, check the count whenever",
  "you like and announce it to", "your friends when you need", "to. You must reset the ticker", "before you put it in your", "bank.", "", ""})
eq(#p, 2, "ticker paragraphs")
eq(p[1].text, "Ticker", "heading text"); eq(p[1].heading, true, "heading flag")
eq(p[2].text, "Tick! This device can count whatever you want; just tick it, check the count whenever you like and announce it to your friends when you need to. You must reset the ticker before you put it in your bank.", "body")
local q = Documents.joinParagraphs(asLines{"-- Voting Hat and Counting", "Orb --", "You can change the hat", "colour of a well-", "known hat."})
eq(q[1].text, "Voting Hat and Counting Orb", "wrapped heading"); eq(q[2].text, "You can change the hat colour of a well-known hat.", "hyphen join")

local S = require("src/data/settings")
S.load("x"); eq(S.values.size, 20, "default size")
local f = S.font(false); eq(f.id, 211, "font id"); eq(f.size, 16, "font size")
eq(S.font(true).id, 171, "bold font")
S.set("size", 40); eq(S.font(false).size, 16, "falls back to nearest existing")

local H = require("src/data/history")
H.load("Mage Lady")
H.addLine({role="npc", speaker="Silk trader", text="Do you want to buy any fine silks?"}, true)
H.addLine({role="player", speaker="Mage Lady", text="How much are they?"}, false)
eq(#H.conversations, 1, "one conversation"); eq(H.conversations[1].title, "Silk trader", "title")
eq(H.setBookPage("Toolonomicon", 1, {{text="a"}}), true, "new page")
eq(H.setBookPage("Toolonomicon", 1, {{text="a"}}), false, "same page")
eq(H.setBookPage("Toolonomicon", 2, {{text="b"}}), true, "page 2")
-- Saved: each book under a key of its own ("history:<name>:b:<id>").
H.save(function() return false end)
local savedPages = nil
for key, value in pairs(store) do
  if key:find("^history:Mage Lady:b:") and value.title == "Toolonomicon" then savedPages = #value.pages end
end
eq(savedPages, 2, "saved pages")
print("all logic tests passed")
