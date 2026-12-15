-- Advance the real strategic clock by two weeks, saving and loading each week.
-- check_campaign_soak.py runs this script twice with the same seed and compares
-- the stable game state rather than screenshots or the save file's metadata.
local campaign = require("lib.campaign")
local worldmap = require("lib.worldmap")

campaign.assertDataSource()
ja2.waitScreen("MAINMENU_SCREEN")
worldmap.staged{
	day = 3, hour = 8, money = 60000,
	mercs = {{ name = "Barry", sector = "A9", assignment = "squad", contract_days_left = 45 }},
}
campaign.stage{ towns = { Drassen = { owned = true, loyalty = 70 } } }

local function clock() return ja2.state().time.totalSeconds end

local function sortedKeys(rows)
	local keys = {}
	for k in pairs(rows) do keys[#keys + 1] = k end
	table.sort(keys)
	return keys
end

local function snapshot()
	local s = ja2.campaign()
	local rows = { table.concat({"clock", clock(), s.day, s.money, s.difficulty}, "\t") }
	local function add(...)
		local cols = {...}
		for i, value in ipairs(cols) do cols[i] = tostring(value) end
		rows[#rows + 1] = table.concat(cols, "\t")
	end
	for _, m in ipairs(s.mercs) do
		add("merc", m.name, m.sector, m.betweenSectors, m.assignment, m.life, m.energy, m.contractDaysLeft)
	end
	for _, name in ipairs(sortedKeys(s.towns)) do
		local t = s.towns[name]
		add("town", name, t.owned, t.loyalty, t.militia.green, t.militia.regular, t.militia.elite)
	end
	for _, id in ipairs(sortedKeys(s.sectors)) do
		local sec = s.sectors[id]
		add("sector", id, sec.enemy, sec.admins, sec.troops, sec.elites)
	end
	return rows
end

local trace = {}
local start = clock()
for week = 1, 2 do
	local target = start + week * 7 * 86400
	-- At 60 min compression, one virtual second advances at most one game hour.
	-- Allow extra iterations for events that pause the map; don't warp past them.
	for _ = 1, 250 do
		if clock() >= target then break end
		worldmap.dismiss()
		worldmap.resume()
		ja2.wait(1000)
	end
	worldmap.dismiss()
	ja2.expect(clock() >= target, "week " .. week .. " did not advance: " .. clock() .. " < " .. target)
	ja2.expect(ja2.screen() == "MAP_SCREEN", "week " .. week .. " still has the strategic map")
	if not worldmap.vm().paused then
		ja2.click{id = "map.time.pause"}
		ja2.waitIdle()
	end
	local team = ja2.campaign().mercs
	ja2.expect(#team == 1 and team[1].name == "Barry" and team[1].sector == "A9",
		"week " .. week .. " retains Barry in the staging sector")
	local before = snapshot()
	local name = "soak-week-" .. week
	ja2.save(name)
	ja2.load(name)
	ja2.waitIdle()
	ja2.expect(ja2.screen() == "MAP_SCREEN", "week " .. week .. " reload returns to the map")
	local after = snapshot()
	ja2.expect(#before == #after, "week " .. week .. " preserves the state row count")
	for i, expected in ipairs(before) do
		ja2.expect(after[i] == expected, "week " .. week .. " reload changed " .. expected .. " to " .. after[i])
	end
	trace[#trace + 1] = "week\t" .. week
	for _, row in ipairs(after) do trace[#trace + 1] = row end
	print("week " .. week .. " saved and reloaded at campaign day " .. ja2.campaign().day)
end

for _, arg in ipairs(ja2.args or {}) do
	local path = arg:match("^trace=(.+)$")
	if path then
		local file = assert(io.open(path, "wb"))
		assert(file:write(table.concat(trace, "\n"), "\n"))
		assert(file:close())
	end
end
