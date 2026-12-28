-- Campaign e2e (docs/plan/e2e-campaign-state.md): the world-map steps - plot a
-- path, move a squad between sectors, arrive, trigger an encounter and avoid it,
-- and fly the helicopter - asserted through ja2.state() and the native map
-- screen's element ids (issue #69). Below 1280x720 the map screen is legacy and
-- only the staged state is checked.
local shots = require("lib.shots")
local worldmap = require("lib.worldmap")

ja2.waitScreen("MAINMENU_SCREEN")
ja2.waitIdle()
local size = ja2.screenSize()
local native = size.w >= 1280 and size.h >= 720

-- A9 (ours) with Barry and Ivan; the sectors around enemy-held B9 are friendly, so
-- wherever the retreat sends the squad it lands on friendly ground.
local stagedMoney = 60000
worldmap.staged{
	money = stagedMoney,
	sectors = {
		["B9"]  = { enemy = true, admins = 3 },
		["A10"] = { enemy = false },
		["B8"]  = { enemy = false },
		["B10"] = { enemy = false },
		["C9"]  = { enemy = false },
		["C10"] = { enemy = false },
	},
}
if not native then
	-- Below 1280x720 the legacy map screen runs; only that it is up and the staged
	-- team is listed is checked here.
	ja2.expect(ja2.exists{ text = "Barry", exact = true }, "Barry is in the legacy team list")
	ja2.log("world map steps: legacy path OK")
	return
end

local function id(s) return { id = s } end

-- 1. Plot a path: the destination cell opens plotting, the map draws the temporary
-- route while hovering, and a second click on the sector confirms it.
local vm = worldmap.vm()
ja2.expect(vm.banner == "", "the map starts with no route being plotted")
ja2.click(id("map.team[" .. worldmap.line("Barry") .. "].destination"))
ja2.waitIdle()
ja2.expect(worldmap.vm().banner:find("Barry") ~= nil, "the plotting banner names Barry (" .. worldmap.vm().banner .. ")")
ja2.click(id("map.sector[A10]"))
ja2.waitIdle()
ja2.expect(#worldmap.vm().route > 0, "the temporary route is drawn while plotting")
shots.take("world_map_plot.png")
ja2.click(id("map.sector[A10]"))
ja2.waitIdle()
local barry = worldmap.merc("Barry")
ja2.expect(barry.destination == "A10", "the route is confirmed to A10 (" .. barry.destination .. ")")
ja2.expect(#barry.path >= 2 and barry.path[#barry.path] == "A10",
	"the plotted path runs from A9 to A10 (" .. table.concat(barry.path, " ") .. ")")
ja2.expect(barry.betweenSectors, "the squad is on the move")

-- 2. Move the squad between sectors: both mercs walk and arrive, the clock runs.
local minutes = ja2.state().time.totalMinutes
worldmap.waitLanded()
for _, name in ipairs({ "Barry", "Ivan" }) do
	local m = worldmap.merc(name)
	ja2.expect(m.sector == "A10", name .. " arrived in A10 (" .. m.sector .. ")")
	ja2.expect(not m.betweenSectors, name .. " is no longer between sectors")
	ja2.expect(#m.path == 0, name .. "'s route is spent")
end
ja2.expect(ja2.state().time.totalMinutes > minutes, "the clock ran while travelling")
shots.take("world_map_arrived.png")

-- 2b. Two squads on their way: a right click on a merc's destination cancels the route of his squad, also when the other
-- squad is the selected one. Then both turn back.
worldmap.assign("Ivan", "Squad 2")
worldmap.plot("Ivan", "A9")
worldmap.plot("Barry", "B10")
ja2.expect(worldmap.merc("Ivan").destination == "A9", "Ivan goes to A9 (" .. worldmap.merc("Ivan").destination .. ")")
ja2.click(id("map.team[" .. worldmap.line("Ivan") .. "].destination"), { button = "right" })
ja2.waitIdle()
barry = worldmap.merc("Barry")
ja2.expect(barry.destination == "B10", "Barry's route stays (" .. barry.destination .. ")")
ja2.expect(worldmap.merc("Ivan").destination ~= "A9", "Ivan's route is cancelled (" .. worldmap.merc("Ivan").destination .. ")")
worldmap.plot("Barry", "A10")
worldmap.waitLanded()
for _, name in ipairs({ "Barry", "Ivan" }) do
	ja2.expect(worldmap.merc(name).sector == "A10", name .. " is back in A10 (" .. worldmap.merc(name).sector .. ")")
end
worldmap.assign("Ivan", "Squad 1")

-- 3. Trigger an encounter: walk into the enemy-held B9.
worldmap.plot("Barry", "B9")
worldmap.waitFor(function() return ja2.state().preBattle.active end, 120000, "the pre-battle panel")
local pb = ja2.state().preBattle
ja2.expect(pb.sector == "B9", "the encounter is in B9 (" .. tostring(pb.sector) .. ")")
ja2.expect(tonumber(pb.enemyCount) == 3, "three enemies are known in B9 (" .. tostring(pb.enemyCount) .. ")")
ja2.expect(pb.canRetreat, "the squad can retreat")
ja2.expect(worldmap.vm().pb_open, "the native pre-battle panel is up")
ja2.expect(worldmap.blocker() == "battle", "the panel is what holds the clock (" .. tostring(worldmap.blocker()) .. ")")
ja2.expect(worldmap.vm().pb_sector:find("B9") ~= nil, "the panel names B9 (" .. worldmap.vm().pb_sector .. ")")
shots.take("world_map_encounter.png")

-- A game saved here would load without the panel, with the squad stuck in front of a battle it cannot answer.
local saved, whyNot = pcall(ja2.save, "world-map-encounter")
ja2.expect(not saved and tostring(whyNot):find("battle waits for an answer", 1, true),
	"no save while the panel waits for an answer (" .. tostring(whyNot) .. ")")

-- The panel covers the map: a click on what lies under it is refused, within its timeout and with the reason (issue
-- #466), and travelling stops with the panel as its reason instead of clicking the map.
local function refused(locator, reason)
	local ok, err = pcall(ja2.click, locator, { timeout = 500 })
	ja2.expect(not ok and tostring(err):find(reason, 1, true), "the click is refused as \"" .. reason .. "\" (" .. tostring(err) .. ")")
end
refused(id("map.sector[B9]"), "which is covered by")
refused(id("map.tactical"), "which is there but disabled")
refused(id("map.no_such_button"), 'waiting for id "map.no_such_button"')
local report = worldmap.travel("Barry", "A10")
ja2.expect(report.reason == "battle", "travelling stops at the pre-battle panel (" .. tostring(report.reason) .. ")")

-- 4. Avoid it: retreat; the squad leaves B9 for friendly ground and no battle starts.
-- The retreat picks the first passable neighbouring sector (not necessarily the one it
-- came from), so the assertion is that it left B9 and landed somewhere ours.
ja2.click(id("map.pb.retreat"))
ja2.waitIdle()
ja2.expect(not ja2.state().preBattle.active, "the pre-battle panel closes on retreat")
worldmap.waitLanded()
barry = worldmap.merc("Barry")
ja2.expect(barry.sector ~= "B9", "the squad retreated out of B9 (to " .. barry.sector .. ")")
ja2.expect(ja2.campaign().sectors[barry.sector].enemy == false, "and landed on friendly ground")
ja2.expect(ja2.screen() == "MAP_SCREEN", "no battle started (screen " .. ja2.screen() .. ")")
ja2.expect(barry.life > 0, "nobody was hurt")
shots.take("world_map_retreat.png")

-- 5. Use the helicopter: board where the squad landed, fly one friendly hop, arrive,
-- get off. A short hop around Omerta keeps the route out of SAM-site airspace (the
-- long flight to Drassen's side gets the helicopter shot down). The destination is
-- never A9, where the arrival bullseye sits: clicking it would move the bullseye
-- instead of plotting the route.
local home = barry.sector
local dest = home == "A10" and "B10" or "A10"
ja2.debug("helicopter", home)
ja2.waitIdle()
local heli = worldmap.helicopter()
ja2.expect(heli and heli.sector == home, "the helicopter is parked in " .. home)
-- The landing point is in the same sector: a click there asks which of the two is meant, and the helper moves the
-- landing point, there and back.
if worldmap.landingSector() == nil then
	ja2.click{ id = "map.filter.airspace" }
	ja2.waitIdle()
end
if worldmap.landingSector() == home then
	worldmap.landAt("A10")
	ja2.expect(worldmap.landingSector() == "A10", "the landing point is in A10, got " .. tostring(worldmap.landingSector()))
	worldmap.landAt(home)
	ja2.expect(worldmap.landingSector() == home, "and back in " .. home)
	ja2.expect(worldmap.helicopter().sector == home, "the helicopter has not moved")
end
worldmap.assign("Barry", "Vehicle", "Helicopter")
worldmap.assign("Ivan", "Vehicle", "Helicopter")
ja2.expect(worldmap.merc("Barry").vehicle ~= nil, "Barry is aboard (" .. tostring(worldmap.merc("Barry").vehicle) .. ")")
ja2.expect(worldmap.merc("Ivan").vehicle ~= nil, "Ivan is aboard")
ja2.expect(worldmap.helicopter().passengers == 2, "two mercs are in the helicopter")

-- Skyrider's arrival monologue already turns airspace mode on; make sure either way.
if not worldmap.vm().f_airspace then
	ja2.click(id("map.filter.airspace"))
	ja2.waitIdle()
end
ja2.expect(worldmap.vm().f_airspace, "airspace mode is on")
ja2.expect(worldmap.vm().heli_on, "airspace mode shows the helicopter")
-- Time has to run before plotting starts: a time-compression key while a route is
-- being plotted cancels the plot (CommonTimeCompressionChecks), so the plot and its
-- confirmation are made with the clock running and the wait resumes it after.
worldmap.resume()
-- The arrival bullseye sits in the same sector, so the game asks which one to move:
-- choose Skyrider.
ja2.click(id("map.sector[" .. home .. "]"))
ja2.waitIdle()
if ja2.exists{ text = "SKYRIDER", exact = true } then
	ja2.click{ text = "SKYRIDER", exact = true }
	ja2.waitIdle()
end
ja2.expect(worldmap.vm().banner ~= "", "Skyrider's route is being plotted (" .. worldmap.vm().banner .. ")")
ja2.click(id("map.sector[" .. dest .. "]"))
ja2.waitIdle()
heli = worldmap.helicopter()
ja2.expect(heli.destination == dest, "the route is plotted to " .. dest .. " (" .. tostring(heli.destination) .. ")")
-- The plotted route itself, sector by sector: an aboard merc carries the
-- helicopter's path (GetSoldierMercPathPtr returns the vehicle's path when the merc's
-- assignment is Vehicle). Read it here, while the plotting banner is still up: the
-- confirm click consumes the route node by node, and at 60-minute compression a
-- one-sector hop can arrive inside that very click (the path is then empty).
local route = worldmap.merc("Barry").path
ja2.expect(#route >= 2 and route[1] == home and route[#route] == dest,
	"the plotted helicopter route runs " .. home .. " -> " .. dest .. " (" .. table.concat(route, " ") .. ")")
ja2.expect(worldmap.merc("Ivan").path[#worldmap.merc("Ivan").path] == dest, "Ivan is on the same route")
shots.take("world_map_heli_plot.png")
-- The confirmation takes off; a one-sector hop at full compression can arrive
-- within the click itself, so take the opening balance before confirming.
local beforeFare = ja2.state().money
ja2.expect(beforeFare == stagedMoney, "the staged balance is intact before the flight")
ja2.click(id("map.sector[" .. dest .. "]"))
ja2.waitIdle()
heli = worldmap.helicopter()
ja2.expect(heli.airborne, "the helicopter is airborne")
ja2.expect(heli.passengers == 2, "the squad is aboard")
shots.take("world_map_helicopter.png")
worldmap.waitFor(function()
	local v = worldmap.helicopter()
	return v ~= nil and v.sector == dest and not v.betweenSectors
end, 120000, "the helicopter to reach " .. dest)
heli = worldmap.helicopter()
ja2.expect(heli, "the helicopter made it (it is not shot down)")
ja2.expect(heli.passengers == 2, "the squad flew with it")
for _, name in ipairs({ "Barry", "Ivan" }) do
	local m = worldmap.merc(name)
	ja2.expect(m.sector == dest, name .. " is in " .. dest .. " (" .. m.sector .. ")")
	ja2.expect(not m.betweenSectors, name .. " landed")
end

-- The fare, from the map message log: Skyrider bills per entered sector, $100 in
-- safe airspace and $1,000 in unsafe (COST_AIRSPACE_SAFE / COST_AIRSPACE_UNSAFE,
-- Map_Screen_Helicopter.h). Search the log rather than reading the newest message,
-- because the arrival dialogue lands after the payment. The flight's actual
-- charge must also be the only change to the staged balance (issue #365).
if not worldmap.vm().log_open then
	ja2.click(id("map.log.expand"))
	ja2.waitIdle()
end
local fare
for _, m in ipairs(worldmap.vm().messages) do
	local n = m.text:match("^Skyrider was paid %$(%d+)")
	if n then fare = tonumber(n) break end
end
-- Each entered sector costs $100 (safe airspace) or $1,000 (unsafe), so the total
-- is 100 * entered + 900 * (unsafe sectors): in range, and a multiple of the
-- difference between the two rates. That covers a mixed safe/unsafe route too.
local entered = #route - 1
ja2.expect(fare ~= nil and fare >= 100 * entered and fare <= 1000 * entered
	and (fare - 100 * entered) % 900 == 0,
	"the fare is per entered sector (" .. tostring(fare) .. " for " .. entered .. ")")
local paid = beforeFare - ja2.state().money
ja2.expect(paid == fare, "the balance fell only by the fare (" .. paid .. " vs " .. fare .. ")")
ja2.click(id("map.log.collapse"))
ja2.waitIdle()

-- Unboard: back on squad 1, the helicopter empty.
worldmap.assign("Barry", "On Duty", "Squad 1")
worldmap.assign("Ivan", "On Duty", "Squad 1")
ja2.expect(worldmap.helicopter().passengers == 0, "the helicopter is empty again")
ja2.expect(worldmap.merc("Barry").sector == dest, "Barry got off in " .. dest)
ja2.expect(worldmap.merc("Barry").assignmentName == "Squad 1", "and is back on squad 1")
ja2.log("world map steps: native path OK")
