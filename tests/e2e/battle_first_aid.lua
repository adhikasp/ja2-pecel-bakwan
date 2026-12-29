-- First aid where two hurt people stand side by side: a click treats the person the cursor names, not whoever stands on
-- the tile under it, and orders.bandage() treats the one it was asked to. docs/automation.md "Orders".
local campaign = require("lib.campaign")
local battle = require("lib.battle")
local changes = require("lib.changes")
local orders = require("lib.orders")

ja2.waitScreen("MAINMENU_SCREEN")
campaign.assertDataSource()
campaign.startWithTeam({ "Barry", "Ivan", "Grunty" })

-- Two kits in one large pocket and none elsewhere: the click takes one, and the gun changes places with the other. That
-- one belongs in a pocket too. Left on the cursor it pushed the gun out of its pocket again, and the medic dropped it.
battle.stage{
	our = {
		{ name = "Ivan", grid = 4871, lbe = { pack = "LBE_PACK" }, pockets = { POCK9 = { item = "FIRSTAIDKIT", count = 2 } },
			stats = { life = 80, bleeding = 0 } },
		{ name = "Grunty", grid = 4711, stats = { life = 50, bleeding = 15 } },
		{ name = "Barry", grid = 4712 },
	},
	enemies = 1, distance = 40,
}
local function carried(item)
	local count = 0
	for _, it in pairs(ja2.inventory("Ivan").pockets) do
		if it.item == item then count = count + it.count end
	end
	return count
end
local function whole(what)
	ja2.expect(not ja2.inventory().hand, what .. ": nothing is left on the cursor")
	ja2.expect(carried("FIRSTAIDKIT") == 2, ("%s: Ivan has both kits, got %d"):format(what, carried("FIRSTAIDKIT")))
	ja2.expect(carried("MP5K") == 1, ("%s: Ivan has his gun, got %d"):format(what, carried("MP5K")))
end
whole("staged")
local swap = orders.ready("Ivan", "FIRSTAIDKIT")
ja2.expect(swap.ok and swap.held == "FIRSTAIDKIT", "Ivan takes a kit out of the stack: " .. swap.why)
whole("kit in hand")
local aid = orders.bandage("Ivan", "Grunty")
ja2.expect(aid.ok or aid.why == "out_of_ap", "Ivan begins on Grunty, got " .. aid.why)
whole("first aid begun")
-- He goes on by himself at the end of the turn. The same order again would start him over and cost the points once more.
if not aid.ok then
	local ap = battle.merc("Ivan").ap
	ja2.expect(battle.merc("Ivan").treating == "Grunty", "Ivan is at work on Grunty")
	local again = orders.bandage("Ivan", "Grunty")
	ja2.expect(again.why == "already_bandaging", "the same order again is refused, got " .. again.why)
	ja2.expect(battle.merc("Ivan").ap == ap, "and costs nothing")
end
swap = orders.ready("Ivan", "MP5K")
ja2.expect(swap.ok and swap.held == "MP5K", "Ivan takes the gun back: " .. swap.why)
whole("gun in hand")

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
