-- Reusable steps for the tactical battle e2e track (docs/plan/e2e-tactical-battles.md).
-- A scenario stages a fight with ja2.debug("battle", spec), then drives and reads it
-- back through the native tactical HUD (ja2.viewModel("tactical")) and ja2.state().
-- Load with: local battle = require("lib.battle")

local changes = require("lib.changes")

local battle = {}

-- Set by battle.usePlayerView: read the enemies from ja2.playerView() only.
local player_view = false

local WORLD_COLS = 160

local function tile_distance(a, b)
	local ax, ay = a % WORLD_COLS, math.floor(a / WORLD_COLS)
	local bx, by = b % WORLD_COLS, math.floor(b / WORLD_COLS)
	return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end
battle.distance = tile_distance

-- Wait until the game is idle or somebody's talk panel is up: the game never gets idle under one, because it waits
-- for the player to close it. Returns "talk" for a panel.
local function rest(timeout)
	local left = timeout or 120000
	while true do
		if ja2.popup().kind == "talk" then return "talk" end
		local slice = math.min(left, 1000)
		local idle, err = pcall(ja2.waitIdle, slice)
		if ja2.popup().kind == "talk" then return "talk" end
		if idle or ja2.state().messageBox then return nil end
		left = left - slice
		if left <= 0 then error(err, 0) end
	end
end

-- Listen to somebody who talks to the player (in a fight Joe or the queen may, before they attack) until they are
-- silent for a second, then close the panel. Returns the name and the last line, or nothing without a panel.
function battle.hearOut()
	local popup = ja2.popup()
	if popup.kind ~= "talk" then return nil end
	local name, line, quiet = popup.talk.name, popup.talk.line, 0
	for _ = 1, 300 do
		ja2.wait(200)
		popup = ja2.popup()
		if popup.kind ~= "talk" then return name, line end
		if popup.talk.line ~= "" then line = popup.talk.line end
		quiet = popup.talk.speaking and 0 or quiet + 1
		if quiet >= 5 then break end
	end
	-- They can start on another line just as the panel is told to close: then it stays.
	for _ = 1, 10 do
		popup = ja2.popup()
		if popup.kind ~= "talk" then break end
		if popup.talk.line ~= "" then line = popup.talk.line end
		ja2.popupOp("talk", { action = "done" })
		ja2.wait(800)
	end
	return name, line
end

-- Wait the game out, answering a modal box if one comes up. In combat the enemy can
-- offer to let the player surrender, and at the start of a turn a wounded merc with a
-- medkit is asked whether to apply first aid; decline both and fight on. Anything else
-- gets its OK (or YES). Somebody who talks is heard out.
function battle.settle(timeout)
	for _ = 1, 20 do
		if rest(timeout) ~= "talk" then break end
		battle.hearOut()
	end
	while ja2.state().messageBox do
		if ja2.exists{ text = "NO", exact = true } then
			ja2.click{ text = "NO", exact = true }
		elseif ja2.exists{ text = "OK", exact = true } then
			ja2.click{ text = "OK", exact = true }
		elseif ja2.exists{ text = "YES", exact = true } then
			ja2.click{ text = "YES", exact = true }
		else
			break -- no button we know; leave it (the caller will fail on the next wait)
		end
		if rest(timeout) == "talk" then battle.hearOut() end
	end
end

-- After a shot is ordered the attack-busy count can clear while the bullet is still in the
-- air, so wait the flight out before reading the result back.
function battle.waitShot(timeout)
	battle.settle(timeout or 120000)
	ja2.step(30)
	battle.settle(timeout or 120000)
end

-- As battle.waitShot, and reads the numbers that float up over whoever loses life meanwhile, which is all a player
-- sees of a hit on somebody who falls out of sight with it. Returns the points as a list, in the order they came up.
function battle.watchShot(timeout)
	local lost, showing, quiet = {}, {}, 0
	for _ = 1, math.ceil((timeout or 120000) / 100) do
		local now = {}
		for _, o in ipairs(ja2.viewModel("tactical").overlays) do
			local points = tonumber((tostring(o.dmg or ""):match("%d+")))
			if points then
				local key = tostring(o.name) .. ":" .. points
				now[key] = true
				if not showing[key] then lost[#lost + 1] = points end
			end
		end
		showing = now
		quiet = ja2.state().tactical.attackBusy == 0 and next(now) == nil and quiet + 1 or 0
		-- The bullet flies on for a moment after the count has cleared.
		if quiet >= 15 then break end
		ja2.wait(100)
	end
	battle.settle(timeout or 120000)
	return lost
end

-- Stage the fight. @a spec is what ja2.debug("battle") takes; returns the
-- tactical state (inCombat, enemies, turn) right after combat starts.
function battle.stage(spec)
	ja2.debug("battle", spec)
	ja2.step(2) -- let the game see the staged fight before waiting for it to settle
	battle.settle()
	return ja2.state().tactical
end

function battle.tactical() return ja2.state().tactical end

-- The battle report (issue #59, docs/plan/ai-evaluation.md): the battle in progress or the
-- last one that finished, as data - outcome, losses inflicted vs taken, the times (contact,
-- first casualty, first break, disengage) and the objective. nil until a battle has started.
function battle.report()
	return ja2.battleReport()
end

-- Make every helper here see only the enemies the player sees (issue #458). A playtest turns this on
-- first; a test that checks the game itself leaves it off and reads the full list. With it on,
-- battle.enemies(), byGrid, inSight and nearest hold the enemies in sight now, as ja2.playerView()
-- gives them: `health` is the word the HUD shows, and there is no `life`, `ap` or `los`.
-- battle.remembered() has the places where enemies were last seen or heard.
function battle.usePlayerView(on)
	player_view = on ~= false
end

-- Where the player remembers an enemy he does not see now: { gridNo, level, how, turnsAgo, ... }.
function battle.remembered() return ja2.playerView().remembered end

-- The enemies still standing in the sector, in state order (in player view: those in sight).
function battle.enemies()
	if player_view then return ja2.playerView().inSight end
	local out = {}
	for _, e in ipairs(ja2.state().tactical.enemies or {}) do
		if not e.dead then out[#out + 1] = e end
	end
	return out
end

-- The player's militia still standing in the sector, in state order.
function battle.militia()
	local out = {}
	for _, m in ipairs(ja2.state().tactical.militia or {}) do
		if not m.dead then out[#out + 1] = m end
	end
	return out
end

-- The living militia standing on @a grid, or nil.
function battle.militiaByGrid(grid)
	for _, m in ipairs(battle.militia()) do
		if m.gridNo == grid then return m end
	end
	return nil
end

-- The living enemy standing on @a grid, or nil.
function battle.byGrid(grid)
	for _, e in ipairs(battle.enemies()) do
		if e.gridNo == grid then return e end
	end
	return nil
end

-- The living enemies the team currently has an unobstructed line of sight to.
function battle.inSight()
	if player_view then return battle.enemies() end
	local out = {}
	for _, e in ipairs(battle.enemies()) do
		if e.los then out[#out + 1] = e end
	end
	return out
end

-- The player's mercs in the sector.
function battle.mercs()
	local out = {}
	for _, m in ipairs(ja2.state().mercs) do
		if m.inSector then out[#out + 1] = m end
	end
	return out
end

-- The state of the merc named @a name, or battle.mercs()[@a name] when it is a number.
function battle.merc(name)
	local list = battle.mercs()
	if type(name) == "number" then return list[name] end
	for _, m in ipairs(list) do
		if m.name == name then return m end
	end
	return nil
end

-- The native squad card for merc @a i (1-based); fails if the native HUD is not running.
function battle.card(i)
	local v = ja2.viewModel("tactical")
	ja2.expect(v, "the tactical view model is available")
	ja2.expect(v.cards[i], "there is a squad card for merc " .. i)
	return v.cards[i]
end

-- The index of the merc the native HUD shows as selected, or nil.
function battle.selected()
	local v = ja2.viewModel("tactical")
	for i, c in ipairs(v.cards) do
		if c.sel then return i end
	end
	return nil
end

-- The place of the card of the merc called @a name, showing his squad's tab first when another
-- squad is on the bar; nil when he is in no squad here.
local function card_of(name)
	local function here()
		for i, c in ipairs(ja2.viewModel("tactical").cards) do
			if c.name == name then return i end
		end
	end
	local found = here()
	if found then return found end
	for _, m in ipairs(battle.mercs()) do
		local squad = m.name == name and tostring(m.assignmentName):match("^Squad (%d+)$")
		local tab = squad and ("tac.squadtab[%s]"):format(squad)
		if tab and ja2.exists{ id = tab } then
			ja2.click{ id = tab }
			battle.settle()
			return here()
		end
	end
	return nil
end

-- Select merc @a i through the native squad bar; returns true if the HUD shows him selected.
-- @a i is the place of his card on the bar, or his name, which is looked for in every squad here.
function battle.select(i)
	if type(i) == "string" then
		i = card_of(i)
		if not i then return false end
	end
	local card = battle.card(i)
	if not card or card.dead or card.done then return false end
	ja2.click{ id = ("tac.squad[%d]"):format(i - 1) }
	battle.settle()
	return battle.selected() == i
end

-- The index among battle.enemies() of the enemy nearest to merc @a i, preferring one the
-- team can actually see (so a turn is not spent firing at a tile with nobody in sight).
function battle.nearest(i)
	local merc = battle.mercs()[i]
	ja2.expect(merc, "there is a merc " .. i)
	local best, bestD = nil, math.huge
	local fallback, fallbackD = nil, math.huge
	for e, enemy in ipairs(battle.enemies()) do
		local d = tile_distance(merc.gridNo, enemy.gridNo)
		if (enemy.los or player_view) and d < bestD then best, bestD = e, d end
		if d < fallbackD then fallback, fallbackD = e, d end
	end
	return best or fallback
end

-- How hurt an enemy is, as far as this script may know: life points, or in player view the HUD's word.
local function condition(enemy)
	if not enemy then return nil end
	return player_view and enemy.health or enemy.life
end
battle.condition = condition

-- A shot can be split across two orders: the first turns the merc to face a target that
-- is off his facing, the second actually fires. Order it again if the first only turned.
local function fire_and_wait(grid, sel, ammo_before, before)
	for _ = 1, 2 do
		ja2.debug("fire", grid)
		ja2.step(2) -- the order is queued as an event; step it in before waiting it out
		battle.waitShot()
		local after = condition(battle.byGrid(grid))
		local ammo_now = sel and battle.card(sel) and battle.card(sel).ammo or ""
		if player_view then
			-- Not on his tile any more says nothing about whether he is dead: after is nil then.
			if after ~= before or ammo_now ~= ammo_before then
				-- `hit` stays nil then: not known.
				local hit
				if after ~= nil then hit = after ~= before end
				return { before = before, after = after, hit = hit, inSight = after ~= nil, ordered = true }
			end
		elseif after == nil or after < before or ammo_now ~= ammo_before then
			return { before = before, after = after or 0,
				hit = after == nil or after < before, ordered = true }
		end
	end
	return { before = before, after = before, hit = false, ordered = false }
end

-- Order the selected merc to shoot at enemy @a index (1-based in battle.enemies()).
-- Waits out the shot; returns { before, after, hit, ordered } for that enemy's life (in player view:
-- for the HUD's word for his health, with `inSight` = false and no `hit` when he is not to be seen there any more).
function battle.fireAt(index)
	local enemy = battle.enemies()[index]
	ja2.expect(enemy, "there is an enemy " .. index .. " to shoot at")
	local sel = battle.selected()
	local ammo = sel and battle.card(sel) and battle.card(sel).ammo or ""
	return fire_and_wait(enemy.gridNo, sel, ammo, condition(enemy))
end

-- Order the selected merc to shoot at a tile (there may be no enemy on it). Waits the shot
-- out; returns { before, after, hit, ordered } for the life of the enemy standing there.
function battle.fireAtGrid(grid)
	local enemy = battle.byGrid(grid)
	local sel = battle.selected()
	local ammo = sel and battle.card(sel) and battle.card(sel).ammo or ""
	return fire_and_wait(grid, sel, ammo, condition(enemy) or (not player_view and 0 or nil))
end

-- Click the native End Turn button and play on until the player has something to do (issue #457).
-- Returns a report { reason, changes, text }:
--
--     your_turn    the next player turn began
--     interrupt    one of ours interrupts the enemy: act, then end the turn again
--     message_box  a box waits for an answer; `text` is its question, and it is still up
--     talk         somebody talks to us and waits; `text` is who and what: battle.hearOut() closes the panel
--     combat_over  the fight ended
--     screen       the game left the tactical screen; `text` is the screen's name
--     enemy_turn   the other side still has not finished
--
-- `changes` lists what happened meanwhile (lib/changes.lua). Out of combat, or when it is not our turn, it
-- does nothing and returns false and why. A script that only wants the time to pass gives
-- { answer = true }: boxes are then answered as battle.settle() does.
function battle.endTurn(opts)
	opts = opts or {}
	local t = battle.tactical()
	if not t.inCombat then return false, "not in combat" end
	if not t.ourTurn then return false, "not our turn" end
	if ja2.state().messageBox and not opts.answer then return false, "a message box is up: " .. ja2.state().messageBoxText end
	local before = changes.snapshot()
	local wait = opts.answer and battle.settle or rest

	ja2.click{ id = "tac.endturn" }
	wait(300000)
	-- Between two sides' turns the game can be idle for a moment.
	for _ = 1, 30 do
		local s = ja2.state()
		if s.messageBox or s.screen ~= "GAME_SCREEN" or not s.tactical.inCombat or s.tactical.ourTurn then break end
		if ja2.popup().kind == "talk" then break end
		ja2.step(10)
		wait(300000)
	end

	local s = ja2.state()
	local popup = ja2.popup()
	local report = { changes = changes.diff(before) }
	if popup.kind == "talk" then
		report.reason, report.text = "talk", popup.talk.name .. ": " .. popup.talk.line
	elseif s.messageBox then
		report.reason, report.text = "message_box", s.messageBoxText
	elseif s.screen ~= "GAME_SCREEN" then
		report.reason, report.text = "screen", s.screen
	elseif not s.tactical.inCombat then
		report.reason = "combat_over"
	elseif not s.tactical.ourTurn then
		report.reason = "enemy_turn"
	else
		report.reason = s.tactical.interrupt and "interrupt" or "your_turn"
	end
	return report
end

-- One player turn: each living merc shoots the nearest enemy while he has AP, then End
-- Turn. @a cap is the most shots any one merc orders (a bound, so a shot that fails to
-- spend AP cannot loop forever). Returns how many shots were ordered, and battle.endTurn's report.
function battle.playTurn(cap)
	local shots = 0
	cap = cap or 3
	for i = 1, #battle.mercs() do
		if not battle.tactical().ourTurn then break end
		local card = battle.card(i)
		if card and not card.dead and not card.done and battle.select(i) then
			card = battle.card(i)
			local used = 0
			while used < cap and card and card.ap > 0 and #battle.enemies() > 0 and battle.tactical().ourTurn do
				local target = battle.nearest(i)
				if not target then break end
				local r = battle.fireAt(target)
				if not r.ordered then break end
				used = used + 1
				shots = shots + 1
				card = battle.card(i)
			end
		end
	end
	local report = battle.endTurn{ answer = true }
	return shots, report or nil
end

return battle
