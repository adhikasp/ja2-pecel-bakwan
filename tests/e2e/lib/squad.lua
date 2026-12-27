-- A whole squad in a fight, for playing on: one look at everybody, the odds on what is in sight, a turn of
-- shooting, and turns in a row until something needs a decision. Built on lib/battle.lua and lib/orders.lua,
-- and like them it uses the mouse and the keys only. Turn battle.usePlayerView() on first.
-- Load with: local squad = require("lib.squad")

local battle = require("lib.battle")
local changes = require("lib.changes")
local orders = require("lib.orders")

local squad = {}

local WORLD_COLS = 160
local STANCE = { [6] = "stand", [3] = "crouch", [1] = "prone" }
local DYING = 15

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
	local mercs = battle.mercs()
	-- Only the squad on the bar has cards, so the ammo of the others is not shown.
	local cards = {}
	for _, c in ipairs(ja2.viewModel("tactical").cards) do cards[c.name] = c end
	for i, m in ipairs(mercs) do
		local card = cards[m.name] or { ammo = "" }
		out[#out + 1] = ("%d %-8s %d/%d e%d ap%d %s %s %s%s%s"):format(i, m.name, m.life, m.lifeMax, m.energy, m.ap,
			STANCE[m.stance] or "?", place(m.gridNo), tostring(card.ammo), m.bleeding > 0 and " BLEEDS " .. m.bleeding or "",
			m.life < DYING and " DOWN" or "")
	end
	for _, e in ipairs(battle.enemies()) do
		local near, d = nil, math.huge
		for _, m in ipairs(mercs) do
			local far = battle.distance(m.gridNo, e.gridNo)
			if far < d then near, d = m.name, far end
		end
		out[#out + 1] = ("SEEN %s%s %s, %s, %.0f from %s"):format(place(e.gridNo), e.level > 0 and " ROOF" or "",
			STANCE[e.stance] or tostring(e.stance), tostring(battle.condition(e)), d, near or "nobody")
	end
	for _, r in ipairs(battle.remembered() or {}) do
		out[#out + 1] = ("last %s %s%s, %s turns ago"):format(tostring(r.how), place(r.gridNo), r.level > 0 and " ROOF" or "", tostring(r.turnsAgo))
	end
	return table.concat(out, "\n")
end

-- The enemies in sight with the chance merc @a who has on each at aim level @a aim, best first: { enemy, chance, ap }.
-- @a most = how many of the nearest to try (5). Nothing is fired, except at a certain hit: then the second result is
-- that shot. The third is why the last enemy tried is not on the list (orders.aimedShot's `why`).
function squad.odds(who, aim, most)
	local m = battle.merc(who)
	local list = {}
	for _, e in ipairs(battle.enemies()) do list[#list + 1] = e end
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

-- Shoot with merc @a who at the best target in sight for as long as the odds are at least @a min percent (35).
-- opts: min, aim (levels, 2), shots (most shots, 4), keep (action points to leave him, 0), most (how many of the nearest to try), log (a list for
-- the lines).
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
		log[#log + 1] = ("%s%s %d%% %s%s"):format(m.name, best[1] and " at " .. place(best[1].enemy.gridNo) or "", r.chance, r.hit and "HIT" or r.inSight and "miss" or "target gone",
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

-- Order several mercs in turn: moves = { { "Fox", x, y, stance = "crouch", gait = "run" }, ... }. Stops as soon as an
-- enemy comes into view, a box comes up or a fight begins, so the rest can be ordered anew. Returns the log lines.
function squad.move(moves)
	local log = {}
	for _, o in ipairs(moves) do
		local r = orders.move(o[1], squad.at(o[2], o[3]), { stance = o.stance, gait = o.gait })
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
	end
	return log
end

-- Put mercs in a stance where they are: squad.stance("prone") for all of them, or squad.stance("crouch", {"Fox"}).
-- Returns the log lines, one for each merc who did not get there.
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
	return log
end

-- End the turn without a shot: battle.endTurn's reason and changes, and squad.look(), as one text.
function squad.pass()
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
