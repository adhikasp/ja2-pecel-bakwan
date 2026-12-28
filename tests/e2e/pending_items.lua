-- An item on its way out of a merc's hands, to the ground or to somebody else, ends up in one place, once: also with
-- a second drop before the first has landed, and the merc takes the next order after a give.
local campaign = require("lib.campaign")
local battle = require("lib.battle")
local orders = require("lib.orders")

ja2.waitScreen("MAINMENU_SCREEN")
campaign.assertDataSource()
campaign.startWithTeam({ "Barry", "Ivan" })
ja2.debug("clearenemies")
ja2.waitIdle()

local function carried(name, item)
	local n, where = 0, nil
	for slot, o in pairs(ja2.inventory(name).pockets) do
		if o.item == item then n, where = n + o.count, slot end
	end
	return n, where
end
local function pocket(name, item)
	ja2.debug("hand", { merc = name, item = item, count = 1 })
	for slot = 30, 10, -1 do
		if ja2.inventory(name).pockets[slot] == nil and ja2.inventoryOp("plan_slot", { merc = name, slot = slot }).ok then
			ja2.expect(ja2.inventoryOp("click", { merc = name, slot = slot }).ok, item .. " goes into a pocket")
			return slot
		end
	end
	error("no pocket for " .. item)
end
local function takeInHand(name, slot)
	ja2.expect(ja2.inventoryOp("click", { merc = name, slot = slot }).ok and ja2.inventory().hand, "the item is on the cursor")
end

local function gone() return carried("Ivan", "WALKMAN") == 0 and carried("Ivan", "WIRECUTTERS") == 0 and not ja2.inventory().hand end

-- 1. Two drops, the second before the first has left his hand.
battle.select("Ivan")
pocket("Ivan", "WALKMAN")
pocket("Ivan", "WIRECUTTERS")
for _, gap in ipairs{ 50, 300, 600, 1500 } do
	local _, a = carried("Ivan", "WALKMAN")
	takeInHand("Ivan", a)
	ja2.inventoryOp("drop_card", { to = "Ivan" })
	ja2.wait(gap)
	local _, b = carried("Ivan", "WIRECUTTERS")
	takeInHand("Ivan", b)
	ja2.inventoryOp("drop_card", { to = "Ivan" })
	ja2.wait(4000)
	ja2.waitIdle()
	ja2.expect(gone(), "both are dropped")
	local r = orders.loot("Ivan", battle.merc("Ivan").gridNo)
	ja2.expect(r.taken.WALKMAN == 1 and r.taken.WIRECUTTERS == 1,
		("%d ms apart: both lay on the ground, once each (%s)"):format(gap, r.why))
end

-- 2. A give to somebody a few steps away: she gets the letter, once, and Barry's hands are free for the next order.
ja2.expect(orders.move("Barry", 4871).ok, "Barry is on open ground") -- she comes up near him
ja2.debug("npcs", { profiles = { "Fatima" } })
ja2.step(4)
ja2.waitIdle()
-- He has to see her to give her anything: talk to her first, then stand off a little.
local met = orders.talk("Barry", "Fatima", "friendly")
ja2.expect(met.ok, ("he has found her: %s %s"):format(met.why, tostring(met.message)))
local FROM
local beside = battle.merc("Barry").gridNo
for _, off in ipairs{ 8, -8, 8 * 160, -8 * 160, 6 * 161, -6 * 161 } do
	if orders.move("Barry", beside + off).ok then FROM = beside + off break end
end
ja2.expect(FROM, "Barry stands a few steps from her")
ja2.expect(carried("Barry", "LETTER") == 1, "Barry has the letter")
local r = orders.talk("Barry", "Fatima", nil, { give = "LETTER" })
ja2.expect(r.ok and r.why == "gave" and carried("Barry", "LETTER") == 0 and not ja2.inventory().hand,
	"she has the letter: " .. r.why)
for _ = 1, 10 do -- she goes on about it
	if ja2.popup().kind == "talk" then ja2.popupOp("talk", { action = "done" }) end
	ja2.wait(1000)
end
ja2.waitIdle()
local back = orders.move("Barry", FROM)
ja2.expect(back.ok, ("and Barry walks where he is sent: %s %s"):format(back.why, tostring(back.message)))
