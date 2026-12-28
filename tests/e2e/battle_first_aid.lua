-- First aid where two hurt people stand side by side: a click treats the person the cursor names, not whoever stands on
-- the tile under it, and orders.bandage() treats the one it was asked to. docs/automation.md "Orders".
local campaign = require("lib.campaign")
local battle = require("lib.battle")
local changes = require("lib.changes")
local orders = require("lib.orders")

ja2.waitScreen("MAINMENU_SCREEN")
campaign.assertDataSource()
campaign.startWithTeam({ "Barry", "Ivan", "Grunty" })

-- The gun waits in the other hand while the kit is out. Staging arms whoever has no weapon in hand, and with a gun in
-- each hand there is no place left for the kit.
local function gunBack()
	local r = orders.ready("Barry", "MP5K")
	ja2.expect(r.ok, "Barry takes the gun back: " .. r.why)
end

for _, case in ipairs({ { "Ivan", "Grunty" }, { "Grunty", "Ivan" } }) do
	local patient, beside = case[1], case[2]
	battle.stage{
		our = {
			{ name = "Barry", grid = 4871, items = { "FIRSTAIDKIT" }, stats = { bleeding = 0 } },
			{ name = patient, grid = 4711, stats = { life = 50, bleeding = 15 } },
			{ name = beside, grid = 4712, stats = { life = 50, bleeding = 15 } },
		},
		enemies = 1, distance = 40,
	}
	local before = battle.merc(beside)
	local aid = orders.bandage("Barry", patient)
	ja2.log(("%s beside %s: %s %s"):format(patient, beside, aid.why, aid.message or ""))
	ja2.expect(aid.ok or aid.why == "out_of_ap", ("Barry begins on %s, got %s"):format(patient, aid.why))
	local cursor = ja2.cursor()
	ja2.expect(cursor.shape ~= "firstaid" or cursor.target == patient, "the cursor names the patient: " .. tostring(cursor.target))
	ja2.expect(battle.endTurn{ answer = true }, "the turn passes")
	ja2.expect(battle.merc(patient).bleeding < 15, patient .. " was treated")
	ja2.expect(battle.merc(beside).bandaged <= before.bandaged, beside .. " was not")
	gunBack()
end

-- People who lie down are drawn over the tiles beside them, so the picture on the patient's tile is often a neighbour's:
-- the search for the patient must not put the first-aid cursor away on its way.
for _, case in ipairs({ { "Ivan", "Grunty" }, { "Grunty", "Ivan" } }) do
	local patient, beside = case[1], case[2]
	battle.stage{
		our = {
			{ name = "Barry", grid = 4871, items = { "FIRSTAIDKIT" }, stats = { bleeding = 0 } },
			{ name = patient, grid = 4711, stats = { life = 50, bleeding = 15 } },
			{ name = beside, grid = 4710, stats = { life = 50, bleeding = 15 } },
		},
		enemies = 1, distance = 40,
	}
	for _, name in ipairs({ patient, beside }) do
		battle.select(name)
		ja2.tactical.run("stance.prone")
		ja2.waitIdle()
	end
	local aid = orders.bandage("Barry", patient)
	ja2.log(("%s lying beside %s: %s %s"):format(patient, beside, aid.why, aid.message or ""))
	ja2.expect(aid.ok or aid.why == "out_of_ap", ("Barry begins on %s, got %s"):format(patient, aid.why))
	gunBack()
end

-- With the first-aid cursor still on the mouse, a move is a move.
local move = orders.move("Barry", 4870)
ja2.expect(move.ok, "Barry walks off: " .. move.why)
ja2.log("battle_first_aid: ok")
