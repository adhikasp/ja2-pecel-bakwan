-- Campaign e2e (docs/plan/e2e-campaign-state.md): the strategic map's actions -
-- merc management (split a squad, rest, doctor/patient, repair, train) and
-- inventory management (move an item between two mercs through the sector) -
-- driven through the native map screen's element ids (issue #69). Below 1280x720
-- the map screen is legacy and only the staged state is checked.
local shots = require("lib.shots")
local worldmap = require("lib.worldmap")

ja2.waitScreen("MAINMENU_SCREEN")
ja2.waitIdle()
local size = ja2.screenSize()
local native = size.w >= 1280 and size.h >= 720

-- Barry has a medkit; Ivan is wounded and tired (he can only sleep below 95 max breath).
worldmap.staged{
	mercs = {
		{ name = "Barry", sector = "A9", assignment = "squad", contract_days_left = 7, hold = "MEDICKIT" },
		{ name = "Ivan", sector = "A9", assignment = "squad", contract_days_left = 7,
		  health = 100, life = 50, energy = 40 },
	},
}
if not native then
	ja2.expect(ja2.exists{ text = "Barry", exact = true }, "Barry is in the legacy team list")
	ja2.log("world map actions: legacy path OK")
	return
end

local function id(s) return { id = s } end
local function condition(name, item)
	for _, m in ipairs(ja2.campaign().mercs) do
		if m.name == name then
			for _, it in ipairs(m.items) do if it.item == item then return it.condition end end
		end
	end
end

-- 1. Split the group: Ivan moves to squad 2, and the move box lists both squads.
worldmap.assign("Ivan", "On Duty", "Squad 2")
ja2.expect(worldmap.merc("Ivan").assignmentName == "Squad 2", "Ivan is on squad 2 (" .. tostring(worldmap.merc("Ivan").assignmentName) .. ")")
ja2.expect(worldmap.merc("Barry").assignmentName == "Squad 1", "Barry stays on squad 1")
-- The first click selects the sector, unless it is selected already: then it opens the box.
ja2.click(id("map.sector[A9]"))
ja2.waitIdle()
if worldmap.vm().modal ~= "move" then
	ja2.click(id("map.sector[A9]"))
	ja2.waitIdle()
end
local vm = worldmap.vm()
ja2.expect(vm.modal == "move", "the move box opens on the selected sector")
local groups, mercs = {}, {}
for _, r in ipairs(vm.modal_rows) do
	if r.kind == "group" then groups[#groups + 1] = r.label:gsub("%s+", " ") end
	if r.kind == "merc" then mercs[#mercs + 1] = r.label end
end
ja2.expect(#groups == 2, "both squads are listed (" .. table.concat(groups, ", ") .. ")")
ja2.expect(#mercs == 2, "both mercs are listed")
shots.take("world_map_squads.png")
worldmap.dismiss()
ja2.expect(worldmap.vm().modal == "", "dismiss closes the move box")

-- 2. Rest: Ivan sleeps, his breath recovers, he wakes up rested.
local before = worldmap.merc("Ivan").energy
ja2.click(id("map.team[" .. worldmap.line("Ivan") .. "].sleep"))
ja2.waitIdle()
ja2.expect(worldmap.merc("Ivan").asleep, "Ivan goes to sleep")
shots.take("world_map_rest.png")
worldmap.runHours(6, { stop = false })
local ivan = worldmap.merc("Ivan")
ja2.expect(ivan.energy > before, "Ivan's breath recovered (" .. before .. " -> " .. ivan.energy .. ")")
if worldmap.merc("Ivan").asleep then
	ja2.click(id("map.team[" .. worldmap.line("Ivan") .. "].sleep"))
	ja2.waitIdle()
end
ja2.expect(not worldmap.merc("Ivan").asleep, "Ivan is awake again")

-- 3. Doctor and patient: Barry treats Ivan's wound.
-- Ivan has no medical kit: the refusal is told, and neither its box nor the menu is left open.
local able, told = worldmap.assign("Ivan", "Doctor")
ja2.expect(able == false and type(told) == "string" and #told > 0, "Ivan cannot be the doctor (" .. tostring(told) .. ")")
ja2.expect(not ja2.state().messageBox and not worldmap.vm().menu_open, "the refusal and the menu are closed")
worldmap.assign("Barry", "Doctor")
worldmap.assign("Ivan", "Patient")
ja2.expect(worldmap.merc("Barry").assignmentName == "Doctor", "Barry is the doctor")
ja2.expect(worldmap.merc("Ivan").assignmentName == "Patient", "Ivan is the patient")
before = worldmap.merc("Ivan").life
worldmap.runHours(6, { stop = false })
ivan = worldmap.merc("Ivan")
ja2.expect(ivan.life > before, "Ivan healed (" .. before .. " -> " .. ivan.life .. ")")
shots.take("world_map_doctor.png")
worldmap.assign("Barry", "On Duty", "Squad 1")
worldmap.assign("Ivan", "On Duty", "Squad 2")

-- 4. Repair: Barry fixes a damaged rifle with a toolkit in hand.
ja2.debug("campaign", {
	mercs = {
		{ name = "Barry", sector = "A9", assignment = "squad", hold = "TOOLKIT",
		  items = { { item = "G11", condition = 60 } } },
	},
})
ja2.step(2)
ja2.expect(condition("Barry", "G11") == 60, "the staged rifle is damaged (" .. tostring(condition("Barry", "G11")) .. ")")
ja2.expect(worldmap.assign("Barry", "Repair", "Items"), "Barry takes the repair job")
ja2.expect(worldmap.merc("Barry").assignmentName == "Repair", "Barry is repairing")
local damaged = condition("Barry", "G11")
worldmap.runHours(4, { stop = false })
local repaired = condition("Barry", "G11")
ja2.expect(repaired > damaged, "the rifle is being repaired (" .. damaged .. " -> " .. repaired .. ")")
shots.take("world_map_repair.png")
worldmap.assign("Barry", "On Duty", "Squad 1")

-- 5. Train: Ivan practises an attribute he can still raise.
local _, said, stats = worldmap.assign("Ivan", "Train", "Practice")
local pick = stats and stats[1]
ja2.expect(pick, "Ivan can practise an attribute (" .. tostring(said) .. ")")
ja2.expect(worldmap.assign("Ivan", "Train", "Practice", pick), "Ivan takes up practising")
ja2.expect(worldmap.merc("Ivan").assignmentName == "Practice", "Ivan practises (" .. pick .. ")")
ja2.expect(worldmap.merc("Ivan").trainStat ~= 0, "the training stat is set (" .. tostring(worldmap.merc("Ivan").trainStat) .. ")")
shots.take("world_map_train.png")
worldmap.assign("Ivan", "On Duty", "Squad 2")
-- A line that the menu does not have is no error: it says what there is, and no menu stays open to hold the clock.
local took, missing, lines = worldmap.assign("Ivan", "Train", "Juggling")
ja2.expect(took == false and missing:find("Juggling", 1, true) and #lines > 0, "no such line (" .. tostring(missing) .. ")")
ja2.expect(#worldmap.vm().mlines == 0, "the menu is closed again")
ja2.expect(worldmap.merc("Ivan").assignmentName == "Squad 2", "Ivan stays on his squad")

-- 6. Inventory: Barry drops a canteen in the sector; Ivan picks it up.
ja2.debug("campaign", {
	mercs = { { name = "Barry", sector = "A9", assignment = "squad", hold = "CANTEEN" } },
})
ja2.step(2)
ja2.expect(worldmap.hasItem("Barry", "CANTEEN"), "Barry carries the canteen")
local function centre(i)
	local e = ja2.find{ id = i }
	return e.x + e.w // 2, e.y + e.h // 2
end
ja2.click(id("map.team[" .. worldmap.line("Barry") .. "].name"))
ja2.waitIdle()
ja2.click(id("map.merc.inventory"))
ja2.waitIdle()
ja2.click(id("map.inv.openpool"))
ja2.waitIdle()
vm = worldmap.vm()
local slot
for _, g in ipairs(vm.gear) do if (g.name or ""):lower():find("canteen") then slot = math.tointeger(g.pos) end end
ja2.expect(slot, "the canteen is in one of Barry's slots")
local sx, sy = centre("map.inv.slot[" .. slot .. "]")
local gx, gy = centre("map.inv.grid")
ja2.drag(sx, sy, gx, gy)
ja2.waitIdle()
ja2.expect(not worldmap.hasItem("Barry", "CANTEEN"), "Barry dropped it in the sector")
shots.take("world_map_inventory.png")
ja2.click(id("map.inv.done"))
ja2.waitIdle()

ja2.click(id("map.team[" .. worldmap.line("Ivan") .. "].name"))
ja2.waitIdle()
ja2.click(id("map.merc.inventory"))
ja2.waitIdle()
ja2.click(id("map.inv.openpool"))
ja2.waitIdle()
vm = worldmap.vm()
local pile
for _, p in ipairs(vm.pool) do if (p.name or ""):lower():find("canteen") then pile = p end end
ja2.expect(pile, "the canteen lies in the sector")
local empty
for _, g in ipairs(vm.gear) do if g.pos >= 10 and g.art == "" then empty = math.tointeger(g.pos) break end end
ja2.expect(empty, "Ivan has an empty pocket")
ja2.click(id("map.inv.item[" .. math.tointeger(pile.index) .. "]"))
ja2.waitIdle()
ja2.click(id("map.inv.slot[" .. empty .. "]"))
ja2.waitIdle()
ja2.expect(worldmap.hasItem("Ivan", "CANTEEN"), "Ivan took the canteen")
ja2.expect(not worldmap.hasItem("Barry", "CANTEEN"), "and Barry no longer has it")
ja2.click(id("map.inv.done"))
ja2.waitIdle()
-- 7. Passing items from merc to merc: the cursor is empty after every pass, whatever happened.
ja2.debug("campaign", {
	mercs = {
		{ name = "Barry", sector = "A9", assignment = "squad",
		  items = { { item = "MINI14", condition = 100 }, { item = "CLIP556_30_AP" }, { item = "CLIP556_30_HP" }, { item = "LASERSCOPE" }, { item = "FIRSTAIDKIT" } } },
		{ name = "Ivan", sector = "A9", assignment = "squad" },
	},
})
ja2.step(2)
local function slotOf(name, item)
	for s, o in pairs(ja2.inventory(name).pockets) do if o.item == item then return s, o end end
end
local function freePocket(name)
	for s = 10, 17 do if not ja2.inventory(name).pockets[s] then return s end end
end
local function empty_hands(what)
	for _, n in ipairs{ "Barry", "Ivan" } do ja2.expect(not ja2.inventory(n).hand, "the cursor is empty after " .. what) end
end
local pocket = freePocket("Ivan")
local got, count = worldmap.passItem("Barry", slotOf("Barry", "FIRSTAIDKIT"), "Ivan", pocket)
ja2.expect(got and count == 1, "Ivan gets the first aid kit (" .. tostring(got) .. ", " .. tostring(count) .. ")")
ja2.expect(ja2.inventory("Ivan").pockets[pocket].item == "FIRSTAIDKIT", "it is in the pocket that was named")
empty_hands("a pass")
-- A rifle does not go into a small pocket: it goes back, and the reason is a sentence.
local rifle = slotOf("Barry", "MINI14")
local none, reason = worldmap.passItem("Barry", rifle, "Ivan", freePocket("Ivan"))
ja2.expect(none == nil and type(reason) == "string" and reason ~= "", "a refusal has its reason (" .. tostring(reason) .. ")")
ja2.expect(slotOf("Barry", "MINI14"), "Barry has the rifle again")
empty_hands("a refusal")
-- A laser scope goes onto the rifle through the description box, a magazine into it.
ja2.expect(worldmap.passItem("Barry", slotOf("Barry", "LASERSCOPE"), "Barry", slotOf("Barry", "MINI14")), "the scope is passed onto the rifle")
local fixed
for _, a in ipairs(select(2, slotOf("Barry", "MINI14")).attach) do fixed = fixed or a == "LASERSCOPE" end
ja2.expect(fixed, "the scope is on the rifle")
ja2.expect(not worldmap.vm().desc_open, "the description is closed again")
empty_hands("an attachment")
local gun
for _, clip in ipairs{ "CLIP556_30_HP", "CLIP556_30_AP" } do
	got, reason = worldmap.passItem("Barry", slotOf("Barry", clip), "Barry", slotOf("Barry", "MINI14"))
	gun = select(2, slotOf("Barry", "MINI14"))
	ja2.expect(got and gun.clip == clip and gun.ammo == 30,
		("the magazine is loaded (%s, %s: %s of %s)"):format(tostring(got), tostring(reason), tostring(gun.ammo), tostring(gun.clip)))
	empty_hands("loading")
end
-- A rifle that is full takes no magazine: the game would swap the two, and the rifle fits no small pocket.
local clips, hand = slotOf("Barry", "CLIP556_30_AP"), slotOf("Barry", "MINI14")
if clips then
	none, reason = worldmap.passItem("Barry", clips, "Barry", hand)
	ja2.expect(none == nil and slotOf("Barry", "CLIP556_30_AP") == clips and slotOf("Barry", "MINI14") == hand,
		"both are where they were (" .. tostring(reason) .. ")")
end
empty_hands("a swap undone")
-- A call without the target slot is refused before anything is picked up.
ja2.expect(not pcall(worldmap.passItem, "Barry", hand, "Ivan"), "a pass without a target slot is an error")
empty_hands("a wrong call")

-- 8. Two stacks change places whole: a click takes one of a stack to the cursor, and the rest follows.
ja2.debug("campaign", {
	mercs = {
		{ name = "Barry", sector = "A9", assignment = "squad", items = { { item = "CLIP556_30_AP", count = 3 } } },
		{ name = "Ivan", sector = "A9", assignment = "squad", items = { { item = "CLIP556_30_HP", count = 2 } } },
	},
})
ja2.step(2)
local mine, yours = slotOf("Barry", "CLIP556_30_AP"), slotOf("Ivan", "CLIP556_30_HP")
local mags = select(2, slotOf("Barry", "CLIP556_30_AP")).count
ja2.expect(mags > 1, "Barry has a stack (" .. tostring(mags) .. ")")
got, count = worldmap.passItem("Barry", mine, "Ivan", yours)
ja2.expect(got and count == mags, "the whole stack went over (" .. tostring(got) .. ", " .. tostring(count) .. ")")
local there, here = ja2.inventory("Ivan").pockets[yours], ja2.inventory("Barry").pockets[mine]
ja2.expect(there and there.item == "CLIP556_30_AP" and there.count == mags, "Ivan has it in the pocket that was named")
ja2.expect(here and here.item == "CLIP556_30_HP" and here.count == 2, "and Barry has Ivan's stack in its place")
empty_hands("two stacks swapped")

-- Into an empty pocket goes what the click took, and that is what the call says.
local before_pass = here.count
local free
for s = 13, 21 do
	if not ja2.inventory("Ivan").pockets[s] then free = s break end
end
ja2.expect(free, "Ivan has an empty pocket")
got, count = worldmap.passItem("Barry", mine, "Ivan", free)
local rest = ja2.inventory("Barry").pockets[mine]
local arrived = ja2.inventory("Ivan").pockets[free]
ja2.log(("one of a stack: %s %s, %d left, %d arrived"):format(tostring(got), tostring(count), rest and rest.count or 0,
	arrived and arrived.count or 0))
ja2.expect(got and arrived and count == arrived.count, "the count is what arrived")
ja2.expect(count == before_pass - (rest and rest.count or 0), "and what Barry has less")
empty_hands("a part of a stack")
ja2.expect(worldmap.passItem("Ivan", free, "Barry", mine), "and it goes back")

-- Barry lays the whole stack down in the sector and picks it up again.
local down, whyNot = worldmap.putDown("Barry", mine)
ja2.expect(down and #down == 1, "the stack is put down (" .. tostring(whyNot) .. ")")
ja2.expect(not ja2.inventory("Barry").pockets[mine], "the pocket is empty")
empty_hands("putting down")
down, whyNot = worldmap.putDown("Barry", mine)
ja2.expect(down == nil and whyNot:find("nothing in slot", 1, true), "an empty pocket is refused (" .. tostring(whyNot) .. ")")
worldmap.takeItems("Barry", { "CLIP556_30_HP" })
ja2.expect(slotOf("Barry", "CLIP556_30_HP"), "Barry has the magazines again")
mine = slotOf("Barry", "CLIP556_30_HP")

-- One of two first aid bags on the ground: he takes the fuller one and leaves the other for somebody else.
ja2.debug("campaign", { mercs = { { name = "Barry", sector = "A9", assignment = "squad",
	items = { { item = "MEDICKIT", condition = 40 }, { item = "MEDICKIT", condition = 90 }, { item = "CLIP556_30_HP", count = 2 } } } } })
ja2.step(2)
local bags = {}
for s, o in pairs(ja2.inventory("Barry").pockets) do if o.item == "MEDICKIT" then bags[#bags + 1] = s end end
ja2.expect(#bags == 2, "Barry has two bags (" .. #bags .. ")")
ja2.expect(worldmap.putDown("Barry", bags), "both are put down")
local took, whyLess = worldmap.takeItems("Barry", { MEDICKIT = 1 })
bags = {}
for _, o in pairs(ja2.inventory("Barry").pockets) do if o.item == "MEDICKIT" then bags[#bags + 1] = o.status end end
ja2.expect(#bags == 1 and bags[1] == 90, "he took one, the fuller (" .. #bags .. ", " .. tostring(bags[1]) .. "; " .. tostring(took.MEDICKIT) .. ", " .. tostring(whyLess) .. ")")
empty_hands("taking one of two")
mine = slotOf("Barry", "CLIP556_30_HP")

-- Somebody in another sector cannot be handed anything: the item goes back, and does not land in Barry's own pocket.
ja2.debug("campaign", { mercs = { { name = "Ivan", sector = "B9", assignment = "squad" } }, sectors = { ["B9"] = { enemy = false } } })
ja2.step(2)
local function kept()
	local all = {}
	for s, o in pairs(ja2.inventory("Barry").pockets) do all[#all + 1] = s .. "=" .. o.item .. "x" .. o.count end
	table.sort(all)
	return table.concat(all, " ")
end
local had = kept()
none, reason = worldmap.passItem("Barry", mine, "Ivan", freePocket("Ivan"))
ja2.expect(none == nil and reason:find("not let Ivan", 1, true), "Ivan is too far away (" .. tostring(reason) .. ")")
ja2.expect(kept() == had, "Barry has everything where it was: " .. kept())
empty_hands("a pass to another sector")

-- Dismissing. The game asks where the equipment goes: a sector it does not offer is refused with the question left open.
local function team()
	local names = {}
	for _, m in ipairs(ja2.state().mercs) do names[#names + 1] = m.name end
	table.sort(names)
	return table.concat(names, " ")
end
local offers = worldmap.contract("Barry")
ja2.expect(#offers > 0 and offers[1].price > 0, "Barry's contract menu has offers (" .. #offers .. ")")
local paid, whyNone = worldmap.contract("Barry", "Offer A Century")
ja2.expect(paid == nil and whyNone:find("no such offer", 1, true), "an offer that is not there is refused (" .. tostring(whyNone) .. ")")
ja2.expect(worldmap.vm().modal == "", "and the menu is shut")

local where, whyStay = worldmap.fire("Ivan", "P3")
ja2.expect(where == nil and whyStay:find("P3 is not offered", 1, true), "P3 is not offered (" .. tostring(whyStay) .. ")")
ja2.expect(team() == "Barry Ivan", "Ivan is still there while the game asks: " .. team())
local other = ja2.find{ id = "msgbox.button2" }.text
ja2.click{ id = "msgbox.button2" }
ja2.waitUntil(function() return team() == "Barry" end, 10000)
ja2.waitIdle()

local home, back = worldmap.fire("Barry", other)
ja2.expect(home == other, "Barry's equipment goes to " .. other .. " (" .. tostring(home) .. ", " .. tostring(back) .. ")")
ja2.expect(team() == "", "nobody is left: " .. team())

ja2.log("world map actions: native path OK")
