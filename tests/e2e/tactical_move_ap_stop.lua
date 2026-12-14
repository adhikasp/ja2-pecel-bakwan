-- #426: a confirmed turn-based move exceeding one turn's AP stops on the last
-- affordable tile. It is idle, even though the player can continue next turn.
local campaign = require("lib.campaign")
local battle = require("lib.battle")
campaign.assertDataSource()
campaign.startWithTeam({ "Barry", "Grunty" })
local turn = battle.stage{
	our = { { name = "Barry", grid = 4871 }, { name = "Grunty", grid = 4711 } },
	enemies = { units = { { grid = 4718, direction = 6, weapon = "GLOCK_17" } } },
}
ja2.expect(turn.inCombat and turn.ourTurn, "movement fixture starts on the player's turn")
ja2.expect(battle.select(1), "Barry is selected")
local function barry() return battle.merc("Barry") end
local start = barry()
ja2.camera{ grid = start.gridNo, instant = true }
ja2.step(6)
local longTarget = start.gridNo - 14
local x, y = ja2.gridPos(longTarget)
ja2.move(x, y)
ja2.step(8)
ja2.expect(ja2.gridAt(x, y) == longTarget, "goal remains under the pointer")
ja2.click(x, y) -- plot, then confirm
ja2.click(x, y)
ja2.step(6)
local moving = barry()
print(("Route: grid=%d final=%d goal=%d AP=%d idle=%s"):format(
	moving.gridNo, moving.finalDestination, longTarget, moving.ap, tostring(ja2.idle())))
ja2.expect(moving.finalDestination == longTarget and not ja2.idle(),
	"confirmed route is in flight")
ja2.waitUntil(function() return barry().ap == 0 end, 5000, "Barry spends his movement AP")
local beforeStopWait = ja2.time()
local ok, err = pcall(ja2.waitIdle, 600)
local stopWait = ja2.time() - beforeStopWait
local stopped = barry()
ja2.expect(stopped.gridNo ~= start.gridNo and stopped.gridNo ~= longTarget, "Barry stopped on a tile short of the goal")
print(("AP stop: grid=%d goal=%d final=%d AP=%d idle=%s wait=%dms"):format(
	stopped.gridNo, longTarget, stopped.finalDestination, stopped.ap, tostring(ja2.idle()), stopWait))
ja2.click{ id = "tac.endturn" }
ja2.waitUntil(function() return ja2.state().tactical.ourTurn and barry().ap > 0 end, 12000, "the next player turn")
local beforeWait = ja2.time()
ja2.waitIdle(12000) -- includes the player-turn announcement and camera centring
print(("Next turn: grid=%d final=%d AP=%d idle=%s wait=%dms"):format(
	barry().gridNo, barry().finalDestination, barry().ap,
	tostring(ja2.idle()), ja2.time() - beforeWait))
ja2.expect(ok and stopWait < 600, "waitIdle at the AP stop must be short: " .. tostring(err))
ja2.expect(stopped.finalDestination == stopped.gridNo, "the AP halt clears the active destination immediately")
ja2.expect(barry().gridNo == stopped.gridNo, "Barry did not resume automatically")
ja2.expect(barry().finalDestination == stopped.gridNo, "the stopped tile is the active destination")
ja2.expect(ja2.idle(), "the new turn settles without a new move order")

ja2.expect(battle.tactical().inCombat, "Grunty keeps the enemy engaged")
ja2.expect(battle.select(1), "Barry is selected to continue")
ja2.key("end") -- Continue Path, not a new walk order.
ja2.waitIdle(5000)
local resumed = barry()
print(("Continue Path: grid=%d final=%d AP=%d idle=%s"):format(
	resumed.gridNo, resumed.finalDestination, resumed.ap, tostring(ja2.idle())))
ja2.expect(resumed.gridNo == longTarget and resumed.finalDestination == longTarget, "Continue Path reaches the original goal")
