-- The orders of lib/orders.lua in a quiet sector and in a fight, each with what it returns when it works and when the
-- game refuses it (issue #456), and the wounds, bandages and medical kits in ja2.state() (issue #459).
-- Aimed shots are in battle_player_view.lua. docs/automation.md "Orders".
local campaign = require("lib.campaign")
local battle = require("lib.battle")
local changes = require("lib.changes")
local orders = require("lib.orders")
local squad = require("lib.squad")

ja2.waitScreen("MAINMENU_SCREEN")
campaign.assertDataSource()
campaign.startWithTeam({ "Barry", "Ivan" })

local function told(what, r)
	ja2.log(("%s: %s %s\n%s"):format(what, r.why, r.message or "", changes.describe(r.changes)))
	return r
end
local function expect(what, r, ok, why)
	told(what, r)
	ja2.expect(r.ok == ok and r.why == why, ("%s: expected %s, got %s (%s)"):format(what, why, r.why, tostring(r.message)))
	return r
end
local function answerNo()
	if ja2.state().messageBox then
		ja2.click{ id = "msgbox.no" }
		ja2.waitIdle()
	end
end

-- A fight, Ivan wounded: 50 of his life left, bleeding 15.
local function fight()
	battle.stage{
		our = {
			{ name = "Barry", grid = 4871, items = { "FIRSTAIDKIT" }, stats = { bleeding = 0 } },
			{ name = "Ivan", grid = 4711, stats = { life = 50, bleeding = 15 } },
		},
		enemies = 1, distance = 40,
	}
end

-- 1. First aid in a fight, against the numbers in ja2.state().
fight()
local ivan = battle.merc("Ivan")
ja2.expect(ivan.life == 50 and ivan.bleeding == 15 and ivan.bandaged == ivan.lifeMax - 50 - 15,
	("Ivan's wounds: life %d of %d, bleeding %d, bandaged %d"):format(ivan.life, ivan.lifeMax, ivan.bleeding, ivan.bandaged))
local kit = battle.merc("Barry").medkits[1]
ja2.expect(kit and kit.item == "FIRSTAIDKIT" and kit.points > 0 and kit.status > 0, "Barry's kit is listed with its condition")
ja2.expect(#ivan.medkits == 0, "Ivan has no kit")
expect("auto-bandage in a fight", orders.autoBandage(), false, "refused")
expect("Ivan without a kit", orders.bandage("Ivan", "Ivan"), false, "no_medkit")
expect("Barry, who is not hurt", orders.bandage("Barry", "Barry"), false, "not_hurt")
local aid
for _ = 1, 6 do
	aid = told("first aid", orders.bandage("Barry", "Ivan"))
	if aid.why ~= "out_of_ap" and aid.why ~= "already_bandaging" then break end
	ja2.expect(battle.endTurn{ answer = true }, "the next turn comes")
end
ja2.expect(aid.ok and aid.why == "bandaged", "Ivan is bandaged, got " .. aid.why)
ivan = battle.merc("Ivan")
ja2.expect(ivan.bleeding == 0 and ivan.bandaged == ivan.lifeMax - ivan.life,
	("the wounds are bandaged: life %d of %d, bandaged %d"):format(ivan.life, ivan.lifeMax, ivan.bandaged))
local left = battle.merc("Barry").medkits[1]
ja2.expect(not left or left.points < kit.points, "and the kit has less in it")

-- 2. Moving in a fight: as far as the action points go.
fight()
ja2.expect(battle.tactical().inCombat and battle.merc("Barry").ap > 0, "a new fight, and Barry can move: AP " .. battle.merc("Barry").ap)
local held = expect("a way that is too long", orders.move("Barry", 5371, { max = 1 }), false, "detour")
ja2.expect(held.spent == 0 and held.at == held.from, "he stays where he is")
expect("a way over other tiles", orders.move("Barry", 5371, { within = { 5371 } }), false, "detour")
expect("a way over the allowed tile", orders.move("Barry", 5031, { within = { 5031 }, max = 1 }), true, "arrived")
fight()
local far = expect("a move beyond the action points", orders.move("Barry", 5371, { gait = "crawl" }), false, "out_of_ap")
ja2.expect(far.at ~= far.from and far.at ~= 5371 and far.spent > 0, "he got part of the way")
ja2.expect(battle.merc("Barry").stance == 1, "crawling")

-- Stances and reloading, each with the reason when it does not work.
local function armed(ap)
	battle.stage{
		our = {
			{ name = "Barry", grid = 4871, weapon = "GLOCK_17", ammo = "CLIP9_15", stats = { ap = ap } }, -- and two spare magazines
			{ name = "Ivan", grid = 4711, stats = { life = 50, bleeding = 15 } },
		},
		enemies = 1, distance = 40,
	}
	ja2.log(("Barry: %d AP, %d of %d rounds"):format(battle.merc("Barry").ap, ja2.loadout("Barry").rounds, ja2.loadout("Barry").capacity))
end
-- Turning on the spot: it costs points, and nothing when he looks that way already.
armed(60)
told("a look ahead", orders.face("Barry", 4711))
local turn = expect("a look behind him", orders.face("Barry", 5031), true, "turned")
ja2.expect(turn.direction == 4 and turn.spent > 0 and battle.merc("Barry").gridNo == 4871,
	("he looks south from where he stands: direction %d for %d AP"):format(turn.direction, turn.spent))
turn = expect("the same again", orders.face("Barry", 5031), true, "facing")
ja2.expect(turn.spent == 0, "which costs nothing")
turn = expect("the other way", orders.face("Barry", 4711), true, "turned")
ja2.expect(turn.direction == 0, "north, got " .. turn.direction)
ja2.expect(ja2.cursor().shape ~= "look", "the pointer walks again")
expect("his own tile", orders.face("Barry", 4871), false, "no_target")
-- A wrong call is a mistake in the script.
ja2.expect(not pcall(orders.loot, "Barry", "4872"), "a place that is no tile is an error")
ja2.expect(not pcall(orders.face, "Barry"), "and so is none at all")

armed(60)
expect("a crouch", orders.stance("Barry", "crouch"), true, "in_stance")
ja2.expect(battle.merc("Barry").stance == 3, "he crouches")
ja2.expect(ja2.loadout("Barry").capacity == 15, "a Glock 17 takes 15 rounds")
expect("a full magazine", orders.reload("Barry"), false, "full")
-- A shot at the ground, then a new magazine, and once more with the points for the shot alone.
local function shoot()
	local had, rounds = battle.merc("Barry").ap, ja2.loadout("Barry").rounds
	told("a shot at the ground", orders.shootPlace("Barry", 4876))
	ja2.expect(ja2.loadout("Barry").rounds == rounds - 1, "one round less, got " .. ja2.loadout("Barry").rounds)
	return had - battle.merc("Barry").ap
end
armed(60)
local cost = shoot()
local fresh = expect("a new magazine", orders.reload("Barry"), true, "reloaded")
ja2.expect(fresh.before == 14 and fresh.after == 15 and fresh.ap > 1, ("%d to %d rounds for %d AP"):format(fresh.before, fresh.after, fresh.ap))
armed(cost + 1)
shoot()
local short = expect("no points for it", orders.reload("Barry"), false, "no_ap")
ja2.expect(short.message ~= nil and short.after == 14, "the game says so: " .. tostring(short.message))

-- One point is too few to turn round.
armed(1)
local stuck = orders.face("Barry", battle.merc("Barry").direction == 0 and 5031 or 4711)
told("a turn without the points", stuck)
ja2.expect(not stuck.ok and stuck.why == "no_ap" or stuck.spent == 1, "no points, no turn: " .. stuck.why)
-- One of ours on the tile is no place to shoot at.
armed(60)
local mate = expect("a shot at Ivan's tile", orders.shootPlace("Barry", 4711), false, "friend")
ja2.expect(mate.message == "Ivan" and ja2.loadout("Barry").rounds == 15, "no round left the gun")
-- Nothing in his hand: nothing to shoot with.
local bare = orders.drop("Barry", "GLOCK_17")
ja2.expect(bare.ok, "Barry drops the gun: " .. bare.why)
expect("a shot without a gun", orders.shootPlace("Barry", 4876), false, "no_gun")
expect("an aimed shot without a gun", orders.aimedShot("Barry", 4911), false, "no_gun")
ja2.expect(squad.look():find("Barry[^\n]*EMPTY HANDS"), "the look says so: " .. squad.look())

-- A gun that jams costs a round and does not fire; the next shots try to clear it first.
armed(60)
ja2.expect(ja2.loadout("Barry").jammed == false, "his gun works")
ja2.debug("jam")
expect("the gun jams", orders.shootPlace("Barry", 4876), false, "jammed")
ja2.expect(ja2.loadout("Barry").jammed and ja2.loadout("Barry").rounds == 14, "jammed, and one round is gone")
local cleared
for _ = 1, 8 do
	cleared = told("another try", orders.shootPlace("Barry", 4876))
	if cleared.why ~= "jammed" then break end
end
if cleared.why ~= "no_ap" then ja2.expect(not ja2.loadout("Barry").jammed, "it works again: " .. cleared.why) end

-- 3. The fight is over, and Ivan bleeds: the game's own first aid for everybody.
ja2.debug("clearenemies")
ja2.step(5)
battle.endTurn{ answer = true }
ja2.wait(1500)
answerNo()
ja2.expect(not battle.tactical().inCombat, "the sector is quiet")
expect("a shot out of a fight", orders.aimedShot("Barry", 5195), false, "not_in_fight")
local all = expect("auto-bandage", orders.autoBandage(), true, "bandaged")
ja2.expect(#all.treated == 1 and all.treated[1].name == "Ivan", "it treated Ivan")
ja2.expect(battle.merc("Ivan").bleeding == 0, "who bleeds no more")
expect("auto-bandage with nobody hurt", orders.autoBandage(), false, "refused")

-- 4. Moving in a quiet sector.
local move = expect("a run", orders.move("Ivan", 4551, { gait = "run" }), true, "arrived")
ja2.expect(move.at == 4551 and battle.merc("Ivan").gridNo == 4551, "Ivan is where he was sent")
move = expect("a walk, then crouching", orders.move("Ivan", 4710, { gait = "walk", stance = "crouch" }), true, "arrived")
ja2.expect(battle.merc("Ivan").stance == 3, "he crouches")
expect("into a wall", orders.move("Ivan", 4874), false, "no_path")
expect("a limit where no way is shown", orders.move("Ivan", 4551, { max = 5 }), false, "no_preview")
local taken = expect("onto somebody", orders.move("Ivan", battle.merc("Barry").gridNo), false, "occupied")
ja2.expect(taken.message == "Barry", "it says who stands there: " .. tostring(taken.message))
local ok, err = pcall(orders.move, "Ivan", 4711, { gate = "run" })
ja2.expect(not ok and tostring(err):find("gate", 1, true) ~= nil, "a misspelled option is an error: " .. tostring(err))

-- A debt of action points that a fight left behind does not hold anybody, and is not carried into the next fight.
battle.stage{
	our = { { name = "Barry", grid = 4871, stats = { ap = -23 } }, { name = "Ivan", grid = 4711 } },
	enemies = 0, start = false,
}
ja2.expect(battle.merc("Barry").ap == -23 and not battle.tactical().inCombat, "Barry owes APs in a quiet sector")
expect("a walk with a debt", orders.move("Barry", 5031), true, "arrived")
expect("onto the gun he dropped", orders.move("Barry", 4871, { gait = "run" }), false, "items")
expect("a run with a debt", orders.move("Barry", 5191, { gait = "run" }), true, "arrived")

-- Both at once, one of them to a tile in a wall: he takes one beside it. Then some minutes of the clock.
local how, places = squad.march({ { "Barry", 4551 % 160, 4551 // 160, gait = "run" }, { "Ivan", 4874 % 160, 4874 // 160 } })
ja2.expect(how == "arrived" and #places == 2, "the march: " .. how)
ja2.expect(battle.merc("Barry").gridNo == 4551 and battle.merc("Ivan").gridNo ~= 4710, "both have moved")
local clock = ja2.state().time
local minute = (clock.hour * 60 + clock.minute + 3) % 1440
ja2.expect(squad.waitUntil(minute // 60, minute % 60) == "time", "nothing disturbs the wait")
clock = ja2.state().time
ja2.expect((clock.hour * 60 + clock.minute - minute) % 1440 <= 1, "three minutes later")
expect("Barry back", orders.move("Barry", 4871), true, "arrived")
expect("Ivan back", orders.move("Ivan", 4711), true, "arrived")

-- 5. Picking things up: one of three, then the rest.
for _, item in ipairs({ 71, 72, 1 }) do ja2.debug("item", 4872, item) end
ja2.step(4)
local loot = expect("a look", orders.loot("Barry", 4872, { take = "none" }), true, "looked")
ja2.expect(loot.items and #loot.items == 3 and next(loot.taken) == nil, "three things lie there, and they stay there")
expect("something else", orders.loot("Barry", 4872, { take = { "NOPE" } }), false, "not_listed")
loot = expect("the pistol", orders.loot("Barry", 4872, { take = { "GLOCK_17" } }), true, "taken")
ja2.expect(loot.taken.GLOCK_17 == 1 and not loot.taken.CLIP9_15, "only the pistol")
ja2.expect(next(loot.left) == nil, "nothing that was asked for is left behind")
loot = expect("the rest", orders.loot("Barry", 4872), true, "taken")
ja2.expect(loot.taken.CLIP9_15 and loot.taken.CLIP9_30, "both magazines")
expect("an empty tile", orders.loot("Barry", 5191), false, "nothing_there")

-- From lying down: he gets up for it first and stands still meanwhile, which is not the end of the order.
ja2.debug("item", 4711, 71)
ja2.step(4)
expect("Ivan lies beside it", orders.move("Ivan", 4710, { stance = "prone" }), true, "arrived")
loot = expect("a magazine from lying down", orders.loot("Ivan", 4711), true, "taken")
ja2.expect(loot.taken.CLIP9_15 or loot.taken.CLIP9_30, "he has it")
ja2.expect(battle.merc("Ivan").action == nil, "and nothing is left for him to do")

-- Putting things down: by name, by slot, more than he has.
local function has(name, item)
	local n = 0
	for _, it in pairs(ja2.inventory(name).pockets) do if it.item == item then n = n + it.count end end
	return n
end
local mags = has("Barry", "CLIP9_15")
local put = expect("one magazine", orders.drop("Barry", "CLIP9_15", 1), true, "dropped")
ja2.expect(put.dropped == 1 and has("Barry", "CLIP9_15") == mags - 1, "one of " .. mags .. " is gone")
put = expect("the others", orders.drop("Barry", "CLIP9_15"), true, "dropped")
ja2.expect(put.dropped == mags - 1 and has("Barry", "CLIP9_15") == 0, "all of them")
expect("none left", orders.drop("Barry", "CLIP9_15"), false, "have_not")
put = expect("what is in his hand", orders.drop("Barry", 5), true, "dropped")
ja2.expect(ja2.inventory("Barry").pockets[5] == nil and ja2.inventory().hand == nil, "his hand and the cursor are empty")
loot = expect("all of it back", orders.loot("Barry", battle.merc("Barry").gridNo), true, "taken")
ja2.expect(has("Barry", "CLIP9_15") == mags, "the magazines are back")

-- More than fits: the rest lies on the ground again, not on the cursor, where it would stop every other order.
for _ = 1, 40 do ja2.debug("item", 4872, 14) end
ja2.step(4)
loot = told("more than he can carry", orders.loot("Barry", 4872))
ja2.expect(next(loot.left) ~= nil, "some of it is left")
ja2.expect(ja2.inventory().hand == nil, "the cursor is empty")
expect("and he still takes orders", orders.move("Barry", 4871), true, "arrived")
-- The same with one item alone, which comes up without a menu.
ja2.debug("item", 5031, 14)
ja2.step(4)
loot = expect("one more, alone", orders.loot("Barry", 5031), false, "no_room")
ja2.expect(loot.items and #loot.items == 1, "it is named")
ja2.expect(ja2.inventory().hand == nil, "and it is not left on the cursor")
expect("so he takes orders", orders.move("Barry", 4871), true, "arrived")

-- With every pocket taken, what is left of a stack goes onto another stack of the same item.
local free = {}
for slot = 10, 21 do -- the pockets of what he wears
	local there = ja2.inventory("Barry").pockets[slot]
	if #free < 2 and there and there.item ~= "LETTER" and there.item ~= "FIRSTAIDKIT" then -- both are used below
		expect("pocket " .. slot, orders.drop("Barry", slot), true, "dropped")
		ja2.debug("hand", { merc = "Barry", item = "CLIP38_6", count = 2 - #free })
		ja2.expect(ja2.inventoryOp("click", { merc = "Barry", slot = slot }).ok and not ja2.inventory().hand, "magazines in pocket " .. slot)
		free[#free + 1] = slot
	end
end
-- Another magazine in his hand: the MP5K would not fit into the pocket that the small one comes out of.
expect("the gun out of his hand", orders.drop("Barry", 5), true, "dropped")
ja2.debug("hand", { merc = "Barry", item = "CLIP9_15" })
ja2.expect(ja2.inventoryOp("click", { merc = "Barry", slot = 5 }).ok, "a magazine in his hand")
local ready = orders.ready("Barry", "CLIP38_6")
ja2.expect(ready.ok and ready.why == "ready", "a magazine out of a full pack: " .. ready.why)
local pack = ja2.inventory("Barry").pockets
ja2.expect(ready.held == "CLIP38_6" and pack[5].count == 1, "one magazine is in his hand")
ja2.expect(pack[free[2]].item == "CLIP38_6" and pack[free[2]].count == 2, "the other one is on the second stack")
ja2.expect(ja2.inventory().hand == nil, "nothing is on the cursor")

-- 6. Talking: an approach, a thing handed over, somebody who is not there.
ja2.debug("npcs", { profiles = { "Fatima" } })
ja2.step(4)
ja2.waitIdle()
local talk = expect("a talk", orders.talk("Barry", "Fatima", "friendly"), true, "talked")
ja2.expect(#talk.greeting + #talk.said > 0, "her words come back")
talk = expect("the letter", orders.talk("Barry", "Fatima", nil, { give = "LETTER" }), true, "gave")
expect("the letter again", orders.talk("Barry", "Fatima", nil, { give = "LETTER" }), false, "no_item")
expect("somebody who is not there", orders.talk("Barry", "Miguel"), false, "nobody_there")

-- 7. The map screen has the same numbers.
ivan = battle.merc("Ivan")
campaign.toMap()
for _, m in ipairs(ja2.state().mercs) do
	if m.name == "Ivan" then
		ja2.expect(m.bleeding == ivan.bleeding and m.bandaged > 0, ("on the map: bleeding %d, bandaged %d"):format(m.bleeding, m.bandaged))
	elseif m.name == "Barry" then
		ja2.expect(#m.medkits > 0 and m.medkits[1].points > 0, "Barry's kit is listed on the map as well")
	end
end
ja2.log("orders OK")
