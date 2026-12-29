-- A fight the way a player knows it: what ja2.playerView() leaves out and when it shows up (issue #458), what
-- battle.endTurn reports when an enemy walks into view (issue #457), aimed shots with a lowest chance and a move
-- under fire (issue #456), and a tank, which bullets do nothing to. docs/automation.md "Playing a fight".
local campaign = require("lib.campaign")
local battle = require("lib.battle")
local changes = require("lib.changes")
local orders = require("lib.orders")
local squad = require("lib.squad")

ja2.waitScreen("MAINMENU_SCREEN")
campaign.assertDataSource()
campaign.startWithTeam({ "Barry", "Ivan" })

-- Two enemies stand in view and two do not. Fast, sharp mercs, so that they interrupt whoever walks up.
local stats = { level = 9, agility = 99, dexterity = 99, marksmanship = 95, life = 90, bleeding = 0 }
battle.stage{
	our = {
		{ name = "Barry", grid = 4871, direction = 2, stats = stats },
		{ name = "Ivan", grid = 4711, direction = 2, stats = stats },
	},
	enemies = { count = 4, class = "administrator", weapon = "GLOCK_17", grids = { 5195, 5371, 5533, 6951 } },
	clear = true,
}

local function everyone()
	battle.usePlayerView(false)
	local list = battle.enemies()
	battle.usePlayerView(true)
	return list
end
local function has(list, kind)
	for _, c in ipairs(list) do if c.kind == kind then return c end end
end
-- The view against the full list: the same tiles as the enemies the game draws, and no other.
local function compare(when)
	local visible, hidden, shown = 0, 0, {}
	for _, e in ipairs(ja2.playerView().inSight) do shown[e.gridNo] = true end
	for _, e in ipairs(everyone()) do
		if e.visible then
			visible = visible + 1
			ja2.expect(shown[e.gridNo], ("%s: the enemy at %d is in sight and in the view"):format(when, e.gridNo))
		else
			hidden = hidden + 1
			ja2.expect(not shown[e.gridNo], ("%s: the enemy at %d is not in sight and not in the view"):format(when, e.gridNo))
		end
	end
	ja2.expect(#battle.enemies() == visible, ("%s: the helpers know %d enemies, got %d"):format(when, visible, #battle.enemies()))
	return visible, hidden
end

battle.usePlayerView(true)
local visible, hidden = compare("at the start")
ja2.log(("in sight %d, not in sight %d"):format(visible, hidden))
ja2.expect(visible > 0 and hidden > 0, "some enemies are in sight and some are not")
for _, e in ipairs(ja2.playerView().inSight) do
	ja2.expect(type(e.health) == "string" and e.life == nil, "the view has an enemy's health in words, as the game shows it")
end

-- End turns until one of the hidden ones has come into view, and look at each report on the way.
local reasons, seen = {}, nil
for _ = 1, 8 do
	local report, why = battle.endTurn()
	ja2.expect(report, "the turn ends: " .. tostring(why))
	ja2.log("end of turn: " .. report.reason .. "\n" .. changes.describe(report.changes))
	reasons[report.reason] = true
	if report.reason == "interrupt" then
		ja2.expect(battle.tactical().ourTurn and battle.tactical().interrupt, "after an interrupt the mercs can act")
	end
	compare("after " .. report.reason)
	seen = seen or has(report.changes, "enemy_seen")
	if report.reason ~= "interrupt" and report.reason ~= "your_turn" then break end
	if seen and reasons.interrupt then break end
end
ja2.expect(reasons.interrupt, "an interrupt stops the end of the turn")
ja2.expect(seen, "an enemy who was out of sight came into view, and the report says so")
ja2.expect(battle.tactical().inCombat and battle.tactical().ourTurn, "the fight goes on, and it is our turn")

-- A shot with a lowest chance nobody has: nothing is fired, and the answer says what the chance was.
local target = battle.enemies()[battle.nearest(1)]
ja2.expect(target, "Barry has an enemy to shoot at")
local ap = battle.merc("Barry").ap
local shot = orders.aimedShot("Barry", target, { aim = 1, min = 100 })
ja2.log(("shot: %s, chance %d, AP %d"):format(shot.why, shot.chance, shot.ap))
ja2.expect(not shot.ok and shot.why == "below_min", "below the minimum he holds his fire, got " .. shot.why)
ja2.expect(shot.chance > 0 and shot.chance < 100, "the chance is told, got " .. shot.chance)
ja2.expect(battle.merc("Barry").ap == ap, "and it cost nothing")
shot = orders.aimedShot("Barry", target, { aim = 1, min = 1 })
ja2.log(("shot: %s, chance %d, aim %d, AP %d, hit %s"):format(shot.why, shot.chance, shot.aim, shot.ap, tostring(shot.hit)))
ja2.expect(shot.ok and shot.why == "fired", "with a chance above the minimum he shoots, got " .. shot.why)
ja2.expect(shot.aim == 1, "with the aim he was told to take, got " .. shot.aim)
ja2.expect(battle.merc("Barry").ap < ap, "and it cost him action points")
-- What is left of the turn is enough for a shot, not for the longest aim: he takes the aim he can pay for.
local left = battle.merc("Barry").ap
target = battle.enemies()[battle.nearest(1)]
shot = orders.aimedShot("Barry", target, { aim = 4, min = 1 })
ja2.log(("shot with %d AP left: %s, aim %d, AP %d"):format(left, shot.why, shot.aim, shot.ap))
ja2.expect(shot.ok and shot.why == "fired", "with too few points for the longest aim he still shoots, got " .. shot.why)
ja2.expect(shot.aim > 0 and shot.aim < 4, "with a shorter aim than he was told, got " .. shot.aim)
shot = orders.aimedShot("Barry", 4392)
ja2.expect(not shot.ok and shot.why == "no_target", "at an empty tile there is nobody to shoot, got " .. shot.why)

-- A part of the body, and a burst: each with a weapon that can do it, one that cannot says so.
ja2.expect(not pcall(orders.aimedShot, "Barry", target, { part = "nose" }), "there is no such part")
ja2.expect(not pcall(orders.aimedShot, "Barry", target, { burst = true, aim = 1 }), "a burst takes no aim")
for _, case in ipairs{ { weapon = "GLOCK_17", burst = false }, { weapon = "MP5K", burst = true } } do
	battle.stage{
		our = {
			{ name = "Barry", grid = 4871, direction = 2, stats = stats, weapon = case.weapon },
			{ name = "Ivan", grid = 4711, direction = 2, stats = stats },
		},
		enemies = { count = 1, class = "administrator", weapon = "GLOCK_17", grids = { 5195 } },
		clear = true,
	}
	if battle.merc("Barry").ap < 15 then battle.endTurn() end -- staging leaves him what was left of his last turn
	local at = battle.enemies()[1]
	shot = orders.aimedShot("Barry", at, { burst = true, min = 100 })
	ja2.log(("%s, burst: %s"):format(case.weapon, shot.why))
	ja2.expect((shot.why ~= "no_burst") == case.burst, case.weapon .. " in burst mode, got " .. shot.why)
	for _, part in ipairs{ "head", "torso", "legs" } do
		shot = orders.aimedShot("Barry", at, { part = part, min = 100 })
		ja2.log(("%s, %s: %s, %s, chance %d, AP %d of %d"):format(case.weapon, part, shot.why, tostring(shot.part), shot.chance,
			shot.ap, battle.merc("Barry").ap))
		ja2.expect(shot.why == "below_min" and shot.part:lower() == part, "the cursor is on the " .. part)
	end
	ja2.debug("jam")
	shot = orders.aimedShot("Barry", at, { min = 1 })
	ja2.log(("%s, jam: %s"):format(case.weapon, shot.why))
	ja2.expect(not shot.ok and shot.why == "jammed", "the gun jams and does not fire, got " .. shot.why)
end

-- A merc who is shot while the other side moves: the report says who, and how much he lost.
battle.usePlayerView(false)
local soft = { level = 1, agility = 40, dexterity = 40, life = 90, bleeding = 0 }
battle.stage{
	our = { { name = "Barry", grid = 4871, direction = 2, stats = soft }, { name = "Ivan", grid = 4711, direction = 2, stats = soft } },
	enemies = { count = 3, class = "elite", grids = { 5195, 5196, 5371 } },
	clear = true,
}
local hit
for _ = 1, 10 do
	local life = {}
	for _, m in ipairs(battle.mercs()) do life[m.name] = m.life end
	local report, why = battle.endTurn()
	ja2.expect(report, "the turn ends: " .. tostring(why))
	hit = has(report.changes, "hit")
	if hit then
		ja2.log("wounded: " .. report.reason .. "\n" .. changes.describe(report.changes))
		local now = battle.merc(hit.name)
		ja2.expect(hit.from == life[hit.name] and hit.from > hit.to, "it says what he had and what he has")
		ja2.expect(not now or now.life == hit.to, "as ja2.state() does")
		break
	end
	if report.reason ~= "interrupt" and report.reason ~= "your_turn" then break end
end
ja2.expect(hit, "the enemies hit somebody, and the report says so")

-- A tank and a soldier: the view tells them apart, and nobody wastes a shot on the tank.
battle.stage{
	our = {
		{ name = "Barry", grid = 4871, direction = 2, stats = stats },
		{ name = "Ivan", grid = 4711, direction = 2, stats = stats },
	},
	enemies = { units = { { grid = 5195, class = "administrator", weapon = "GLOCK_17" }, { grid = 5202, body = "tank" } } },
	clear = true,
}
battle.usePlayerView(true)
local tank, soldier
for _, e in ipairs(battle.enemies()) do
	if e.tank then tank = e else soldier = e end
end
ja2.log(squad.look())
ja2.expect(tank and tank.gridNo == 5202, "the tank is in sight, and the view says it is one")
ja2.expect(soldier and soldier.gridNo == 5195, "the soldier is in sight, and is none")
ja2.expect(squad.look():find("TANK", 1, true), "the look names the tank")
ap = battle.merc("Barry").ap
shot = orders.aimedShot("Barry", tank)
ja2.expect(not shot.ok and shot.why == "tank", "at a tank he holds his fire, got " .. shot.why)
ja2.expect(battle.merc("Barry").ap == ap, "and it cost nothing")
for _, o in ipairs((squad.odds("Barry", 0))) do ja2.expect(not o.enemy.tank, "the odds leave the tank out") end
shot = orders.aimedShot("Barry", soldier, { aim = 1, min = 1 })
ja2.log(("shot: %s, chance %d, %s"):format(shot.why, shot.chance, squad.shotSays(shot)))
ja2.expect(shot.ok, "the soldier he shoots at, got " .. shot.why)
ja2.expect(not shot.damage or shot.hit, "a number over somebody is a hit")
ja2.log("player view OK")
