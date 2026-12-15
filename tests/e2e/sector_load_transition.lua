-- The native map must participate in its sector-load zoom/fade, not paint over
-- it. Sample the production transition at fixed progress, then enter tactical
-- from the map to verify that the handoff doesn't leave the scrim visible.
local campaign = require("lib.campaign")
local worldmap = require("lib.worldmap")

campaign.assertDataSource()
local size = ja2.screenSize()
local native = not (ja2.args and ja2.args[1] == "legacy")
if not native then ja2.setUiMode("mapscreen", "legacy") end
worldmap.staged{mercs = {{name = "Barry", sector = "A9", assignment = "squad"}}}
ja2.waitScreen("MAP_SCREEN")
ja2.expect(ja2.exists{id = "map.tactical"} == native, "the requested native or legacy map is showing")

local function sample()
	local colors, nonblack = {}, 0
	for h = 1, 5 do
		for w = 1, 5 do
			local x, y = math.floor(size.w * w / 6), math.floor(size.h * h / 6)
			colors[#colors + 1] = ja2.pixel(x, y)
			if not ja2.pixelIs(x, y, "#000000", 2) then nonblack = nonblack + 1 end
		end
	end
	return table.concat(colors, ","), nonblack
end

ja2.debug("transition", 0)
local start, lit = sample()
ja2.expect(lit >= 5, "the transition starts on the visible map")
ja2.screenshot("sector_transition_start.png")

ja2.step(2) -- redraw the unzoomed map before taking the next source frame
ja2.debug("transition", 0.4)
local middle, stillLit = sample()
ja2.expect(middle ~= start and stillLit >= 5, "the map visibly zooms before going black")
ja2.screenshot("sector_transition_zoom.png")

ja2.step(2)
ja2.debug("transition", 1)
local _, finalLit = sample()
ja2.expect(finalLit == 0, "the final fade covers the map at every sampled point (" .. finalLit .. " still visible)")
ja2.screenshot("sector_transition_black.png")

ja2.step(2)
local _, restored = sample()
ja2.expect(restored >= 5, "the next map frame does not retain the transition")
if native then
	ja2.click{id = "map.tactical"}
	ja2.waitScreen("GAME_SCREEN")
else
	campaign.enterSector{sector = "A9", clear_enemies = true}
end
ja2.waitIdle()
local state = ja2.state()
ja2.expect(state.sector == "A9", "the tactical load reached the selected sector")
ja2.expect(#state.mercs == 1 and state.mercs[1].name == "Barry" and state.mercs[1].sector == "A9",
	"the staged squad is present in the loaded sector")
local _, tactical = sample()
ja2.expect(tactical >= 5, "tactical is visible after the real load")
ja2.screenshot("sector_transition_tactical.png")
