-- Leaving a sector by its edge with everybody (squad.leave in lib/squad.lua): nobody goes while one of them is too far
-- from the edge, and then all of them go. docs/automation.md "The whole squad".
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
