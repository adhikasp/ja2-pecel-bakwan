-- The tactical ground as text (ja2.ground) and the screen in words (lib/screen.lua): docs/automation.md "Looking".
-- Which character a tile gets is unit-tested in Automation/GroundPicture_unittest.cc; here it is a real sector, held
-- against the line of sight and against what the player may know.
local campaign = require("lib.campaign")
local battle = require("lib.battle")
local screen = require("lib.screen")

ja2.waitScreen("MAINMENU_SCREEN")
campaign.assertDataSource()
campaign.startWithTeam({ "Barry", "Ivan" })
ja2.waitIdle()

local barry = battle.mercs()[1]
local at = { x = barry.gridNo % 160, y = barry.gridNo // 160 }

-- the size, the default centre, and the edge of the map
local g = ja2.ground{ x = at.x, y = at.y, radius = 5 }
ja2.expect(g.w == 11 and g.h == 11 and #g.rows == 11, ("a radius of 5 is 11 by 11, got %d by %d"):format(g.w, g.h))
ja2.expect(g.x == at.x - 5 and g.y == at.y - 5, "and the first tile is the north-west one")
for _, row in ipairs(g.rows) do ja2.expect(#row == g.w, "every row has a character per tile") end
local d = ja2.ground{ grid = barry.gridNo, radius = 5 }
ja2.expect(table.concat(d.rows) == table.concat(g.rows), "a grid number means the same place as its x and y")
local corner = ja2.ground{ x = 0, y = 0, radius = 3 }
ja2.expect(corner.w == 4 and corner.h == 4, "the map ends at its edge")
ja2.expect(corner.rows[1]:sub(1, 1) == " ", "and the unused corner of the diamond is blank")
ja2.expect(not pcall(ja2.ground, { x = 5 }), "an x without a y is refused")
ja2.expect(not pcall(ja2.ground, { grid = -1 }), "so is a grid number off the map")

-- the whole sector: doors are on the map where the list says, and unseen rooms stay shut
local all = ja2.ground{ x = 80, y = 80, radius = 160 }
ja2.expect(all.w == 160 and all.h == 160, "a large radius is the whole sector")
local count = {}
for _, t in ipairs(all.things) do
	count[t.kind] = (count[t.kind] or 0) + 1
	ja2.expect(t.gridNo == t.y * 160 + t.x, "a thing has the grid number of its tile")
	local c = all.rows[t.y + 1]:sub(t.x + 1, t.x + 1)
	if t.kind == "door" then ja2.expect(c == "+" or c == "'", ("the door at %d,%d is drawn, got %q"):format(t.x, t.y, c)) end
end
local text = table.concat(all.rows)
ja2.log(("doors %d, windows %d, containers %d"):format(count.door or 0, count.window or 0, count.container or 0))
ja2.expect((count.door or 0) > 0, "Omerta has doors")
ja2.expect(text:find("#", 1, true) and text:find("T", 1, true), "walls and trees")
ja2.expect(text:find("?", 1, true), "and rooms nobody has looked into")

-- the words: the map with the people on it, and the same call on the map screen
battle.usePlayerView(true)
local s = screen.read()
ja2.log(s)
ja2.expect(s:find("Barry", 1, true) and s:find("Ivan", 1, true), "the report names the squad")
ja2.expect(s:find(("(%d,%d)"):format(at.x, at.y), 1, true), "with the tile each one is on")
ja2.key("m")
ja2.waitScreen("MAP_SCREEN")
ja2.waitIdle()
s = screen.read()
ja2.log(s)
ja2.expect(s:find("Day 1", 1, true) and s:find("Barry", 1, true), "the map screen has the clock and the team")
