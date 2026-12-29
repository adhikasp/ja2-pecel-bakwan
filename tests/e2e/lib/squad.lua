-- A whole squad in a fight, for playing on: one look at everybody, the odds on what is in sight, a turn of
-- shooting, and turns in a row until something needs a decision. Built on lib/battle.lua and lib/orders.lua,
-- and like them it uses the mouse and the keys only. Turn battle.usePlayerView() on first.
-- Load with: local squad = require("lib.squad")

local battle = require("lib.battle")
local changes = require("lib.changes")
local orders = require("lib.orders")

local squad = {}

local WORLD_COLS = 160
local HAND = 5 -- the main hand's slot
local STANCE = { [6] = "stand", [3] = "crouch", [1] = "prone" }
local DYING = 15
local NO_BREATH = 10 -- OKBREATH: who has fallen over for lack of it stays down below this

local function xy(grid) return grid % WORLD_COLS, math.floor(grid / WORLD_COLS) end

-- The tile at x, y (as squad.look() prints them).
function squad.at(x, y) return y * WORLD_COLS + x end

local function place(grid)
	local x, y = xy(grid)
	return ("(%d,%d)"):format(x, y)
end
squad.place = place

-- Everybody on a few lines: the mercs (life, energy, action points, stance, tile, ammo), the enemies in sight with
-- the distance to the nearest merc, and where others were last seen or heard.
function squad.look()
	local t = battle.tactical()
	local out = { t.inCombat and (t.ourTurn and (t.interrupt and "INTERRUPT" or "OUR TURN") or "ENEMY TURN") or "no combat" }
	local popup = ja2.popup()
	if popup.kind == "talk" then
		out[1] = out[1] .. (" | %s TALKS (battle.hearOut): %s"):format(popup.talk.name, popup.talk.line)
	end
	local mercs = battle.mercs()
	-- Only the squad on the bar has cards, so the ammo of the others is not shown.
	local cards = {}
	for _, c in ipairs(ja2.viewModel("tactical").cards) do cards[c.name] = c end
	for i, m in ipairs(mercs) do
		local card = cards[m.name] or { ammo = "" }
		if m.life == 0 then
			out[#out + 1] = ("%d %-8s DEAD %s"):format(i, m.name, place(m.gridNo))
		else out[#out + 1] = ("%d %-8s %d/%d e%d ap%d %s %s %s%s%s"):format(i, m.name, m.life, m.lifeMax, m.energy, m.ap,
			STANCE[m.stance] or "?", place(m.gridNo), tostring(card.ammo), m.bleeding > 0 and " BLEEDS " .. m.bleeding or "",
			(m.life < DYING and " DOWN" or m.energy < NO_BREATH and " NO BREATH" or "")
				.. (ja2.inventory(m.name).pockets[HAND] and "" or " EMPTY HANDS"))
		end
	end
	for _, e in ipairs(battle.enemies()) do
		local near, d = nil, math.huge
		for _, m in ipairs(mercs) do
			local far = battle.distance(m.gridNo, e.gridNo)
			if far < d then near, d = m.name, far end
		end
		out[#out + 1] = ("SEEN %s%s %s, %s, %.0f from %s"):format(place(e.gridNo), e.level > 0 and " ROOF" or "",
			e.tank and "TANK (bullets do nothing)" or STANCE[e.stance] or tostring(e.stance), tostring(battle.condition(e)), d, near or "nobody")
	end
	for _, r in ipairs(battle.remembered() or {}) do
		out[#out + 1] = ("last %s %s%s, %s turns ago"):format(tostring(r.how), place(r.gridNo), r.level > 0 and " ROOF" or "", tostring(r.turnsAgo))
	end
	return table.concat(out, "\n")
end

-- The enemies in sight with the chance merc @a who has on each at aim level @a aim, best first: { enemy, chance, ap }.
-- @a most = how many of the nearest to try (5); a tank is left out. Nothing is fired, except at a certain hit: then the second result is
-- that shot. The third is why the last enemy tried is not on the list (orders.aimedShot's `why`).
function squad.odds(who, aim, most)
	local m = battle.merc(who)
	local list = {}
	for _, e in ipairs(battle.enemies()) do
		if not e.tank then list[#list + 1] = e end
	end
	table.sort(list, function(a, b) return battle.distance(m.gridNo, a.gridNo) < battle.distance(m.gridNo, b.gridNo) end)
	local out, why = {}, "no_target"
	for n = 1, math.min(most or 5, #list) do
		local r = orders.aimedShot(who, list[n], { aim = aim or 0, min = 100 })
		if r.ok then return out, r end -- a certain hit: it is fired
		why = r.why
		if r.why == "below_min" then out[#out + 1] = { enemy = list[n], chance = r.chance, ap = r.ap, aim = r.aim } end
		if r.why == "no_ap" or r.why == "not_our_turn" or r.why == "unconscious" then break end
	end
	table.sort(out, function(a, b) return a.chance > b.chance end)
	return out, nil, why
end

-- What came of a shot of orders.aimedShot, in words.
function squad.shotSays(r)
	if r.hit then return "HIT" .. (r.damage and " -" .. r.damage or "") .. (r.inSight == false and ", target gone" or "") end
	return r.hit == nil and "target gone" or "miss"
end

-- Shoot with merc @a who at the best target in sight for as long as the odds are at least @a min percent (35).
-- opts: min, aim (levels, 2), shots (most shots, 4), keep (action points to leave him, 0), most (how many of the
-- nearest to try), log (a list for the lines).
-- Returns the number of shots, and why he stopped: no_target, below_min, no_ap, shots, or what orders.aimedShot said.
function squad.shoot(who, opts)
	opts = opts or {}
	local min, aim, log = opts.min or 35, opts.aim or 2, opts.log or {}
	local fired, why = 0, "shots"
	while fired < (opts.shots or 4) do
		local m = battle.merc(who)
		if not m or m.life < DYING then why = "unconscious" break end
		if #battle.enemies() == 0 then why = "no_target" break end
		if m.ap <= (opts.keep or 0) then why = "no_ap" break end
		local best, r, reason = squad.odds(who, aim, opts.most)
		if not r then
			if not best[1] then why = reason break end
			if best[1].chance < min then why = "below_min " .. best[1].chance break end
			if m.ap - best[1].ap < (opts.keep or 0) then why = "no_ap" break end
			r = orders.aimedShot(who, best[1].enemy, { aim = aim, min = min })
		end
		if not r.ok then why = r.why break end
		fired = fired + 1
		log[#log + 1] = ("%s%s %d%% %s%s"):format(m.name, best[1] and " at " .. place(best[1].enemy.gridNo) or "", r.chance, squad.shotSays(r),
			r.message and " | " .. r.message:gsub("\n", " / ") or "")
		if ja2.state().messageBox or not battle.tactical().inCombat then why = "stopped" break end
	end
	return fired, why
end

-- Everybody who can shoots, in squad order (or opts.who, a list of names); options as in squad.shoot.
-- Returns the log lines.
function squad.volley(opts)
	opts = opts or {}
	local log, who = {}, opts.who
	if not who then
		who = {}
		for _, m in ipairs(battle.mercs()) do who[#who + 1] = m.name end
	end
	for _, name in ipairs(who) do
		local t = battle.tactical()
		if not t.inCombat or not t.ourTurn or ja2.state().messageBox then break end
		local fired, why = squad.shoot(name, { min = opts.min, aim = opts.aim, shots = opts.shots, keep = opts.keep, log = log })
		if fired == 0 or why ~= "shots" then log[#log + 1] = name .. ": " .. why end
	end
	return log
end

-- Order several mercs in turn: moves = { { "Fox", x, y, stance = "crouch", gait = "run" }, ... };
-- max and within are passed on to orders.move too. Stops as soon as an
-- enemy comes into view, a box comes up or a fight begins, so the rest can be ordered anew. Returns the log lines.
-- Outside a fight this is how a squad creeps forward: the leader first, crouched, the others to tiles behind him.
function squad.move(moves)
	local log = {}
	local fighting = battle.tactical().inCombat
	for _, o in ipairs(moves) do
		local r = orders.move(o[1], squad.at(o[2], o[3]), { stance = o.stance, gait = o.gait, max = o.max, within = o.within })
		log[#log + 1] = ("%s %s at %s ap%d%s"):format(o[1], r.why, place(r.at), r.ap, r.message and " | " .. r.message:gsub("\n", " / ") or "")
		if o.after and battle.merc(o[1]).gridNo == r.at then
			local s = ja2.state()
			if not s.messageBox and (not s.tactical.inCombat or s.tactical.ourTurn) then
				orders.move(o[1], r.at, { stance = o.after })
			end
		end
		if r.why == "enemy_seen" or r.why == "combat" or r.why == "message_box" or r.why == "interrupted" then
			log[#log + 1] = "stopped: " .. r.why
			break
		end
		if not fighting and battle.tactical().inCombat then
			log[#log + 1] = "stopped: combat"
			break
		end
	end
	return log
end

-- Put mercs in a stance where they are: squad.stance("prone") for all of them, or squad.stance("crouch", {"Fox"}).
-- Returns the log lines, one for each merc who did not get there, and whether all of them did.
function squad.stance(stance, who)
	local log = {}
	for _, m in ipairs(who or battle.mercs()) do
		local merc = type(m) == "table" and m or battle.merc(m)
		if merc.life >= DYING and STANCE[merc.stance] ~= stance then
			local r = orders.move(merc.name, merc.gridNo, { stance = stance })
			if not r.ok then log[#log + 1] = merc.name .. " " .. r.why end
			if r.why == "enemy_seen" or r.why == "message_box" then break end
		end
	end
	return log, #log == 0
end

local function contact() return battle.tactical().inCombat or #battle.enemies() > 0 or ja2.state().messageBox end

-- The life of everybody here, and who has less of it than in such a list: "Fox 80->62".
local function lives()
	local list = {}
	for _, m in ipairs(battle.mercs()) do list[m.name] = m.life end
	return list
end
local function hurt(before)
	local list, now = {}, lives()
	for name, life in pairs(before) do
		if (now[name] or 0) < life then list[#list + 1] = ("%s %d->%d"):format(name, life, now[name] or 0) end
	end
	table.sort(list)
	return #list > 0 and table.concat(list, ", ") or nil
end

-- Outside a fight: stop those of @a names who are still walking (Escape, one after the other).
function squad.halt(names)
	for _, name in ipairs(names) do
		local m = battle.merc(name)
		if contact() then return end
		if m and m.life >= DYING and m.finalDestination ~= m.gridNo and battle.select(name) then
			ja2.key("escape")
			ja2.wait(100)
		end
	end
end

-- Outside a fight: walk several mercs at the same time, moves = { { "Fox", x, y, gait = "walk" }, ... }. A tile that is
-- taken or out of reach is changed for a free one beside it. Everybody goes on until all have arrived, nobody moves any
-- more, there is contact (an enemy in sight, a fight or a box), or somebody loses life: then all of them stop where they
-- are, for where one stepped on a mine there are more. opts.secs = the longest wait (90); opts.exact = true: nobody is
-- sent to another tile than his own.
-- Returns the reason (arrived, stopped, contact, hurt, time), a list of { name, at, there }, and who was hurt.
local BESIDE = { { 0, 0 }, { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 }, { 1, 1 }, { -1, -1 }, { 1, -1 }, { -1, 1 }, { 2, 0 }, { 0, 2 },
	{ -2, 0 }, { 0, -2 } }
function squad.march(moves, opts)
	opts = opts or {}
	if battle.tactical().inCombat then error("squad.march: only outside a fight, see squad.move", 2) end
	local goal, taken, names, before = {}, {}, {}, lives()
	for _, o in ipairs(moves) do names[#names + 1] = o[1] end
	local function where()
		local list, all, mark = {}, true, ""
		for _, o in ipairs(moves) do
			local m = battle.merc(o[1])
			local there = m ~= nil and m.gridNo == goal[o[1]]
			list[#list + 1] = { name = o[1], at = m and m.gridNo, there = there }
			all, mark = all and there, mark .. tostring(m and m.gridNo) .. ","
		end
		return list, all, mark
	end
	local function trouble()
		local who = hurt(before)
		if who then squad.halt(names) end
		if who or contact() then return who and "hurt" or "contact", (where()), who end
	end
	for _, o in ipairs(moves) do
		for i, d in ipairs(BESIDE) do
			if opts.exact and i > 1 then break end
			local why, list, who = trouble()
			if why then return why, list, who end
			local grid = squad.at(o[2] + d[1], o[3] + d[2])
			if not taken[grid] then
				-- He is only sent off here: the others set off while he walks.
				local r = orders.move(o[1], grid, { stance = o.stance, gait = o.gait, timeout = 200 })
				if r.ok or r.why == "timeout" or r.why == "enemy_seen" or r.why == "combat" then
					goal[o[1]], taken[grid] = grid, true
					break
				end
				if r.why ~= "no_path" and r.why ~= "no_move" and r.why ~= "occupied" and r.why ~= "off_screen" then break end
			end
		end
	end
	local last, still = "", 0
	for _ = 1, (opts.secs or 90) * 2 do
		local why, at, who = trouble()
		if why then return why, at, who end
		local list, all, mark = where()
		if all then return "arrived", list end
		still = mark == last and still + 1 or 0
		last = mark
		if still >= 8 then return "stopped", list end
		ja2.wait(500)
	end
	return "time", (where())
end

-- Outside a fight, over ground that may be mined: one merc goes ahead, a tile at a time, in a line to x, y (round what is
-- in the way), and the tiles he has stood on are kept. With a metal detector on him the game puts a blue flag on a mine on
-- one of the tiles around him; without one he may notice it, and the game asks in a box whether to put the flag. The
-- detector finds only one mine at a time, so after each new flag he steps back and comes again until there is no other.
-- He never goes to a tile with a flag. The others then come after him with squad.follow.
-- He does not go into water (a merc who swims until his energy is gone drowns) unless opts.water is set or he is in it
-- already.
-- opts.trail = the list to add to (from an earlier call), opts.steps = the most tiles (12), opts.energy = the least
-- energy he goes on with (20).
-- Returns the reason and the trail: arrived, steps (call it again), hurt, contact, tired (let him rest), blocked (at a
-- wall, at water or at flags: give him a place to go to that leads round it).
function squad.lead(name, x, y, opts)
	opts = opts or {}
	if battle.tactical().inCombat then error("squad.lead: only outside a fight", 2) end
	local trail, before = opts.trail or {}, lives()
	local goal, been = squad.at(x, y), {}
	local function sign(v) return v > 0 and 1 or v < 0 and -1 or 0 end
	if #trail == 0 then trail[1] = battle.merc(name).gridNo end
	for _, grid in ipairs(trail) do been[grid] = true end
	-- The flags on the tiles around him that he has not counted yet.
	local flagged = {}
	local function newFlags()
		local ground, n = ja2.ground{ grid = battle.merc(name).gridNo, radius = 1 }, 0
		for r, row in ipairs(ground.rows) do
			for c = 1, #row do
				local grid = squad.at(ground.x + c - 1, ground.y + r - 1)
				if row:sub(c, c) == "x" and not flagged[grid] then
					flagged[grid], n = true, n + 1
				end
			end
		end
		return n
	end
	newFlags()
	-- After a new flag: back to the tile he came from and here again, which makes the detector look once more.
	local function again(back, here)
		for _ = 1, 8 do
			if newFlags() == 0 then return end
			orders.move(name, back, { timeout = 5000 })
			orders.move(name, here, { timeout = 5000 })
			if hurt(before) or contact() or battle.merc(name).gridNo ~= here then return end
		end
	end
	for _ = 1, opts.steps or 12 do
		local from = battle.merc(name).gridNo
		if from == goal then return "arrived", trail end
		if battle.merc(name).energy < (opts.energy or 20) then return "tired", trail end
		local cx, cy = xy(from)
		local dx, dy = sign(x - cx), sign(y - cy)
		local ground = ja2.ground{ grid = from, radius = 1 }
		local function tile(at)
			local tx, ty = xy(at)
			local row = ground.rows[ty - ground.y + 1] or ""
			return row:sub(tx - ground.x + 1, tx - ground.x + 1)
		end
		local function wet(at) return tile(at) == "~" or tile(at) == "%" end
		local dry = not opts.water and not wet(from)
		local ways = dx == 0 and { { 0, dy }, { 1, dy }, { -1, dy }, { 1, 0 }, { -1, 0 } }
			or dy == 0 and { { dx, 0 }, { dx, 1 }, { dx, -1 }, { 0, 1 }, { 0, -1 } }
			or { { dx, dy }, { dx, 0 }, { 0, dy }, { dx, -dy }, { -dx, dy } }
		local moved = false
		for _, d in ipairs(ways) do
			local grid = squad.at(cx + d[1], cy + d[2])
			-- Never where he has been, or he would go round in a circle at a wall.
			-- The game's own path goes round a flag, but not when the flag is where it ends, as it is for a single step.
			if not been[grid] and tile(grid) ~= "x" and not (dry and wet(grid)) then
				local r = orders.move(name, grid, { timeout = 5000 })
				local at = (battle.merc(name) or {}).gridNo
				if at and at ~= from and at ~= trail[#trail] then trail[#trail + 1] = at end
				if hurt(before) then return "hurt", trail, hurt(before) end
				if contact() then return "contact", trail, r.message end
				if at ~= from then
					been[at], moved = true, true
					again(from, at)
					if hurt(before) then return "hurt", trail, hurt(before) end
					break
				end
			end
		end
		if not moved then return "blocked", trail end
	end
	return battle.merc(name).gridNo == goal and "arrived" or "steps", trail
end

-- The others come after the one who went ahead, in his footsteps: @a names in a file along @a trail, the first of them
-- opts.gap tiles (3) behind its end and each of the others as much behind the one before him. Who is farthest along the
-- trail or nearest to it goes first. They go one tile at a time: on a longer hop the game's own path cuts the corners of
-- the trail, or leaves it for ground that is easier to walk on, over tiles that nobody has looked at. One who
-- stands more than opts.near tiles (2) from the trail would cross ground that nobody has looked at: then nobody goes,
-- and it returns "off_trail", the places and the name. One who is in another's way does not end it: they try again as
-- long as anybody gets on. Returns what squad.march does otherwise.
function squad.follow(names, trail, opts)
	local gap = opts and opts.gap or 3
	if #trail == 0 then error("squad.follow: the trail is empty", 2) end
	-- Where each stands: k = the nearest tile of the trail, off = how far he is from it.
	local function file()
		local list, mark = {}, ""
		for i, name in ipairs(names) do
			local m = battle.merc(name)
			if not m then error("squad.follow: no merc " .. name .. " here", 3) end
			local mx, my = xy(m.gridNo)
			local e = { name = name, i = i }
			for k, grid in ipairs(trail) do
				local x, y = xy(grid)
				local d = math.max(math.abs(x - mx), math.abs(y - my))
				if not e.off or d <= e.off then e.off, e.k = d, k end
			end
			list[i], mark = e, mark .. m.gridNo .. ","
		end
		table.sort(list, function(a, b)
			if a.k ~= b.k then return a.k > b.k end
			if a.off ~= b.off then return a.off < b.off end
			return a.i < b.i
		end)
		return list, mark
	end
	local why, places, who, last = "arrived", {}, nil, nil
	for _, e in ipairs((file())) do
		if e.off > (opts and opts.near or 2) then return "off_trail", places, e.name end
	end
	while true do
		local list, mark = file()
		if why == "stopped" and mark == last then return why, places, who end
		last = mark
		local moves, ahead = {}, #trail
		for _, e in ipairs(list) do
			-- Not on the trail yet: its nearest tile comes first. Nobody comes closer to the one before him than the gap.
			local to = math.min(e.off > 0 and e.k or e.k + 1, ahead - gap)
			if to >= 1 and (to > e.k or e.off > 0) then
				local x, y = xy(trail[to])
				moves[#moves + 1] = { e.name, x, y, stance = opts and opts.stance, gait = opts and opts.gait }
				ahead = to
			else
				ahead = math.min(ahead - gap, e.k)
			end
		end
		if #moves == 0 then return "arrived", places end
		why, places, who = squad.march(moves, { exact = true, secs = 20 })
		if why ~= "arrived" and why ~= "stopped" then return why, places, who end
	end
end

-- Outside a fight: let the clock run until @a hour:@a minute of today or tomorrow, whichever comes first. Returns
-- "time", or "contact" as soon as an enemy is in sight, a fight begins or a box comes up. An hour of the clock takes
-- long in a sector, so a script with a time limit asks for it in pieces.
function squad.waitUntil(hour, minute)
	local function now()
		local t = ja2.state().time
		return t.hour * 60 + t.minute
	end
	local left, before = (hour * 60 + (minute or 0) - now()) % 1440, now()
	while left > 0 do
		if contact() then return "contact" end
		ja2.wait(left > 3 and 10000 or 1000)
		local t = now()
		left, before = left - (t - before) % 1440, t
	end
	return contact() and "contact" or "time"
end

-- The squads that stand in this sector, as the numbers on their tabs.
local function squadsHere()
	local list, seen = {}, {}
	for _, m in ipairs(battle.mercs()) do
		local n = tonumber(tostring(m.assignmentName):match("^Squad (%d+)$"))
		if n and not seen[n] then
			seen[n], list[#list + 1] = true, n
		end
	end
	table.sort(list)
	return list
end

-- Bring up squad @a n and open its menu for leaving by the edge @a side. Returns the menu, or nil and why not.
local function exitMenu(n, side)
	local view = ja2.tactical.pointer().viewport
	local spot = ({
		north = { x = view.w // 2, y = 0 },
		south = { x = view.w // 2, y = view.h - 1 },
		west = { x = 0, y = view.h // 2 },
		east = { x = view.w - 1, y = view.h // 2 },
	})[side]
	local why, message = "nobody_ready", nil
	-- The arrow shows only where the map ends, and only for a selected merc who is close to it: try each of them.
	for _, m in ipairs(battle.mercs()) do
		if m.assignmentName == "Squad " .. n and m.life >= DYING and battle.select(m.name) then
			ja2.hover{ x = view.w // 2, y = view.h // 2 }
			ja2.camera{ grid = m.gridNo, instant = true }
			ja2.wait(300)
			ja2.hover(spot)
			ja2.wait(1500) -- the view scrolls on to the end of the map
			local c = ja2.cursor()
			if c.shape == "exit" then
				for _ = 1, 2 do
					ja2.click(spot)
					ja2.wait(1000)
					local p = ja2.popup()
					if p.exit then return p.exit end
				end
			end
			why, message = "no_exit", c.why
		end
	end
	return nil, why, message
end

-- Bring up squad @a n and open the menu of the way out on tile @a x, @a y (a hatch, stairs). Returns the menu, or nil and
-- why not.
local function tileMenu(n, x, y)
	local why, message = "nobody_ready", nil
	for _, m in ipairs(battle.mercs()) do
		if m.assignmentName == "Squad " .. n and m.life >= DYING and battle.select(m.name) then
			ja2.camera{ grid = squad.at(x, y), instant = true }
			ja2.wait(300)
			local px, py = ja2.gridPos(squad.at(x, y))
			ja2.hover{ x = px, y = py }
			ja2.wait(800)
			local c = ja2.cursor()
			if c.shape == "exit" then
				ja2.click{ x = px, y = py }
				ja2.wait(1500)
				local p = ja2.popup()
				if p.exit then return p.exit end
			end
			why, message = "no_exit", c.why
		end
	end
	return nil, why, message
end

-- All squads of @a opts.squads (every squad here) go through the menu that open(n) brings up, or nobody does.
local function goThrough(open, opts)
	local s = ja2.state()
	if s.screen ~= "GAME_SCREEN" then return { ok = false, why = "wrong_screen" } end
	if s.messageBox then return { ok = false, why = "message_box", message = s.messageBoxText } end
	local fight = opts and opts.fight or false
	if s.tactical.inCombat and not (fight and s.tactical.ourTurn) then return { ok = false, why = "combat" } end
	local list, out = opts and opts.squads or squadsHere(), nil
	if #list == 0 then return { ok = false, why = "nobody_ready" } end
	-- First only ask, for all of them, then go.
	for _, go in ipairs{ false, true } do
		for _, n in ipairs(list) do
			local menu, why, message = open(n)
			if not menu then return { ok = false, why = why, squad = n, message = message } end
			if menu.allOff then
				ja2.popupOp("exit", { action = "cancel" })
				ja2.waitIdle()
				return { ok = false, why = "not_all", squad = n, to = menu.to, message = menu.allWhy }
			end
			out = { ok = true, why = "left", to = menu.to, minutes = menu.minutes }
			if go then
				ja2.popupOp("exit", { action = "all" })
				ja2.step(2)
				ja2.popupOp("exit", { action = "go" })
				ja2.wait(3000)
				ja2.waitIdle()
			else
				ja2.popupOp("exit", { action = "cancel" })
				ja2.waitIdle()
			end
			local stopped = ja2.state().messageBox or (not fight and contact())
			if stopped and not (go and n == list[#list]) then
				return { ok = false, why = ja2.state().messageBox and "message_box" or "contact", squad = n,
					message = ja2.state().messageBoxText }
			end
		end
	end
	return out
end

-- Outside a fight: every squad here leaves the sector by the edge @a side ("north", "east", "south" or "west"). They
-- must stand at that edge already (squad.march). Nobody goes unless everybody can: a squad that is split over two
-- sectors is hard to bring together again, above all when one of them is hostile. opts.squads = the numbers of the
-- squads that go, when others are to stay behind. opts.fight = true: leave in the middle of a fight too, in our turn.
-- Returns { ok, why, to, minutes, squad }: left, nobody_ready, no_exit (the edge gives no way out from there),
-- not_all (somebody of squad number `squad` is too far from the edge), combat, message_box or wrong_screen.
function squad.leave(side, opts)
	if not ({ north = true, east = true, south = true, west = true })[side] then
		error("squad.leave: north, east, south or west", 2)
	end
	return goThrough(function(n) return exitMenu(n, side) end, opts)
end

-- Outside a fight: every squad here takes the way out on tile @a x, @a y, such as a hatch or stairs. They must stand
-- beside it already (squad.march). The options and what it returns are those of squad.leave; no_exit = that tile leads
-- nowhere.
function squad.through(x, y, opts)
	if type(x) ~= "number" or type(y) ~= "number" then error("squad.through: x, y", 2) end
	return goThrough(function(n) return tileMenu(n, x, y) end, opts)
end

-- Shoot at the enemy on tile @a grid with one merc after the other (opts.who, a list of names; all of them), one shot
-- each per round, until he is gone from there or nobody has a shot of opts.min percent (35) left. opts.aim = levels (0).
-- Returns the log lines and why it ended: gone, no_shot, stopped.
function squad.finish(grid, opts)
	opts = opts or {}
	local log, names = {}, opts.who
	if not names then
		names = {}
		for _, m in ipairs(battle.mercs()) do names[#names + 1] = m.name end
	end
	local fired
	repeat
		fired = false
		for _, name in ipairs(names) do
			local t = battle.tactical()
			if not t.inCombat or not t.ourTurn or ja2.state().messageBox then return log, "stopped" end
			local enemy = battle.byGrid(grid)
			if not enemy then return log, "gone" end
			local r = orders.aimedShot(name, enemy, { aim = opts.aim or 0, min = opts.min or 35 })
			log[#log + 1] = ("%s %s%s"):format(name, r.ok and squad.shotSays(r) or r.why, r.chance and " " .. r.chance .. "%" or "")
			fired = fired or r.ok
		end
	until not fired
	return log, battle.byGrid(grid) and "no_shot" or "gone"
end

-- Lie in wait: end turns while nobody is in sight, and once the fight has lapsed let real time run, until an enemy
-- shows. opts: turns (most turns, 5), seconds (of real time, 20). Returns seen, quiet, turns, or what ended the turn.
function squad.ambush(opts)
	opts = opts or {}
	for _ = 1, opts.turns or 5 do
		if #battle.enemies() > 0 then return "seen" end
		if battle.tactical().inCombat then
			local r, why = battle.endTurn()
			if not r then return "not_ended: " .. why end
			if r.reason ~= "your_turn" and r.reason ~= "combat_over" then return r.reason end
		else
			for _ = 1, opts.seconds or 20 do
				ja2.wait(1000)
				if battle.tactical().inCombat then break end
			end
			if not battle.tactical().inCombat then return "quiet" end
		end
	end
	return #battle.enemies() > 0 and "seen" or "turns"
end

-- Wait in cover and shoot whoever comes in sight, turn after turn, for up to opts.secs seconds (45). The merc with
-- the best odds shoots first; an enemy who is already down and dying is left alone. opts.who lists the shooters
-- (default: everybody), opts.min (50) and opts.aim (1) are as in squad.shoot, opts.shots (2) is per merc and turn.
-- Returns the reason it stopped and a list of what happened:
--     no_shot      an enemy is in sight and nobody has a shot of at least opts.min: move, or squad.pass()
--     hurt         somebody lost life since the hunt began (with opts.bleed: fell below opts.floor, 20)
--     quiet        a stretch of real time went by with nobody in sight (opts.quiet of 12 seconds each, 3)
--     time         the time is over
--     anything else is battle.endTurn's own reason
function squad.hunt(opts)
	opts = opts or {}
	local min, log, start, life, who, calm = opts.min or 50, {}, os.time(), {}, opts.who, 0
	if not who then who = {} end
	for _, m in ipairs(battle.mercs()) do
		life[m.name] = m.life
		if not opts.who then who[#who + 1] = m.name end
	end
	local function harmed()
		for _, m in ipairs(battle.mercs()) do
			local less = m.life < (life[m.name] or m.life)
			if less and (not opts.bleed or m.life < (opts.floor or 20)) then return m.name .. " " .. life[m.name] .. "->" .. m.life end
		end
	end
	local function live()
		for _, e in ipairs(battle.enemies()) do
			if battle.condition(e) ~= "DYING" and not e.tank then return true end
		end
		return false
	end
	while os.time() - start < (opts.secs or 45) do
		local text = harmed()
		if text then
			log[#log + 1] = text
			return "hurt", log
		end
		local fired, spent = 0, {}
		while live() do
			local best
			for _, name in ipairs(who) do
				if not spent[name] then
					local list, shot = squad.odds(name, opts.aim or 1)
					if shot then
						fired = fired + 1
						log[#log + 1] = name .. " shot"
					end
					for _, o in ipairs(list) do
						if battle.condition(o.enemy) ~= "DYING" and o.chance >= min and (not best or o.chance > best.chance) then
							best = { name = name, chance = o.chance }
						end
					end
				end
			end
			if not best then break end
			spent[best.name] = true
			fired = fired + squad.shoot(best.name, { min = min, aim = opts.aim or 1, shots = opts.shots or 2, log = log })
		end
		if fired == 0 and live() then return "no_shot", log end
		if battle.tactical().inCombat then
			local r, why = battle.endTurn()
			if not r then return "not_ended: " .. why, log end
			log[#log + 1] = "-- " .. r.reason
			if r.reason ~= "your_turn" and r.reason ~= "combat_over" and r.reason ~= "interrupt" then return r.reason, log end
		else
			for _ = 1, 12 do
				ja2.wait(1000)
				if battle.tactical().inCombat or live() then break end
			end
			if not battle.tactical().inCombat and not live() then
				calm = calm + 1
				if calm >= (opts.quiet or 3) then return "quiet", log end
			end
		end
	end
	return "time", log
end

-- End the turn without a shot: battle.endTurn's reason and changes, and squad.look(), as one text.
function squad.pass()
	if not battle.tactical().inCombat then return squad.look() end
	local r, why = battle.endTurn()
	if not r then return "not ended: " .. why end
	return r.reason .. (r.text and " " .. r.text or "") .. "\n" .. changes.describe(r.changes) .. "\n" .. squad.look()
end

-- Who needs somebody now: down, below @a floor life, or (without a floor) bleeding.
local function hurt(floor)
	for _, m in ipairs(battle.mercs()) do
		if m.life > 0 and m.life < DYING then return m.name .. " is down" end
		if m.life > 0 and floor and m.life < floor then return m.name .. " has " .. m.life .. " life left" end
		if m.life > 0 and not floor and m.bleeding > 0 then return m.name .. " bleeds" end
	end
	return nil
end

-- Hold the position: volley, end the turn, again, until something needs a decision. opts: turns (most turns, 5), and
-- those of squad.volley; floor = life: goes on with somebody bleeding, as long as all have that much left.
-- Returns { reason, text, log }:
--     combat_over  interrupt (the volley of the interrupt is already fired)  message_box  screen
--     hurt         somebody bleeds or is down: see `text`
--     quiet        a whole turn went by with nobody in sight and no shot at us
--     turns        the turns are over
function squad.hold(opts)
	opts = opts or {}
	local log = {}
	local function done(reason, text) return { reason = reason, text = text, log = log } end
	for turn = 1, opts.turns or 5 do
		local t = battle.tactical()
		if not t.inCombat then return done("combat_over") end
		if #battle.enemies() > 0 then
			for _, line in ipairs(squad.volley(opts)) do log[#log + 1] = line end
		end
		if ja2.state().messageBox then return done("message_box", ja2.state().messageBoxText) end
		if not battle.tactical().inCombat then return done("combat_over") end
		local before = #battle.enemies()
		local r, why = battle.endTurn()
		if not r then return done("not_ended", why) end
		log[#log + 1] = ("-- turn %d: %s %s"):format(turn, r.reason, (changes.describe(r.changes):gsub("\n", " / ")))
		if r.reason == "message_box" or r.reason == "screen" or r.reason == "combat_over" or r.reason == "enemy_turn" then
			return done(r.reason, r.text)
		end
		local who = hurt(opts.floor)
		if who then return done("hurt", who) end
		if r.reason == "your_turn" and before == 0 and #battle.enemies() == 0 and #r.changes == 0 then return done("quiet") end
	end
	return done("turns")
end

return squad
