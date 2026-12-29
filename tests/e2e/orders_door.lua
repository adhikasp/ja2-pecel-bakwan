-- orders.door at the double front door of the hospital in Cambria (F8): each leaf is a door on its own tile, opened and
-- shut without touching the other. docs/automation.md "Orders".
local campaign = require("lib.campaign")
local orders = require("lib.orders")
local squad = require("lib.squad")

ja2.waitScreen("MAINMENU_SCREEN")
campaign.assertDataSource()
campaign.startWithTeam({ "Barry", "Ivan" })
campaign.enterSector{ sector = "F8", clear_enemies = true }
ja2.waitIdle()

local north, south = squad.at(114, 67), squad.at(114, 68)
ja2.debug("teleport", { merc = "Barry", grid = squad.at(117, 68) })
ja2.debug("teleport", { merc = "Ivan", grid = squad.at(120, 71) })
ja2.waitIdle()

-- the leaf as the text map draws it
local function open(grid)
	local c = ja2.ground{ grid = grid, radius = 0 }.rows[1]
	ja2.expect(c == "+" or c == "'", ("a door stands at %d,%d, got %q"):format(grid % 160, grid // 160, c))
	return c == "'"
end
local function door(grid, want, why)
	local r = orders.door("Barry", grid, want)
	ja2.log(("%s %d,%d: %s (it was %s) %s"):format(want, grid % 160, grid // 160, r.why, tostring(r.door), tostring(r.message)))
	ja2.expect(r.ok and r.why == why, ("%s: expected %s, got %s"):format(want, why, r.why))
	ja2.expect(open(grid) == (want == "open"), "and the door is as he was told")
end

ja2.expect(not open(north) and not open(south), "both leaves are shut")
door(north, "close", "already")
door(north, "open", "done")
ja2.expect(not open(south), "the south leaf is still shut")
door(south, "open", "done")
ja2.expect(open(north), "the north leaf is still open")
door(north, "open", "already")
door(north, "close", "done")
ja2.expect(open(south), "the south leaf is still open")
door(south, "close", "done")

local r = orders.door("Barry", squad.at(120, 64), "open")
ja2.expect(not r.ok and r.why == "no_door", "no door on the lawn, got " .. r.why)
ja2.log("orders door OK")
