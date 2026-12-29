-- Leaving a sector by its edge with everybody (squad.leave in lib/squad.lua): nobody goes while one of them is too far
-- from the edge, and then all of them go. The same for a way out on a tile (squad.through). docs/automation.md "The whole squad".
local campaign = require("lib.campaign")
local battle = require("lib.battle")
local squad = require("lib.squad")

ja2.waitScreen("MAINMENU_SCREEN")
campaign.assertDataSource()
campaign.startWithTeam({ "Barry", "Ivan" })

local from = ja2.state().sector
ja2.debug("clearenemies")
ja2.step(5)
local function told(r)
	ja2.log(("%s to %s, %s min, squad %s: %s"):format(r.why, tostring(r.to), tostring(r.minutes), tostring(r.squad),
		tostring(r.message)))
	return r
end
local function put(name, x, y)
	ja2.debug("teleport", { merc = name, grid = squad.at(x, y) })
	ja2.step(4)
	ja2.waitIdle()
end

-- In the middle of the map there is no way out by the edge.
local r = told(squad.leave("east"))
ja2.expect(not r.ok, "nobody leaves from the middle of the map, got " .. r.why)
ja2.expect(ja2.popup().kind == "none", "no menu is left open")

-- One at the edge, one far away: both stay.
put("Ivan", 118, 42)
r = told(squad.leave("east"))
ja2.expect(not r.ok and r.why == "not_all", "Barry is too far away, got " .. r.why)
ja2.expect(ja2.popup().kind == "none", "the menu is closed again")
ja2.expect(#battle.mercs() == 2, "both are still in the sector")

-- Both there: both go.
put("Barry", 119, 43)
r = told(squad.leave("east"))
ja2.expect(r.ok and r.why == "left", "both leave, got " .. r.why)
ja2.expect(r.to == "A10", "to the sector in the east, got " .. tostring(r.to))
for _ = 1, 60 do
	if ja2.state().sector ~= from then break end
	ja2.wait(1000)
end
ja2.log("sector " .. tostring(from) .. " -> " .. tostring(ja2.state().sector) .. ", screen " .. ja2.state().screen)
ja2.expect(#battle.mercs() ~= 1, "nobody was left behind")

-- The same through a tile. The hatch in A10 leads nowhere as long as nobody has opened it, no more than plain ground does.
ja2.waitScreen("GAME_SCREEN")
ja2.waitIdle()
ja2.debug("clearenemies")
ja2.step(5)
put("Ivan", 48, 50)
put("Barry", 48, 49)
for _, tile in ipairs{ { 47, 49 }, { 50, 52 } } do
	r = told(squad.through(tile[1], tile[2]))
	ja2.expect(not r.ok and r.why == "no_exit", "no way out there, got " .. r.why)
	ja2.expect(ja2.popup().kind == "none", "no menu is left open")
end
ja2.expect(not pcall(squad.through, 47), "a tile needs x and y")

-- In a fight nobody leaves unless told so (opts.fight), and then in our turn.
battle.stage{
	our = {
		{ name = "Barry", grid = squad.at(119, 43), direction = 6 },
		{ name = "Ivan", grid = squad.at(118, 42), direction = 6 },
	},
	enemies = { count = 1, class = "administrator", weapon = "GLOCK_17", grids = { squad.at(112, 43) } },
	clear = true,
}
ja2.expect(ja2.state().tactical.inCombat, "a fight is on")
from = ja2.state().sector
r = told(squad.leave("east"))
ja2.expect(not r.ok and r.why == "combat", "not in a fight, got " .. r.why)
r = told(squad.leave("east", { fight = true }))
ja2.expect(r.ok and r.why == "left", "both leave the fight, got " .. r.why)
for _ = 1, 60 do
	if ja2.state().sector ~= from then break end
	ja2.wait(1000)
end
ja2.expect(ja2.state().sector ~= from, "they are out of the sector")
