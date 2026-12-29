-- Walking with the whole squad outside a fight (lib/squad.lua): one goes ahead and the other follows in his footsteps, and
-- a march stops for everybody when somebody is hurt. docs/automation.md "The whole squad".
local campaign = require("lib.campaign")
local battle = require("lib.battle")
local squad = require("lib.squad")

ja2.waitScreen("MAINMENU_SCREEN")
campaign.assertDataSource()
campaign.startWithTeam({ "Barry", "Ivan" })
ja2.debug("clearenemies")
ja2.step(5)

local HAND_GRENADE = 135

local function put(name, grid)
	ja2.debug("teleport", { merc = name, grid = grid })
	ja2.step(4)
	ja2.waitIdle()
end
local function xy(grid) return grid % 160, grid // 160 end

-- 1. Barry goes ahead, Ivan comes after him and stays on his tiles.
put("Barry", 4871)
put("Ivan", 4711)
local x, y = xy(4551)
local why, trail = squad.lead("Barry", x, y, { steps = 1 })
ja2.expect(why == "steps" and #trail == 2, ("one step: %s, %d tiles"):format(why, #trail))
why, trail = squad.lead("Barry", x, y, { trail = trail })
ja2.log(("lead: %s, %d tiles"):format(why, #trail))
ja2.expect(why == "arrived" and battle.merc("Barry").gridNo == 4551, "Barry gets there, got " .. why)
for i = 2, #trail do
	local ax, ay = xy(trail[i - 1])
	local bx, by = xy(trail[i])
	ja2.expect(math.max(math.abs(ax - bx), math.abs(ay - by)) == 1, "the trail has no gaps")
end
if #trail < 6 then
	why, trail = squad.lead("Barry", x - 6, y, { trail = trail })
	ja2.log("trail " .. table.concat(trail, " "))
	ja2.expect(why == "arrived", "and further on, got " .. why)
end
why = squad.follow({ "Ivan" }, trail, { gap = 2 })
ja2.expect(why == "arrived" and battle.merc("Ivan").gridNo == trail[#trail - 2],
	("Ivan is two tiles behind: %s, at %d"):format(why, battle.merc("Ivan").gridNo))

-- Who stands away from the trail would walk over ground that nobody has looked at, so he stays where he is.
local far = trail[1] + 4 * 160
put("Ivan", far)
local off, _, who = squad.follow({ "Ivan" }, trail, { gap = 2 })
ja2.expect(off == "off_trail" and who == "Ivan" and battle.merc("Ivan").gridNo == far,
	("Ivan stays: %s, %s, at %d"):format(off, tostring(who), battle.merc("Ivan").gridNo))

-- With a wide gap he does not cut the corner of a trail either: nobody has walked the ground beside it.
put("Barry", 4551)
why, trail = squad.lead("Barry", x - 6, y)
ja2.expect(why == "arrived", "Barry walks the first leg, got " .. why)
why, trail = squad.lead("Barry", x - 6, y + 6, { trail = trail })
ja2.expect(why == "arrived", "and the second, got " .. why)
ja2.log("bent trail " .. table.concat(trail, " "))
put("Ivan", trail[1])
local on, wait, beside = {}, ja2.wait, nil
for _, grid in ipairs(trail) do on[grid] = true end
ja2.wait = function(ms)
	repeat
		wait(math.min(ms, 50))
		ms = ms - 50
		local grid = battle.merc("Ivan").gridNo
		if not on[grid] then beside = grid end
	until ms <= 0
end
why = squad.follow({ "Ivan" }, trail, { gap = 4 })
ja2.wait = wait
ja2.expect(why == "arrived" and battle.merc("Ivan").gridNo == trail[#trail - 4],
	("Ivan is four tiles behind: %s, at %d"):format(why, battle.merc("Ivan").gridNo))
ja2.expect(not beside, "Ivan walks on the trail only, but he was on " .. tostring(beside))
ja2.expect(not pcall(squad.follow, { "Ivan" }, {}), "an empty trail is an error")

-- 2. Two mines beside each other on the way. The metal detector finds one at a time, and Barry goes round both.
put("Ivan", 4711)
put("Barry", 4551)
ja2.debug("hand", { merc = "Barry", item = "METALDETECTOR", count = 1 })
ja2.step(4)
for pocket = 7, 30 do
	if not ja2.inventory("Barry").hand then break end
	if ja2.inventory("Barry").pockets[pocket] == nil then
		local r = ja2.inventoryOp("click", { merc = "Barry", slot = pocket })
		ja2.log(("the detector to pocket %d: %s %s"):format(pocket, tostring(r.ok), tostring(r.why)))
	end
end
ja2.expect(not ja2.inventory("Barry").hand, "the detector is in a pocket")
ja2.key("escape")
ja2.step(4)
x, y = xy(4551)
local mines = { squad.at(x - 3, y), squad.at(x - 3, y - 1) }
for _, grid in ipairs(mines) do ja2.debug("mine", grid) end
local function mark(grid) return ja2.ground{ grid = grid, radius = 0 }.rows[1] end
ja2.expect(mark(mines[1]) ~= "x" and mark(mines[2]) ~= "x", "a mine nobody has found is not on the text map")
local life = battle.merc("Barry").life
why, trail = squad.lead("Barry", x - 8, y, { steps = 30 })
ja2.log(("minefield: %s, trail %s"):format(why, table.concat(trail, " ")))
ja2.expect(why == "arrived" and battle.merc("Barry").life == life, "Barry gets past the mines unhurt, got " .. why)
for _, grid in ipairs(mines) do
	ja2.expect(mark(grid) == "x", "the text map shows the flag at " .. grid)
	for _, at in ipairs(trail) do ja2.expect(at ~= grid, "he does not step on the mine at " .. grid) end
end

-- 3. Something goes off beside Ivan on the way: both stop where they are.
put("Barry", 4551)
put("Ivan", 4711)
x, y = xy(4871)
ja2.debug("explosion", 4712, HAND_GRENADE)
local places, who
why, places, who = squad.march({ { "Barry", x + 12, y }, { "Ivan", x + 12, y + 2 } })
ja2.log(("march: %s, %s"):format(why, tostring(who)))
ja2.expect(why == "hurt" and who:find("Ivan"), "the march stops because Ivan is hurt, got " .. why .. " " .. tostring(who))
ja2.wait(1500)
local before = battle.merc("Barry").gridNo
ja2.wait(1500)
ja2.expect(battle.merc("Barry").gridNo == before and not places[1].there, "and Barry goes no further")
