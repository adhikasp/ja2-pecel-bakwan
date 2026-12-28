-- What changed between two moments of the game, as a list a script (or a playtester reading its log)
-- can act on (issue #457): who was hit, who bleeds, who went down, which enemies came into view,
-- who arrived, whose contract offer is up. The time-passing helpers of lib/battle.lua and
-- lib/worldmap.lua return it. Load with: local changes = require("lib.changes")
--
--     local before = changes.snapshot()
--     ... play ...
--     for _, c in ipairs(changes.diff(before)) do ja2.log(c.kind .. ": " .. c.text) end
--
-- Every entry is { kind, text, ... }. It only tells what the player could know: an enemy nobody has seen
-- is not in it, dead or alive.
--
--     hit         name, from, to       lost life
--     bleeding    name, bleeding       bleeds more than before
--     down        name, life           unconscious
--     dead        name
--     left        name                 no longer on the team
--     arrived     name, sector         reached a sector
--     assignment  name, from, to
--     asleep      name                 went to sleep (too tired to go on)
--     enemy_seen  id, gridNo, name     came into view
--     enemy_noticed                    seen for a moment, or heard; ja2.playerView().remembered has the place
--     enemy_killed id, name
--     enemy_gone  id, name             seen before and not in the sector any more: killed, or fled
--     sector_lost sector               the enemy took a sector that was ours
--     message     text                 a new line in the message log

local changes = {}

local CONSCIOUS = 15 -- OKLIFE: below it a merc is down

local function onMap() return ja2.screen() == "MAP_SCREEN" end

-- How many enemies died in the battle in this sector so far.
local function enemyDead()
	local report = ja2.battleReport()
	return report and report.started and report.enemy.dead or 0
end

-- What diff() compares. Cheap enough to take before every turn or journey.
function changes.snapshot()
	local s = ja2.state()
	local snap = {
		minutes = s.time.totalMinutes,
		mercs = {}, order = {}, enemies = {}, sectors = {},
		messages = ja2.messages(), enemyDead = enemyDead(),
	}
	for _, m in ipairs(s.mercs) do
		snap.mercs[m.name] = m
		snap.order[#snap.order + 1] = m.name
	end
	for _, e in ipairs(s.tactical.enemies or {}) do snap.enemies[e.id] = e end
	if onMap() then
		for name, sector in pairs(ja2.campaign().sectors) do snap.sectors[name] = sector.enemy end
	end
	return snap
end

-- The lines of @a after that came after the ones in @a before. The log drops its oldest lines when it is
-- full, so this looks for the longest end of the old one that the new one starts with. It drops them by the
-- printed line, so the first message may have lost its beginning.
function changes.newMessages(before, after)
	for drop = 0, #before do
		local n, same = #before - drop, #before - drop <= #after
		for i = n, 1, -1 do
			if not same then break end
			same = before[drop + i] == after[i] or (i == 1 and after[1] ~= "" and before[drop + 1]:sub(-#after[1]) == after[1])
		end
		if same then
			local out = {}
			for i = n + 1, #after do out[#out + 1] = after[i] end
			return out
		end
	end
	return {}
end

-- The list of what happened from @a before to @a after (now, when it is left out).
function changes.diff(before, after)
	after = after or changes.snapshot()
	local list = {}
	local function add(kind, text, fields)
		local c = fields or {}
		c.kind, c.text = kind, text
		list[#list + 1] = c
	end

	for _, name in ipairs(before.order) do
		local a, b = before.mercs[name], after.mercs[name]
		if not b then
			add("left", name .. " is no longer on the team", { name = name })
		else
			if b.life < a.life then
				add("hit", ("%s lost %d life (%d left)"):format(name, a.life - b.life, b.life), { name = name, from = a.life, to = b.life })
			end
			if b.life <= 0 and a.life > 0 then
				add("dead", name .. " is dead", { name = name })
			else
				if b.life < CONSCIOUS and a.life >= CONSCIOUS then add("down", name .. " is down", { name = name, life = b.life }) end
				if b.bleeding > a.bleeding then add("bleeding", name .. " is bleeding", { name = name, bleeding = b.bleeding }) end
			end
			if not b.betweenSectors and (a.betweenSectors or a.sector ~= b.sector) then
				add("arrived", name .. " arrived in " .. b.sector, { name = name, sector = b.sector })
			end
			if a.assignmentName ~= b.assignmentName then
				add("assignment", ("%s: %s -> %s"):format(name, a.assignmentName, b.assignmentName),
					{ name = name, from = a.assignmentName, to = b.assignmentName })
			end
			if b.asleep and not a.asleep then add("asleep", name .. " went to sleep", { name = name }) end
		end
	end

	local ids = {}
	for id in pairs(after.enemies) do ids[#ids + 1] = id end
	table.sort(ids)
	for _, id in ipairs(ids) do
		local a, b = before.enemies[id], after.enemies[id]
		if b.dead then
			if a and not a.dead and (a.visible or a.known or b.visible) then
				add("enemy_killed", b.name .. " was killed", { id = id, name = b.name })
			end
		elseif b.visible and not (a and a.visible) then
			add("enemy_seen", ("%s is in sight at %d"):format(b.name, b.gridNo), { id = id, name = b.name, gridNo = b.gridNo })
		elseif b.known and not (a and a.known) then
			add("enemy_noticed", "an enemy was seen for a moment, or heard")
		end
	end

	-- The dead leave the list with their corpse, and so does one who flees the sector: only the number of dead tells them apart.
	local gone = {}
	for id in pairs(before.enemies) do
		if not after.enemies[id] and not before.enemies[id].dead then gone[#gone + 1] = id end
	end
	table.sort(gone)
	local died = after.enemyDead - before.enemyDead
	if died < 0 then died = after.enemyDead end -- another battle began
	for _, id in ipairs(gone) do
		local a = before.enemies[id]
		if a.visible or a.known then
			if died >= #gone then
				add("enemy_killed", a.name .. " was killed", { id = id, name = a.name })
			else
				add("enemy_gone", a.name .. " is gone: killed, or fled", { id = id, name = a.name })
			end
		end
	end

	local lost = {}
	for name, enemy in pairs(after.sectors) do
		if enemy and before.sectors[name] == false then lost[#lost + 1] = name end
	end
	table.sort(lost)
	for _, name in ipairs(lost) do add("sector_lost", "the enemy took " .. name, { sector = name }) end

	for _, text in ipairs(changes.newMessages(before.messages, after.messages)) do add("message", text) end
	return list
end

-- The first entry of one of the given kinds, or nil: changes.find(list, "dead", "down").
function changes.find(list, ...)
	for _, c in ipairs(list) do
		for _, kind in ipairs({ ... }) do
			if c.kind == kind then return c end
		end
	end
	return nil
end

-- The list as one readable block, for a log or a failed check.
function changes.describe(list)
	local lines = {}
	for _, c in ipairs(list) do lines[#lines + 1] = c.kind .. ": " .. c.text end
	return #lines > 0 and table.concat(lines, "\n") or "(nothing changed)"
end

return changes
