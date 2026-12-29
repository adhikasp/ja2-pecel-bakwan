-- Planting charges through orders.plant (lib/orders.lua): with a timer, buried as a mine, in a fight, and what it says when it
-- cannot. docs/automation.md "Orders".
local campaign = require("lib.campaign")
local battle = require("lib.battle")
local changes = require("lib.changes")
local orders = require("lib.orders")

local HERE, BESIDE, FAR = 4871, 4872, 4873

ja2.waitScreen("MAINMENU_SCREEN")
campaign.assertDataSource()
campaign.startWithTeam({ "Barry" })

local function expect(what, r, ok, why)
	ja2.log(("%s: %s %s\n%s"):format(what, r.why, r.message or "", changes.describe(r.changes)))
	ja2.expect(r.ok == ok and r.why == why, ("%s: expected %s, got %s (%s)"):format(what, why, r.why, tostring(r.message)))
	return r
end
local function slotOf(item)
	for slot, held in pairs(ja2.inventory("Barry").pockets) do
		if held.item == item then return slot end
	end
end
local function stage(enemies, ap, items)
	battle.stage{
		our = { { name = "Barry", grid = HERE, items = items or { "C1", "DETONATOR", "MINE" }, stats = { ap = ap, life = 90, bleeding = 0 } } },
		enemies = enemies, distance = 40,
	}
	if items then return end
	-- The detonator goes onto the charge, in the box that describes it.
	ja2.inventoryOp("click", { merc = "Barry", slot = slotOf("DETONATOR") })
	ja2.waitIdle()
	ja2.inventoryOp("click", { merc = "Barry", slot = slotOf("C1") })
	ja2.waitIdle()
	ja2.inventoryOp("attach", { index = 0 })
	ja2.waitIdle()
	ja2.inventoryOp("close")
	ja2.waitIdle()
	ja2.expect(ja2.inventory().hand == nil and not slotOf("DETONATOR"), "the detonator is on the charge")
end

-- 1. In a quiet sector, standing: he goes down for it first.
stage(0)
ja2.expect(orders.ready("Barry", "MINE").ok, "the mine is in his hand")
expect("too far away", orders.plant("Barry", FAR), false, "too_far")
local ok, err = pcall(orders.plant, "Barry", BESIDE, { setting = 5 })
ja2.expect(not ok and tostring(err):find("setting", 1, true) ~= nil, "there is no fifth setting: " .. tostring(err))
local r = expect("a mine", orders.plant("Barry", BESIDE), true, "planted")
ja2.expect(r.item == "MINE" and not slotOf("MINE"), "the mine is out of his hands")
expect("with an empty hand", orders.plant("Barry", BESIDE), false, "no_charge")
ja2.expect(orders.stance("Barry", "stand").ok and orders.ready("Barry", "C1").ok, "he stands with the charge in his hand")
r = expect("a timed charge", orders.plant("Barry", HERE + 160, { setting = 3 }), true, "planted")
ja2.expect(r.item == "C1" and r.setting == 3 and not slotOf("C1"), "the charge is out of his hands")
ja2.expect(not ja2.state().messageBox, "the question is answered")

-- 2. In a fight: with the points for it, then without. The start of the fight fills them up, so few come second.
stage(1, 60)
ja2.expect(orders.ready("Barry", "C1").ok, "the charge is in his hand")
expect("in a fight", orders.plant("Barry", BESIDE, { setting = 1 }), true, "planted")
stage(1, 2, { "MINE" })
ja2.expect(slotOf("MINE") ~= 5, "the mine is in a pocket")
ja2.expect(ja2.inventoryOp("move", { merc = "Barry", from = slotOf("MINE"), to = 5 }).ok, "and goes into his hand")
expect("without the points", orders.plant("Barry", BESIDE), false, "no_ap")
ja2.expect(slotOf("MINE") == 5, "he still holds the mine")
ja2.log("planting OK")
