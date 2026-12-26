-- A loaded game comes up from black under one cover: the picture only ever gets
-- brighter, and the panels never show before the world does. (It used to
-- alternate between a dark and a bright picture, with the native panels lit over
-- a black world for the first frames.)
local campaign = require("lib.campaign")
local worldmap = require("lib.worldmap")

campaign.assertDataSource()
local size = ja2.screenSize()

-- Total brightness of a grid over the whole screen, world and panels alike.
local function brightness()
	local sum = 0
	for h = 1, 11 do
		for w = 1, 15 do
			local c = ja2.pixel(math.floor(size.w * w / 16), math.floor(size.h * h / 12))
			local r, g, b = c:match("^#(%x%x)(%x%x)(%x%x)")
			sum = sum + tonumber(r, 16) + tonumber(g, 16) + tonumber(b, 16)
		end
	end
	return sum
end

-- Load the newest save, `name`, through the options screen, a frame at a time from
-- the click on. The list opens with the newest save on top and selected.
local function loadAndWatch(name, screen)
	ja2.click{text = "Options", exact = true}
	ja2.waitScreen("OPTIONS_SCREEN")
	ja2.click{id = "options.load"}
	ja2.waitScreen("SAVE_LOAD_SCREEN")
	ja2.click{id = "saveload.confirm"}

	local levels, trace, black = {}, {}, false
	for frame = 1, 400 do
		ja2.step(1)
		if ja2.screen() == screen then
			local level = brightness()
			if level == 0 then black = true end
			if black then
				levels[#levels + 1] = level
				trace[#trace + 1] = tostring(level)
				if #levels == 40 then break end
			end
		end
	end
	print(name .. ": " .. table.concat(trace, " "))
	ja2.expect(#levels == 40, name .. ": the loaded screen starts from black")

	local final = levels[#levels]
	ja2.expect(final > 1000, name .. ": the picture is there after the fade")
	for i = 2, #levels do
		-- The world is alive under the cover (water, idle mercs), hence the margin.
		ja2.expect(levels[i] >= levels[i - 1] - final * 0.03,
			name .. ": frame " .. i .. " is darker than the one before it (" .. levels[i - 1] .. " -> " .. levels[i] .. ")")
	end
	local lit = 0
	while levels[lit + 1] < final * 0.97 do lit = lit + 1 end
	ja2.expect(lit >= 5 and lit <= 14, name .. ": the fade takes about 150 ms, took " .. lit .. " frames")
	ja2.waitIdle()
end

-- Into the sector, from a save made there.
worldmap.staged{mercs = {{name = "Barry", sector = "A9", assignment = "squad"}}}
ja2.waitScreen("MAP_SCREEN")
ja2.click{id = "map.tactical"}
ja2.waitScreen("GAME_SCREEN")
campaign.dismissHelp()
ja2.save("fade-tactical", "fade tactical")
loadAndWatch("fade tactical", "GAME_SCREEN")

-- Onto the map. A save returns to the screen the options were last opened from.
ja2.click{id = "tac.map"}
ja2.waitScreen("MAP_SCREEN")
ja2.click{text = "Options", exact = true}
ja2.waitScreen("OPTIONS_SCREEN")
ja2.click{id = "options.done"}
ja2.waitScreen("MAP_SCREEN")
ja2.save("fade-map", "fade map")
loadAndWatch("fade map", "MAP_SCREEN")
