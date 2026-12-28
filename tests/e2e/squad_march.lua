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

-- 2. Something goes off beside Ivan on the way: both stop where they are.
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
