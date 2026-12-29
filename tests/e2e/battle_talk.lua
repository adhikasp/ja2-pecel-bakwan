-- Somebody talks to the player in a fight, as Joe or the queen may before they attack. The helpers say so, hear them out
-- and close the panel, instead of waiting for a game that waits for the player.
local campaign = require("lib.campaign")
local battle = require("lib.battle")
local screen = require("lib.screen")
local squad = require("lib.squad")

ja2.waitScreen("MAINMENU_SCREEN")
campaign.assertDataSource()
campaign.startWithTeam({ "Barry", "Ivan" })

battle.stage{ our = { { name = "Barry", grid = 4871 }, { name = "Ivan", grid = 4711 } }, enemies = 1, distance = 40 }
battle.select("Barry")
ja2.debug("npcs", { count = 0, profiles = { "Joe" } })

local function talking() return ja2.popup().kind == "talk" end
local function joeTalks()
	ja2.debug("talk", "Joe")
	ja2.waitUntil(talking, 10000, "the conversation to open")
end

ja2.expect(battle.hearOut() == nil, "nobody talks: nothing to hear")
ja2.expect(not squad.look():find("TALKS", 1, true), "and no mark in the overview")

joeTalks()
local look, words = squad.look(), screen.read()
ja2.expect(look:find("Joe TALKS", 1, true), "the overview says who talks: " .. look)
ja2.expect(words:find("TALK: Joe", 1, true), "so does the screen: " .. words)
local name, line = battle.hearOut()
ja2.expect(name == "Joe" and line and line ~= "", ("heard %s: %s"):format(tostring(name), tostring(line)))
ja2.expect(not talking(), "the panel is closed")

joeTalks()
battle.settle()
ja2.expect(not talking(), "settling hears them out too")

joeTalks()
local report, why = battle.endTurn()
ja2.expect(report and report.reason == "talk", "the end of the turn stops for them: " .. tostring(why or report.reason))
ja2.expect(report.text:find("^Joe: "), "and says who it is: " .. report.text)
battle.hearOut()
ja2.expect(not talking(), "the panel is closed again")
ja2.log("battle_talk: ok")
