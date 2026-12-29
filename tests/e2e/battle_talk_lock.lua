-- Somebody speaks while an enemy holds an interrupt the player has not been shown. The conversation locks the screen for
-- the rest of the interrupt, and the interrupt ends without a word: the lock has to go with it. It takes Joe, Mike or
-- Krott, whose turn waits for the end of what they say; for anybody else the interrupt is over at once.
local campaign = require("lib.campaign")
local battle = require("lib.battle")

ja2.waitScreen("MAINMENU_SCREEN")
campaign.assertDataSource()
campaign.startWithTeam({ "Barry", "Ivan" })

local function busy() return (ja2.cursor() or {}).shape == "busy" end
local function tactical() return ja2.state().tactical end

battle.stage{ our = { { name = "Barry", grid = 4871 }, { name = "Ivan", grid = 4711 } }, enemies = 1, distance = 40 }
battle.select("Barry")
ja2.debug("npcs", { count = 0, profiles = { "Joe" }, enemy = true })
-- the pointer rests on the world: over the HUD there is no cursor
ja2.move(700, 400)
ja2.wait(600)
ja2.expect(tactical().inCombat and tactical().ourTurn, "our turn")
ja2.expect(not busy(), "the screen is free at first")

ja2.debug("talk", "Joe")
ja2.waitUntil(function() return ja2.popup().kind == "talk" end, 10000, "the conversation to open")
ja2.debug("interrupt", "Joe")
ja2.wait(200)
ja2.expect(not tactical().ourTurn, "he speaks in his interrupt")
ja2.wait(1000)
ja2.key("escape")
ja2.waitUntil(function() return ja2.popup().kind ~= "talk" end, 10000, "the conversation to close")
ja2.waitUntil(function() return tactical().ourTurn end, 30000, "the interrupt to end")
ja2.move(710, 410)
ja2.wait(1000)
ja2.expect(tactical().inCombat and tactical().ourTurn, "our turn goes on")
ja2.expect(not busy(), "and the screen is free again")
ja2.log("battle_talk_lock: ok")
