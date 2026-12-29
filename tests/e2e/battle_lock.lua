-- The lock an action of our own merc holds over the tactical screen goes when the fight does: an action still running
-- as combat ends has nobody left to give the screen back. docs/automation.md "Tactical".
local campaign = require("lib.campaign")
local battle = require("lib.battle")

ja2.waitScreen("MAINMENU_SCREEN")
campaign.assertDataSource()
campaign.startWithTeam({ "Barry", "Ivan" })

local function busy() return (ja2.cursor() or {}).shape == "busy" end

battle.stage{ our = { { name = "Barry", grid = 4871 }, { name = "Ivan", grid = 4711 } }, enemies = 1, distance = 40 }
ja2.expect(ja2.state().tactical.inCombat, "the fight is on")
-- the pointer rests on the world: over the HUD there is no cursor
ja2.move(700, 400)
ja2.wait(600)
ja2.expect(not busy(), "the screen is free at first")
ja2.debug("uilock")
ja2.step(2)
ja2.expect(busy(), "an action holds the screen: " .. tostring((ja2.cursor() or {}).shape))

ja2.debug("clearenemies") -- nobody is left who could start the fight again
ja2.debug("endcombat")
ja2.waitUntil(function() return not ja2.state().tactical.inCombat end, 10000, "the fight ends")
ja2.step(2)
ja2.expect(not busy(), "and the screen is free again")

-- Out of combat nothing but the 25 second safety net lets go of a stray lock.
ja2.debug("uilock")
ja2.step(2)
ja2.expect(busy(), "a stray lock holds the screen")
ja2.waitUntil(function() return not busy() end, 40000, "the safety net to let go of it")

-- Loading a game drops the lock of the one it replaces.
ja2.save("lock")
ja2.wait(1000)
ja2.debug("uilock")
ja2.step(2)
ja2.expect(busy(), "the lock is on again")
ja2.load("lock", 60000)
ja2.move(700, 400)
ja2.wait(1500)
ja2.expect(not busy(), "the loaded game is free of it")

-- A game saved while an action holds the screen has its clock locked: nobody is left to unlock it after loading.
local function clockRuns(what)
	local before = ja2.state().time.totalSeconds
	ja2.wait(5000)
	ja2.expect(ja2.state().time.totalSeconds > before, "the clock runs " .. what)
end
clockRuns("before")
ja2.debug("uilock")
ja2.step(2)
ja2.expect(busy(), "the lock is on for the save")
ja2.save("locked")
ja2.wait(1000)
ja2.load("locked", 60000)
ja2.move(700, 400)
ja2.wait(1500)
clockRuns("in the game saved under a lock")
ja2.key("pause")
ja2.wait(500)
ja2.expect(ja2.state().time.paused, "the player pauses")
ja2.key("pause")
ja2.wait(500)
ja2.expect(not ja2.state().time.paused, "and goes on")
clockRuns("after the pause")

battle.select("Barry")
ja2.expect(battle.merc("Barry").gridNo ~= nil, "Barry is there")
ja2.log("battle_lock: ok")
