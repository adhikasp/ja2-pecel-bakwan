-- The map's clock and what stops it: the time bar shows what the clock does whichever way it is paused
-- (issue #452), a contract renewal offer keeps the clock only until it is answered (issue #451), a route can be
-- plotted right after another one (issue #455), and the helpers that pass time stop and say why when
-- something happens (issue #457).
local campaign = require("lib.campaign")
local changes = require("lib.changes")
local worldmap = require("lib.worldmap")

ja2.waitScreen("MAINMENU_SCREEN")
campaign.assertDataSource()

-- Ivan's contract runs out within a day.
worldmap.staged{
	mercs = {
		{ name = "Barry", sector = "A9", assignment = "squad", contract_days_left = 9 },
		{ name = "Grunty", sector = "A9", assignment = "squad", contract_days_left = 9 },
		{ name = "Ivan", sector = "A9", assignment = "squad", contract_days_left = 1 },
	},
	sectors = { ["A10"] = { enemy = false }, ["B9"] = { enemy = false } },
}

local vm = worldmap.vm
local function seconds() return ja2.state().time.totalSeconds end
-- Does the clock move? Measured, not read from any flag.
local function moves()
	local before = seconds()
	ja2.wait(1500)
	return seconds() > before
end
local function check(running, how)
	local moving = moves()
	ja2.expect(moving == running, ("%s: the clock %s"):format(how, running and "runs" or "stands still"))
	ja2.expect(vm().paused == not moving, ("%s: the time bar says %s"):format(how, moving and "running" or "paused"))
end

-- 1. The time bar against the clock, paused and resumed by the button and by the space key.
if vm().paused then
	ja2.click{ id = "map.time.pause" }
	ja2.waitIdle()
end
for _ = 1, 4 do
	if vm().rate == "30 min" then break end
	ja2.click{ id = vm().rate == "60 min" and "map.time.slower" or "map.time.faster" }
	ja2.waitIdle()
end
ja2.expect(vm().rate == "30 min", "the clock is set to 30 minutes a second, got " .. vm().rate)
check(true, "set to 30 min")
for _, route in ipairs({
	{ "the button", function() ja2.click{ id = "map.time.pause" } end },
	{ "the space key", function() ja2.key("space") end },
}) do
	route[2]()
	ja2.waitIdle()
	check(false, "paused by " .. route[1])
	route[2]()
	ja2.waitIdle()
	check(true, "resumed by " .. route[1])
	ja2.expect(vm().rate == "30 min", "and the speed is the one from before, got " .. vm().rate)
end
-- An assignment update holds the clock as well (issue #427).
ja2.debug("updatebox", "Barry")
ja2.waitIdle()
ja2.expect(vm().update_open, "the update box is up")
check(false, "under an update box")
worldmap.dismiss()

-- 2. Two routes, one right after the other: the confirmation of the first is still on the map for the second.
-- A squad travels together, so Grunty gets his own first.
worldmap.assign("Grunty", "On Duty", "Squad 2")
worldmap.plot("Barry", "A10")
ja2.expect((vm().ui_message or "") ~= "", "the first route's confirmation is on the map")
worldmap.plot("Barry", "B9")
worldmap.plot("Grunty", "A10")
ja2.expect(worldmap.merc("Barry").destination == "B9", "Barry goes to B9, got " .. tostring(worldmap.merc("Barry").destination))
-- The second route takes the place of the first one, unless it is asked to go on from it.
local function route(name) return table.concat(worldmap.merc(name).path or {}, ">") end
ja2.expect(not route("Barry"):find("A10", 1, true), "Barry goes straight to B9, not by way of A10: " .. route("Barry"))
worldmap.plot("Barry", "A10", { append = true })
ja2.expect(route("Barry"):find("B9>.*A10$") ~= nil, "a route can be appended to: " .. route("Barry"))
worldmap.plot("Barry", "B9")
ja2.expect(worldmap.merc("Barry").destination == "B9", "and be replaced again: " .. route("Barry"))
ja2.expect(worldmap.merc("Grunty").destination == "A10", "Grunty goes to A10, got " .. tostring(worldmap.merc("Grunty").destination))
-- A sector nobody can walk to: the helper says so instead of going on.
local ok, err = pcall(worldmap.plot, "Grunty", "P1")
ja2.expect(not ok, "a route to P1 is refused")
ja2.expect(tostring(err):find("no route for Grunty to P1", 1, true) ~= nil, "and the error names merc and sector: " .. tostring(err))
ja2.log("refused: " .. tostring(err))

-- 3. A journey, reported: it ends with the arrival, and says what else happened.
local trip = worldmap.travel("Barry", "B9")
ja2.log("the journey: " .. trip.reason .. "\n" .. changes.describe(trip.changes))
for _ = 1, 5 do
	if trip.reason ~= "update" then break end -- Grunty's new assignment, not the end of the journey
	trip = worldmap.travel("Barry", "B9")
end
ja2.expect(trip.reason == "arrived", "Barry arrives, got " .. trip.reason .. " " .. tostring(trip.text))
ja2.expect(trip.merc_state.sector == "B9", "he is in B9")
local arrived
for _, c in ipairs(trip.changes) do if c.kind == "arrived" and c.name == "Barry" then arrived = c end end
ja2.expect(arrived and arrived.sector == "B9", "the changes list his arrival: " .. changes.describe(trip.changes))
check(false, "after a report")

-- 4. The renewal offer. The game asks a day before the contract ends; the helper stops there and names it.
local offer
for _ = 1, 8 do
	offer = worldmap.runHours(12)
	if offer.reason == "contract_offer" then break end
	ja2.expect(offer.reason == "time" or offer.reason == "update" or offer.reason == "too_tired",
		"nothing else stops the clock, got " .. offer.reason .. " " .. tostring(offer.text))
end
ja2.expect(offer.reason == "contract_offer", "Ivan's contract offer comes up, got " .. offer.reason)
ja2.expect(offer.text:find("Ivan", 1, true) ~= nil, "and it is his: " .. offer.text)
ja2.expect(vm().modal == "contract" and not vm().modal_esc, "the offer shows no Esc key")
check(false, "under the offer")
-- Escape does not answer it: the offer stays, with all its buttons, and nothing is locked behind it.
ja2.key("escape")
ja2.wait(500)
ja2.waitIdle()
ja2.expect(vm().modal == "contract", "Escape leaves the offer up")
-- A helper that waits for something says what is in the way instead of waiting.
ok, err = pcall(worldmap.waitFor, function() return false end, 60000, "nothing")
ja2.expect(not ok and tostring(err):find("contract_offer", 1, true) ~= nil, "a wait names the offer: " .. tostring(err))
ja2.click{ id = "map.contract.cancel" }
ja2.wait(500)
ja2.waitIdle()
ja2.expect(vm().modal == "", "Cancel answers it")
-- Turned down, he goes; the game asks where his equipment stays.
if ja2.state().messageBox then
	ja2.log("a question after the offer: " .. ja2.state().messageBoxText)
	ja2.click{ id = ja2.exists{ id = "msgbox.button1" } and "msgbox.button1" or "msgbox.ok" }
	ja2.waitIdle()
end
worldmap.resume()
check(true, "after the offer was turned down")

-- 5. A contract box the player opened himself still closes with Escape, and the clock is his again.
ja2.click{ id = "map.team[" .. worldmap.line("Grunty") .. "].contract" }
ja2.waitUntil(function() return vm().modal == "contract" end, 5000, "the contract box")
ja2.expect(vm().modal_esc, "a box he opened says it closes with Esc")
ja2.key("escape")
ja2.waitUntil(function() return vm().modal == "" end, 5000, "Escape closes it")
worldmap.resume()
check(true, "after Escape on his own box")

-- 6. Passing the time without stopping, for scripts that want only that.
local before = ja2.state().time.totalMinutes
local passed = worldmap.runHours(4, { stop = false })
ja2.expect(passed.reason == "time" and ja2.state().time.totalMinutes > before + 60, "time passes")
ja2.log("map clock OK")
