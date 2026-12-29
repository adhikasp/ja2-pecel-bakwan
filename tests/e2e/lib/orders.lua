-- Orders to one merc, given the way a player gives them - with the mouse, the keys and the menus - and
-- read back as data (issue #456): move, stance, face, bandage, autoBandage, loot, talk, aimedShot, plant.
-- Load with: local orders = require("lib.orders")
--
-- Every order returns a table. `ok` says whether it did what was asked; when it did not, `why` is the reason
-- in one word and `message` what the game said about it, if it said anything. A script can go on from
-- there. Only a mistake in the script raises an error: a merc who is not here, an unknown stance.
--
-- A merc is given by his name or his place in battle.mercs(). `changes` is the list of lib/changes.lua.

local battle = require("lib.battle")
local changes = require("lib.changes")

local orders = {}

local HAND = 5 -- the main hand's slot
local LAST = 21 -- the last pocket (InventorySlots.h)

local STANCE = { stand = 6, crouch = 3, prone = 1 }

-- The merc's place in the squad and his state; an error when he is not in this sector.
local function find(who)
	for i, m in ipairs(battle.mercs()) do
		if i == who or m.name == who then return i, m end
	end
	error("orders: no merc " .. tostring(who) .. " in this sector", 3)
end

local function state(name) return battle.merc(name) end

-- Check an options table: an unknown name is a mistake in the script.
local function options(opts, known)
	opts = opts or {}
	for key in pairs(opts) do
		if not known[key] then error("orders: unknown option " .. tostring(key), 3) end
	end
	return opts
end

-- The lines the game added since @a before (from lines()), as one text, or nil.
local function lines() return { messages = ja2.messages(), feedback = ja2.feedback() } end

local function said(before)
	local out = changes.newMessages(before.messages, ja2.messages())
	for _, text in ipairs(changes.newMessages(before.feedback, ja2.feedback())) do out[#out + 1] = text end
	return #out > 0 and table.concat(out, "\n") or nil
end

-- What became of a shot: "fired", "not_fired" when no round left the gun (@a spent = one did), or "jammed". A gun that
-- jams loses that round; every later shot first tries to clear it, and fires when he manages to.
local function shotEnd(name, spent)
	if state(name) and ja2.loadout(name).jammed then return "jammed" end
	return spent and "fired" or "not_fired"
end

-- The place of his card in the squad bar, or nil.
local function cardOf(name)
	for i, c in ipairs(ja2.viewModel("tactical").cards) do
		if c.name == name then return i end
	end
	return nil
end

-- Bring up the squad he is in, by its tab: the bar shows one squad at a time, and its cards are counted within
-- that squad, not within battle.mercs(). Returns the place of his card, or nil.
local function showSquad(name)
	local card = cardOf(name)
	if card then return card end
	local n = tostring(state(name).assignmentName):match("^Squad (%d+)$")
	local tab = n and ("tac.squadtab[%s]"):format(n)
	if not tab or not ja2.exists{ id = tab } then return nil end
	ja2.click{ id = tab }
	ja2.waitIdle()
	return cardOf(name)
end

-- Make him the selected merc with nothing in the way of the mouse. Returns nil, or why he takes no orders.
local function take(i, name)
	local s = ja2.state()
	if s.messageBox then return "message_box", s.messageBoxText end
	if s.screen ~= "GAME_SCREEN" then return "wrong_screen", s.screen end
	if s.tactical.autoBandage then return "first_aid", s.tactical.autoBandage end
	if s.tactical.inCombat and not s.tactical.ourTurn then return "not_our_turn" end
	if ja2.popup().kind ~= "none" then return "menu_open", ja2.popup().kind end
	if state(name).life < 15 then return "unconscious" end
	local held = ja2.inventory().hand
	if held then return "item_on_cursor", held.name end
	if ja2.viewModel("tactical").detail then ja2.key("`") ja2.step(4) end
	local card = showSquad(name)
	if not card then
		-- A doctor, a patient, a trainer: he is in no squad, so he has no portrait to pick.
		local job = tostring(state(name).assignmentName)
		if not job:match("^Squad") then return "on_assignment", job end
		return "cannot_select"
	end
	if battle.selected() ~= card then
		ja2.click{ id = ("tac.squad[%d]"):format(card - 1) }
		ja2.step(4)
		ja2.waitIdle()
		if battle.selected() ~= card then return "cannot_select" end
	end
	return nil
end

-- Hover a tile until the cursor is as @a accept wants it, trying the heights a standing, crouching and lying
-- target is drawn at. Returns the cursor and the place, or nil and the last cursor seen.
local function aimAt(grid, heights, accept)
	ja2.camera{ grid = grid, instant = true }
	ja2.step(6)
	local shown, x, y = pcall(ja2.gridPos, grid)
	-- The view stops at the edge of the map, so tiles in its corners never come up.
	if not shown then return nil, { why = "off_screen", shape = "none", mode = "off_screen" } end
	local cursor
	for _, dy in ipairs(heights) do
		ja2.hover{ x = x, y = y + dy }
		ja2.wait(600)
		cursor = ja2.cursor()
		-- Right after somebody else's order the mouse is an hourglass for a while.
		for _ = 1, 25 do
			if cursor.mode ~= "busy" and cursor.why ~= "busy" then break end
			ja2.wait(200)
			cursor = ja2.cursor()
		end
		if not cursor.overHud and accept(cursor) then
			-- The words can still be those of the tile the mouse has just left: believe them when they stay.
			ja2.wait(300)
			cursor = ja2.cursor()
			if not cursor.overHud and accept(cursor) then return cursor, x, y + dy end
		end
	end
	return nil, cursor
end

-- Click with the cursor @a shape. The first click after a change of hands or of merc can go by without effect: when
-- the cursor stays as it was, he stands where he stood and no menu came up, click once more.
local function clickOn(name, x, y, shape)
	local grid = state(name).gridNo
	for _ = 1, 2 do
		ja2.click{ x = x, y = y }
		ja2.wait(1000)
		local now = state(name)
		if ja2.cursor().shape ~= shape or ja2.popup().kind ~= "none" or ja2.state().messageBox then return end
		if not now or now.gridNo ~= grid or now.finalDestination ~= grid then return end
	end
end

-- Let the game finish what it is doing, up to @a ms. A menu or a box that comes up in the middle of it, such as the
-- loot menu in the moment an enemy comes into view, keeps the game from ever being idle: that ends it as well.
local function settle(ms)
	for _ = 1, math.ceil(ms / 1000) do
		if ja2.popup().kind ~= "none" or ja2.state().messageBox then return true end
		if pcall(ja2.waitIdle, 1000) then return true end
	end
	return false
end

-- Wait until he stands still, a fight begins, a box or a menu comes up, or @a done names an end. While @a done
-- returns "busy" he is at work, and standing still ends nothing.
-- Returns "still", "combat", "message_box", "menu" or "timeout", or what @a done returned.
local function waitFor(name, timeout, done)
	local combat = battle.tactical().inCombat
	local quiet, grid = 0, nil
	for _ = 1, math.ceil((timeout or 60000) / 200) do
		ja2.wait(200)
		if combat and not settle(300000) then return "timeout" end
		local s = ja2.state()
		local what = done and done()
		if what and what ~= "busy" then return what end
		if s.messageBox then return "message_box" end
		if ja2.popup().kind ~= "none" then return "menu" end
		if s.tactical.inCombat and not combat then
			settle(300000)
			return ja2.popup().kind ~= "none" and "menu" or "combat"
		end
		local m = state(name)
		if not m then return "still" end
		quiet = m.gridNo == grid and what ~= "busy" and quiet + 1 or 0
		grid = m.gridNo
		-- He stands for a moment before he sets off, turns, and opens doors on the way. With something still to do
		-- he may be getting up for it, which takes longer; one out of points keeps it in mind for good.
		if quiet >= (m.action and 40 or 8) then return "still" end
	end
	return "timeout"
end

local function setStance(name, stance)
	if state(name).stance == STANCE[stance] then return true end
	local r = ja2.tactical.run("stance." .. stance)
	if not r.ran then return false, r.why end
	ja2.step(4)
	ja2.waitIdle()
	waitFor(name, 5000, function() return state(name).stance == STANCE[stance] and "done" or nil end)
	if state(name).stance ~= STANCE[stance] then return false, "stance" end
	return true
end

-- Put a merc in a stance where he is ("stand", "crouch" or "prone"). Returns what orders.move returns; why is
-- `in_stance`, `stance` when the game refuses it (`message` says why: too few points, no room) or the reason he takes
-- no orders at all.
function orders.stance(who, stance)
	local _, m = find(who)
	local r = orders.move(m.name, m.gridNo, { stance = stance })
	if r.ok then r.why = "in_stance" end
	return r
end

-- Turn a merc towards a tile, without a step. In a fight that costs a point or two, more lying down.
-- Returns { ok, why, message, direction, ap, spent, changes }: `direction` is where he looks now (0 = north, clockwise
-- to 7), `ap` the points he has left. why:
--     turned    facing (he looks that way already)    no_target (his own tile, or off the screen)
--     no_ap     not_turned (see message)
-- and the reasons he takes no orders at all.
function orders.face(who, grid)
	if type(grid) ~= "number" then error("orders.face: the place is a tile", 2) end
	local i, m = find(who)
	local before, log = changes.snapshot(), lines()
	local function result(ok, why, message)
		local now = state(m.name) or m
		return { ok = ok, why = why, message = message or said(log), direction = now.direction, ap = now.ap,
			spent = m.ap - now.ap, changes = changes.diff(before) }
	end

	local why, text = take(i, m.name)
	if why then return result(false, why, text) end
	if grid == m.gridNo then return result(false, "no_target") end
	local function looking() return ja2.cursor().shape == "look" end
	-- Right after another order the key or the click can go by without effect: the pointer still looks then, or never did.
	local clicked = false
	for _ = 1, 3 do
		if not looking() then
			local r = ja2.tactical.run("act.look")
			if not r.ran then return result(false, r.why) end
			ja2.wait(300)
		end
		local cursor, x, y = aimAt(grid, { 0, -4, 4 }, function(c) return c.tile == grid and c.shape == "look" end)
		if cursor then
			ja2.click{ x = x, y = y }
			ja2.wait(500)
			-- Lying down he gets up, turns and lies down again; the pointer is an hourglass until that is done.
			for _ = 1, 50 do
				if ja2.cursor().mode ~= "busy" then break end
				ja2.wait(200)
			end
			settle(10000)
			clicked = not looking()
			if clicked then break end
		end
	end
	if looking() then ja2.tactical.run("act.look") end -- the same key puts it away again
	if not clicked then return result(false, "no_target") end
	local now, message = state(m.name), said(log)
	if now.direction ~= m.direction then return result(true, "turned") end
	-- With too few points the game says so; without a word there was nothing to turn.
	if not message then return result(true, "facing") end
	local short = battle.tactical().inCombat and message:lower():find("action points", 1, true)
	return result(false, short and "no_ap" or "not_turned", message)
end

-- Who stands on a tile, as far as battle.lua sees people: a merc other than @a me, a militiaman or an enemy, on the
-- same level (ground or roof). No path ends there, and the pointer only says that he cannot go.
local function standsOn(grid, me)
	local function there(p) return p and p.gridNo == grid and p.level == me.level end
	for _, m in ipairs(battle.mercs()) do
		if there(m) and m.name ~= me.name and m.life > 0 then return m.name end
	end
	if there(battle.militiaByGrid(grid)) then return "militia" end
	return there(battle.byGrid(grid)) and "an enemy" or nil
end

-- Send a merc to a tile.
--     stance = "stand" | "crouch" | "prone"  taken first (left out: as he is)
--     gait = "walk" | "run" | "crawl"        crawl goes prone first (left out: as he is set)
--     max = the most steps he may take         the game walks round what is in the way, however long that gets
--     within = { gridNo, ... }                 the only tiles he may step on, for ground that is not safe
--     timeout = ms to wait for him (120000)
-- Returns { ok, why, message, from, at, ap, spent, enemies, changes }; ok means he stands on the tile. why:
--     arrived      enemy_seen   he stopped because an enemy came into view (`enemies` lists them)
--     out_of_ap    he goes on next turn: order it again then
--     no_path      no_ap        he did not set off
--     detour       the way there breaks `max` or `within`, he did not set off (message: how)
--     no_preview   `max` or `within` was asked for, but no way is shown: the game shows it only in a fight
--     occupied     somebody in sight stands there (message: who)
--     items        things lie there, and a click would go for them: take the tile beside it, or orders.loot
--     no_move      the pointer is no walking pointer there (message: what it shows)
--     interrupted  message_box  combat  stopped  timeout
-- and the reasons he takes no orders at all: not_our_turn, unconscious, on_assignment (message: which), menu_open, ...
function orders.move(who, grid, opts)
	opts = options(opts, { stance = true, gait = true, timeout = true, max = true, within = true })
	local stance, gait = opts.stance, opts.gait
	if stance and not STANCE[stance] then error("orders.move: unknown stance " .. tostring(stance), 2) end
	if gait and gait ~= "walk" and gait ~= "run" and gait ~= "crawl" then error("orders.move: unknown gait " .. tostring(gait), 2) end
	if gait == "crawl" then
		if stance and stance ~= "prone" then error("orders.move: a merc crawls prone, not in stance " .. stance, 2) end
		stance = "prone"
	elseif gait == "run" then
		if stance and stance ~= "stand" then error("orders.move: a merc runs standing, not in stance " .. stance, 2) end
		stance = "stand"
	end
	local i, start = find(who)
	local name = start.name
	local before, log = changes.snapshot(), lines()

	local function result(ok, why, message)
		local now = state(name) or start
		local list = changes.diff(before)
		local seen = {}
		for _, c in ipairs(list) do
			if c.kind == "enemy_seen" then seen[#seen + 1] = c end
		end
		return { ok = ok, why = why, message = message or said(log), from = start.gridNo, at = now.gridNo, ap = now.ap,
			spent = start.ap - now.ap, enemies = seen, changes = list }
	end

	local why, text = take(i, name)
	if why then return result(false, why, text) end
	if start.gridNo == grid and not stance then return result(true, "arrived") end
	if stance then
		local ok, reason = setStance(name, stance)
		if not ok then return result(false, reason) end
	end
	if start.gridNo == grid then return result(true, "arrived") end
	local other = standsOn(grid, start)
	if other then return result(false, "occupied", other) end

	local function tile(c) return c.tile == grid and (c.mode == "move" or c.mode == "move_confirm") end
	local cursor, x, y = aimAt(grid, { 0, -4, 4 }, tile)
	-- After a shot at a place the crosshair can stay: put the gun down first, a click there would fire it.
	if not cursor and x and x.mode == "target" and not battle.byGrid(grid) then
		ja2.key("escape")
		ja2.wait(400)
		cursor, x, y = aimAt(grid, { 0, -4, 4 }, tile)
		-- Escape does not always end aiming, for instance after a door order: the right button turns it back to walking.
		if not cursor and x and x.mode == "target" and not x.overHud then
			local cx, cy = ja2.mouse()
			ja2.click({ x = cx, y = cy }, { button = "right" })
			ja2.wait(600)
			cursor, x, y = aimAt(grid, { 0, -4, 4 }, tile)
		end
	end
	-- First aid, a knife or a tool in his hand can still be on the mouse: the right button puts it away.
	if not cursor and x and (x.mode == "use" or x.mode == "melee") and not x.overHud then
		local cx, cy = ja2.mouse()
		ja2.click({ x = cx, y = cy }, { button = "right" })
		ja2.wait(600)
		cursor, x, y = aimAt(grid, { 0, -4, 4 }, tile)
	end
	if cursor and (gait == "run" or gait == "walk") and (cursor.shape == "run") ~= (gait == "run") and cursor.shape ~= "blocked" then
		if gait == "run" then
			ja2.tactical.run("move.run")
		else
			-- No key takes running back: Walk in the action menu does, which a held right button opens.
			ja2.mousedown("right")
			for _ = 1, 25 do
				ja2.wait(100)
				if ja2.popup().kind ~= "none" then break end
			end
			ja2.mouseup("right")
			ja2.wait(300)
			if ja2.popup().kind ~= "action" then return result(false, "gait", "the action menu does not open") end
			ja2.popupOp("menu", { cmd = "walk" })
		end
		ja2.step(4)
		ja2.waitIdle()
		cursor, x, y = aimAt(grid, { 0, -4, 4 }, tile)
		if cursor and cursor.shape ~= "blocked" and (cursor.shape == "run") ~= (gait == "run") then return result(false, "gait", cursor.shape) end
	end
	if not cursor then
		if x and x.why ~= "" then return result(false, x.why) end
		-- Over things in sight the pointer is always the hand: a click there walks and then looks through them.
		if x and x.tile == grid and x.mode == "use" and x.shape == "hand" then return result(false, "items") end
		return result(false, "no_move", x and ("the pointer shows %s/%s on tile %s"):format(x.mode, x.shape, tostring(x.tile)))
	end
	if cursor.shape == "blocked" then return result(false, cursor.why ~= "" and cursor.why or "no_path") end
	local beyond = cursor.why == "next_turn"
	if cursor.why == "no_ap" then return result(false, "no_ap") end
	if opts.max or opts.within then
		local path = cursor.path
		if not path then return result(false, "no_preview") end
		if opts.max and path.steps > opts.max then return result(false, "detour", path.steps .. " steps") end
		if opts.within then
			local allowed = {}
			for _, g in ipairs(opts.within) do allowed[g] = true end
			for _, g in ipairs(path.tiles) do
				if not allowed[g] then return result(false, "detour", "over " .. g) end
			end
		end
	end

	-- The first click may only show the path, and the next one confirms it: click until he sets off.
	for _ = 1, 3 do
		ja2.click{ x = x, y = y }
		ja2.step(6)
		local off = false
		for _ = 1, 5 do
			local now = state(name)
			off = not now or now.gridNo ~= start.gridNo or now.finalDestination ~= start.finalDestination
			if off or ja2.cursor().mode == "move_confirm" then break end
			ja2.wait(200)
		end
		if off or ja2.state().messageBox then break end
	end
	local how = waitFor(name, opts.timeout or 120000, function()
		return state(name) and state(name).gridNo == grid and "arrived" or nil
	end)
	ja2.waitIdle()

	local r = result(state(name) ~= nil and state(name).gridNo == grid, "arrived")
	if r.ok then return r end
	local t = battle.tactical()
	if how == "message_box" then r.why, r.message = "message_box", ja2.state().messageBoxText
	elseif #r.enemies > 0 then r.why = "enemy_seen"
	elseif how == "combat" or how == "timeout" then r.why = how
	elseif t.inCombat and not t.ourTurn then r.why = "interrupted"
	elseif beyond then r.why = "out_of_ap"
	-- Somebody lying in the way (a prone body covers more than its tile) is found out only when he sets off.
	elseif r.at == r.from and r.message and r.message:find("Path Blocked", 1, true) then r.why = "no_path"
	else r.why = "stopped" end
	return r
end

-- The slot of the first item in his pockets that @a wanted accepts.
local function slotWith(name, wanted)
	local pockets, slots = ja2.inventory(name).pockets, {}
	for slot in pairs(pockets) do slots[#slots + 1] = slot end
	table.sort(slots)
	for _, slot in ipairs(slots) do
		if wanted(slot, pockets[slot]) then return slot end
	end
	return nil
end

local function clickSlot(name, slot)
	local r = ja2.inventoryOp("click", { merc = name, slot = slot })
	ja2.step(4)
	return r
end

-- Add what is on the cursor to the stacks of the same item he already has. A click on a full stack, or on a gun of the
-- same kind, changes the two over instead; a second click puts that right.
local function stackHeld(name)
	for slot = HAND + 1, LAST do
		local held, there = ja2.inventory().hand, ja2.inventory(name).pockets[slot]
		if not held then return end
		if there and there.item == held.item
			and ja2.inventoryOp("plan_slot", { merc = name, slot = slot }).kind == "put" then
			clickSlot(name, slot)
			local now = ja2.inventory(name).pockets[slot]
			if ja2.inventory().hand and (now and now.count or 0) <= there.count then clickSlot(name, slot) end
		end
	end
end

-- Put what is on the cursor away: onto stacks of the same item, then into an empty pocket, the pack first, and what he
-- wears and his other hand last, since a two-handed gun needs both hands free. Returns whether the cursor is empty.
local function putAway(name)
	stackHeld(name)
	for n = HAND + 2, LAST + HAND + 1 do
		local slot = n <= LAST and n or n - LAST
		if not ja2.inventory().hand then return true end
		if slot ~= HAND and not ja2.inventory(name).pockets[slot] then clickSlot(name, slot) end
	end
	return not ja2.inventory().hand
end

-- Swap what he holds with what lies in @a slot. Returns true, or false when it did not fit; then all is as it was.
-- Nothing stays on the cursor: the game would drop it at his feet, or push out what took its place, at the next order.
local function swapHand(name, slot)
	if clickSlot(name, slot).action ~= "take" then return false end
	if clickSlot(name, HAND).action == "refused" then
		clickSlot(name, slot)
		return false
	end
	if not ja2.inventory().hand then return true end
	-- Out of a stack the click takes one. What he held then changes places with the rest of the stack, which is now on
	-- the cursor and needs a pocket of its own.
	local swapped = clickSlot(name, slot).action ~= "refused"
	if putAway(name) then return true end
	if swapped then clickSlot(name, slot) end
	clickSlot(name, HAND)
	clickSlot(name, slot)
	return false
end

-- Take an item out of his pockets into his hand (@a item is an internal name such as "M870"); what he held goes
-- where it lay. Returns { ok, why, held }; why: ready, have_not, no_room, or what stopped him from being selected.
function orders.ready(who, item)
	local i, m = find(who)
	local function result(ok, why, message)
		local now = ja2.inventory(m.name).pockets[HAND]
		return { ok = ok, why = why, message = message, held = now and now.item }
	end
	local held = ja2.inventory(m.name).pockets[HAND]
	if held and held.item == item then return result(true, "ready") end
	local why, text = take(i, m.name)
	if why then return result(false, why, text) end
	local slot = slotWith(m.name, function(n, it) return n ~= HAND and it.item == item end)
	if not slot then return result(false, "have_not") end
	if not swapHand(m.name, slot) then return result(false, "no_room") end
	ja2.waitIdle()
	return result(true, "ready")
end

-- Reload the weapon in his hand with the game's own key (alt+r). Returns { ok, why, before, after, ap } with the
-- rounds before and after and the action points it took; why: reloaded, full, no_ap, no_gun, no_clip (nothing in his
-- pockets that he could load, or only clips with fewer rounds), or what stopped him from being selected. `message` is
-- what the game said. The game takes the first clip that fits, so `after` can be a part clip.
function orders.reload(who)
	local i, m = find(who)
	local gun = ja2.loadout(m.name)
	local before = gun.rounds
	local why, text = take(i, m.name)
	if why then return { ok = false, why = why, message = text, before = before, after = before, ap = 0, changes = {} } end
	local was = changes.snapshot()
	local spoken = #ja2.feedback()
	local log = lines()
	ja2.keydown("alt")
	ja2.key("r")
	ja2.keyup("alt")
	ja2.wait(600)
	ja2.waitIdle()
	local after = ja2.loadout(m.name).rounds
	local ok = after ~= before
	if ok then why = "reloaded"
	elseif not gun.capacity then why = "no_gun"
	elseif before >= gun.capacity then why = "full"
	-- The one thing the game says about a reload it refuses is that the points do not reach.
	elseif #ja2.feedback() > spoken then why = "no_ap"
	else why = "no_clip" end
	return { ok = ok, why = why, message = said(log), before = before, after = after, ap = m.ap - state(m.name).ap,
		changes = changes.diff(was) }
end

local function wounds(name)
	local m = state(name)
	return { life = m.life, lifeMax = m.lifeMax, bleeding = m.bleeding, bandaged = m.bandaged }
end

local function kitPoints(name)
	local points = 0
	for _, kit in ipairs(state(name).medkits) do points = points + kit.points end
	return points
end

-- Hover the patient with the first-aid cursor. A click treats the person the cursor names, and where people stand
-- close together the picture on the patient's own tile can belong to a neighbour: try the places around it until the
-- cursor names him, and still does a moment later. Returns the cursor and the place, or nil and the last cursor seen.
local function aimFirstAid(p)
	ja2.camera{ grid = p.gridNo, instant = true }
	ja2.step(6)
	local shown, x, y = pcall(ja2.gridPos, p.gridNo)
	if not shown then return nil, { why = "off_screen", shape = "none" } end
	local function look()
		local c = ja2.cursor()
		for _ = 1, 25 do
			if c.mode ~= "busy" and c.why ~= "busy" then break end
			ja2.wait(200)
			c = ja2.cursor()
		end
		return c
	end
	local function onHim(c) return not c.overHud and c.shape == "firstaid" and c.target == p.name end
	local seen
	-- The right button turns the mouse into the thing in his hand, and a second click turns it back: once the first-aid
	-- cursor has been seen, a place without it only means that nobody can be treated there.
	local aiming = false
	for _, dx in ipairs{ 0, -14, 14, -20, 20 } do
		for _, dy in ipairs{ -10, -20, 0, -5, 5, -30 } do
			ja2.hover{ x = x + dx, y = y + dy }
			ja2.wait(400)
			local c = look()
			if not aiming and c.shape ~= "firstaid" and not c.overHud then
				ja2.click({ x = x + dx, y = y + dy }, { button = "right" })
				ja2.wait(500)
				c = look()
			end
			aiming = aiming or c.shape == "firstaid"
			if onHim(c) then
				ja2.wait(300)
				c = look()
				if onHim(c) then return c, x + dx, y + dy end
			end
			seen = c
		end
	end
	return nil, seen
end

-- Have one merc give first aid to another (or to himself). He takes a medical kit in his hand for it, walks up to
-- the tile north, east, south or west of the patient, and afterwards takes back what he held.
-- In a fight the dressing is done at the end of the turn, with the points he has left, and he goes on by himself
-- next turn. A medic who is treated himself, or who moves or starts on somebody else, stops his own work.
-- Returns { ok, why, message, before, after, points, changes }: `before` and `after` are the patient's
-- { life, lifeMax, bleeding, bandaged }, `points` what the medic's kits lost. ok means the bleeding stopped. why:
--     bandaged     out_of_ap    he is at it and goes on by himself: end the turn (the kit stays in his hand)
--     no_medkit    no_room      his weapon fits nowhere while he holds the kit
--     not_hurt     kit_empty    refused (see message)  no_ap  no_path  combat  timeout
--     stopped      he did not begin, or left off    no_cursor  no place on the screen shows the patient
--     already_bandaging    he is at it, in a fight: end the turn. The same order again would start him over, and
--                          cost the points once more
function orders.bandage(medic, patient, opts)
	opts = options(opts, { timeout = true })
	local i, m = find(medic)
	local _, p = find(patient)
	local before, log = changes.snapshot(), lines()
	local first, points = wounds(p.name), kitPoints(m.name)

	local function result(ok, why, message)
		return { ok = ok, why = why, message = message or said(log), before = first, after = state(p.name) and wounds(p.name) or first,
			points = points - (state(m.name) and kitPoints(m.name) or points), changes = changes.diff(before) }
	end

	local why, text = take(i, m.name)
	if why then return result(false, why, text) end
	if #m.medkits == 0 then return result(false, "no_medkit") end
	if p.bleeding == 0 then return result(false, "not_hurt") end
	if battle.tactical().inCombat and m.treating == p.name then return result(false, "already_bandaging") end

	-- The kit goes into his hand, and what he held into a pocket.
	local pocket, held = m.medkits[1].slot, ja2.inventory(m.name).pockets[HAND]
	if pocket ~= HAND then
		-- A rifle fits only in a large pocket: with the first kit in a small one, the next kit may still do.
		pocket = nil
		for _, kit in ipairs(m.medkits) do
			if swapHand(m.name, kit.slot) then pocket = kit.slot break end
		end
		if not pocket then return result(false, "no_room") end
		ja2.waitIdle()
		log = lines() -- what the game said about the pockets he tried is not about the first aid
	end
	local function finish(ok, why, message)
		local r = result(ok, why, message)
		local t = battle.tactical()
		-- With the bandage half done he keeps the kit out: changing over and back would eat the next turn as well.
		if why == "out_of_ap" or why == "no_ap" then return r end
		if pocket ~= HAND and held and state(m.name) and not ja2.state().messageBox and (not t.inCombat or t.ourTurn) then
			local slot = slotWith(m.name, function(n, item) return n ~= HAND and item.item == held.item end)
			if slot then swapHand(m.name, slot) end
		end
		return r
	end

	local cursor, x, y = aimFirstAid(p)
	if not cursor then return finish(false, x and x.why ~= "" and x.why or "no_cursor") end
	if cursor.why == "no_ap" or cursor.why == "no_path" then return finish(false, cursor.why) end

	local began, stood = state(m.name).ap, state(m.name).gridNo
	clickOn(m.name, x, y, "firstaid")
	local mark, same = nil, 0
	local how = waitFor(m.name, opts.timeout or 120000, function()
		local doctor, now = state(m.name), state(p.name)
		if not now or now.bleeding == 0 then return "bandaged" end
		if not doctor or #doctor.medkits == 0 then return "kit_empty" end
		if battle.tactical().inCombat then return nil end
		-- Out of a fight he goes on until it is done; he has stopped when nothing changes for eight seconds.
		local new = table.concat({ now.bleeding, now.bandaged, doctor.gridNo, now.gridNo }, "/")
		same = new == mark and same + 1 or 0
		mark = new
		return same > 40 and "stopped" or "busy"
	end)
	if how == "still" then
		local doctor = state(m.name)
		-- The game takes the points for it at once: with none gone and no step taken he has not even begun.
		local begun = doctor and (doctor.ap < began or doctor.gridNo ~= stood)
		how = battle.tactical().inCombat and begun and "out_of_ap" or "stopped"
	end
	return finish(how == "bandaged", how, how == "message_box" and ja2.state().messageBoxText or nil)
end

-- After a fight: the game's own "Apply first aid automatically?", answered with YES and waited out.
-- Returns { ok, why, message, treated, changes }: `treated` lists { name, before, after } of everyone it helped.
--     bandaged     nobody bleeds any more
--     refused      the game says why not in `message` (enemies near, nobody hurt, no medical kits, ...)
--     incomplete   it ended with somebody still bleeding (the kits ran out)
function orders.autoBandage()
	local before, log, first = changes.snapshot(), lines(), {}
	for i, m in ipairs(battle.mercs()) do first[i] = { name = m.name, before = wounds(m.name) } end
	local function result(ok, why, message)
		local treated = {}
		for _, one in ipairs(first) do
			one.after = state(one.name) and wounds(one.name)
			if one.after and one.after.bandaged ~= one.before.bandaged or one.after and one.after.bleeding < one.before.bleeding then
				treated[#treated + 1] = one
			end
		end
		return { ok = ok, why = why, message = message or said(log), treated = treated, changes = changes.diff(before) }
	end

	-- The game asks by itself when a fight ends with somebody hurt; otherwise the order brings the question up.
	local s = ja2.state()
	if not s.messageBox then
		if s.screen ~= "GAME_SCREEN" then return result(false, "wrong_screen", s.screen) end
		ja2.key("a")
		ja2.wait(500)
		ja2.waitIdle()
		s = ja2.state()
	elseif not ja2.exists{ text = "YES", exact = true } then
		return result(false, "message_box", s.messageBoxText)
	end
	if s.messageBox and ja2.exists{ text = "YES", exact = true } then
		ja2.click{ text = "YES", exact = true }
	else
		if s.messageBox then
			ja2.click{ text = "OK", exact = true }
			ja2.waitIdle()
		end
		return result(false, "refused", s.messageBox and s.messageBoxText or nil)
	end

	for _ = 1, 600 do
		ja2.wait(200)
		s = ja2.state()
		if s.tactical.autoBandage ~= "working" then break end
	end
	if s.tactical.autoBandage == "working" then return result(false, "timeout") end
	if s.tactical.autoBandage == "complete" then
		ja2.key("return")
		ja2.wait(500)
		ja2.waitIdle()
		s = ja2.state()
	end
	if s.messageBox then return result(false, "message_box", s.messageBoxText) end
	for _, m in ipairs(battle.mercs()) do
		if m.life > 0 and m.bleeding > 0 then return result(false, "incomplete") end
	end
	return result(true, "bandaged")
end

-- What he carries, as { ITEM = count }.
local function carried(name)
	local out = {}
	for _, item in pairs(ja2.inventory(name).pockets) do out[item.item] = (out[item.item] or 0) + item.count end
	return out
end

-- Put what is on the cursor down at the feet of @a name, up to @a times: another item can come up in its place.
local function putDownHeld(name, times)
	for _ = 1, times do
		if not ja2.inventory().hand then break end
		ja2.inventoryOp("drop_card", { to = name })
		ja2.wait(2000) -- until it lies there
		ja2.waitIdle()
	end
end

-- Put things down at his feet: @a what is an item name ("CLIP9_30") or a slot of ja2.inventory(), @a count how many of
-- them (left out: all). A stack goes one by one, and what he cannot put down goes back where it was.
-- Returns { ok, why, message, dropped, changes }: `dropped` is how many he put down. why:
--     dropped    have_not (fewer than asked for: he put down what there was)    refused (`message` says why: no AP, ...)
-- and what stopped him from being selected.
function orders.drop(who, what, count)
	if type(what) ~= "string" and type(what) ~= "number" then error("orders.drop: what is an item name or a slot", 2) end
	if count ~= nil and (type(count) ~= "number" or count < 1 or count ~= math.floor(count)) then
		error("orders.drop: count is a whole number from 1", 2)
	end
	local i, m = find(who)
	local before, log, dropped = changes.snapshot(), lines(), 0
	local function result(ok, why, message)
		return { ok = ok, why = why, message = message or said(log), dropped = dropped, changes = changes.diff(before) }
	end
	local why, text = take(i, m.name)
	if why then return result(false, why, text) end
	while not count or dropped < count do
		local slot = slotWith(m.name, function(n, it) return n == what or it.item == what end)
		if not slot then break end
		local r = clickSlot(m.name, slot)
		local held = ja2.inventory().hand
		if not held then return result(false, "refused", r.why) end
		r = ja2.inventoryOp("drop_card", { to = m.name })
		ja2.wait(1000)
		ja2.waitIdle()
		if ja2.inventory().hand then
			clickSlot(m.name, slot)
			return result(false, "refused", r.why)
		end
		dropped = dropped + (held.count or 1)
	end
	if dropped == 0 or count and dropped < count then return result(false, "have_not") end
	return result(true, "dropped")
end

-- The cupboard on @a grid: "shut", "open", or nil when none stands there.
local function cupboardAt(grid)
	for _, t in ipairs(ja2.ground{ grid = grid, radius = 1 }.things) do
		if t.kind == "container" and t.gridNo == grid then return t.open and "open" or "shut" end
	end
	return nil
end

-- Send a merc to pick up what lies on a tile. @a take = "all" (the default), a list of item names
-- ({ "MEDICKIT", "CLIP9_30" } as ja2.inventory() names them, or as the menu shows them), or "none" to only look.
-- Returns { ok, why, message, items, taken, left, at, changes }: `items` is what the menu listed, { name, item, count };
-- `left` is how many of the wanted ones he did not get, { ITEM = count } (no room, no AP);
-- `taken` is what he has now and had not before, { ITEM = count }. One item alone is picked up without a menu,
-- as the game does it, and "none" cannot stop it: `items` is nil then, or that item when he had no room for it and
-- put it down again. A cupboard that asks how to open it is opened by hand, or with opts.lock = "examine", "untrap",
-- "lockpick", "crowbar", "boot", "explosive" or "keyring", the names of its menu. why:
--     taken    looked    nothing_there    not_listed (none of the names is there)    no_room    locked
--     trapped (a trap went off)    no_trap, examined, lockpick, crowbar, key, charge, ... (what opts.lock needs)
--     no_ap    no_path   out_of_ap    combat    message_box    stopped    timeout
function orders.loot(who, grid, opts)
	opts = options(opts, { take = true, timeout = true, lock = true })
	if type(grid) ~= "number" then error("orders.loot: the place is a tile", 2) end
	local wanted = opts.take or "all"
	if type(wanted) ~= "table" and wanted ~= "all" and wanted ~= "none" then
		error("orders.loot: take is \"all\", \"none\" or a list of names", 2)
	end
	local i, m = find(who)
	local before, log, had, listed = changes.snapshot(), lines(), carried(m.name), nil
	local function result(ok, why, message)
		local taken = {}
		for item, count in pairs(state(m.name) and carried(m.name) or {}) do
			if count > (had[item] or 0) then taken[item] = count - (had[item] or 0) end
		end
		return { ok = ok, why = why, message = message or said(log), items = listed, taken = taken,
			at = state(m.name) and state(m.name).gridNo, changes = changes.diff(before) }
	end

	local why, text = take(i, m.name)
	if why then return result(false, why, text) end

	-- Ctrl turns the mouse into the hand.
	ja2.keydown("ctrl")
	ja2.wait(300)
	local cursor, x, y = aimAt(grid, { 0, -4, 4 }, function(c) return c.tile == grid and c.shape == "hand" end)
	if not cursor or cursor.why == "no_path" or cursor.why == "no_ap" then
		ja2.keyup("ctrl")
		return result(false, cursor and cursor.why or x and x.why ~= "" and x.why or "nothing_there")
	end
	local cupboard = cupboardAt(grid)
	ja2.click{ x = x, y = y }
	ja2.keyup("ctrl")
	local how = waitFor(m.name, opts.timeout or 120000)
	local asked
	if how == "menu" and ja2.popup().kind == "door" then
		-- A cupboard with a lock asks first how to open it: by hand.
		asked = true
		local lock = opts.lock or "open"
		for _, row in ipairs(ja2.popup().menu.rows) do
			if row.name == lock and not row.enabled then
				ja2.popupOp("menu_cancel")
				ja2.wait(500)
				return result(false, row.why)
			end
		end
		ja2.popupOp("menu", { cmd = lock })
		ja2.wait(500)
		how = waitFor(m.name, 15000)
	end
	-- He stoops first: the menu can come up a moment after he stands still.
	for _ = 1, 10 do
		if how ~= "still" or ja2.inventory().hand or next(result(true, how).taken) then break end
		ja2.wait(200)
		if ja2.popup().kind == "pickup" then how = "menu" end
	end
	if how == "message_box" then return result(false, how, ja2.state().messageBoxText) end
	if how ~= "menu" then
		local r = result(false, how)
		-- One item he has no pocket for stays on the cursor.
		local held = how == "still" and ja2.inventory().hand
		if next(r.taken) then r.ok, r.why = true, "taken"
		elseif held then
			r.why, r.items = "no_room", { { name = held.name, item = held.item, count = held.count, wanted = wanted ~= "none" } }
			putDownHeld(m.name, 1)
		elseif how == "still" and cupboard ~= cupboardAt(grid) then
			-- It opened, or an open one closed, and no menu came up: it is empty. One that had to be asked for only
			-- opens, whatever is in it: a second look tells.
			if asked and cupboardAt(grid) == "open" then
				return orders.loot(who, grid, { take = opts.take, timeout = opts.timeout })
			end
			r.why = "nothing_there"
		elseif how == "still" and asked then
			r.why = r.message and r.message:lower():find("trap has been set off", 1, true) and "trapped" or "locked"
		elseif how == "still" then
			r.why = battle.tactical().inCombat and r.at ~= grid and "out_of_ap" or r.at == grid and "nothing_there" or "stopped"
		end
		-- The walk can end beside a crate before he reaches into it: from there one more click does it.
		if r.why == "stopped" and r.at ~= m.gridNo then return orders.loot(who, grid, opts) end
		return r
	end

	-- The menu: read every page, tick what is wanted, take it.
	if ja2.popup().kind ~= "pickup" then return result(false, "menu_open", ja2.popup().kind) end
	listed = {}
	local ticked = 0
	if wanted == "all" then
		ja2.popupOp("pickup", { action = "all" })
		ticked = ja2.popup().pickup.selected
	end
	for page = 1, ja2.popup().pickup.pages do
		for n, row in ipairs(ja2.popup().pickup.rows) do
			if not row.empty then
				listed[#listed + 1] = { name = row.name, item = row.internal, wanted = wanted == "all",
					count = tonumber((row.count:gsub("%D", ""))) or 1 }
				for _, name in ipairs(type(wanted) == "table" and wanted or {}) do
					if (name == row.name or name == row.internal) and not row.sel then
						ja2.popupOp("pickup", { action = "toggle", row = n - 1 })
						ticked = ticked + 1
						listed[#listed].wanted = true
						break
					end
				end
			end
		end
		if page < ja2.popup().pickup.pages then ja2.popupOp("pickup", { action = "scroll", dir = 1 }) end
	end
	if ticked == 0 then
		ja2.popupOp("pickup", { action = "cancel" })
		ja2.wait(300)
		ja2.waitIdle()
		if wanted == "none" then return result(true, "looked") end
		return result(false, "not_listed")
	end
	ja2.popupOp("pickup", { action = "take" })
	ja2.wait(300)
	ja2.waitIdle()
	how = waitFor(m.name, 5000)
	if how == "message_box" then return result(false, how, ja2.state().messageBoxText) end
	-- What fits in no pocket ends on the cursor, and there it would keep every merc from taking orders: put it down.
	putDownHeld(m.name, #listed)
	local r = result(true, "taken")
	if not next(r.taken) then r.ok, r.why = false, "no_room" end
	r.left = {}
	for _, row in ipairs(listed) do
		if row.wanted then r.left[row.item] = (r.left[row.item] or 0) + row.count end
	end
	for item, count in pairs(r.left) do
		local rest = count - (r.taken[item] or 0)
		r.left[item] = rest > 0 and rest or nil
	end
	return r
end

-- The words of @a name in the lines the log got since @a before.
local function words(name, before)
	local out = {}
	for _, text in ipairs(changes.newMessages(before.messages, ja2.messages())) do
		local who, line = text:match('^(.-): "(.*)"$')
		if who == name then out[#out + 1] = line end
	end
	return out
end

-- Wait until the other one has finished speaking. Returns whether the conversation goes on, and the last line the
-- menu showed: some greetings are not written to the log. Between two lines of one speech there is a short silence,
-- and closing the menu in it loses the rest and what was to come of it: so wait for a second of quiet.
local function listen()
	local line
	local quiet = 0
	for _ = 1, 200 do
		ja2.wait(200)
		local popup = ja2.popup()
		if popup.kind ~= "talk" then return false, line end
		if popup.talk.line ~= "" then line = popup.talk.line end
		quiet = popup.talk.speaking and 0 or quiet + 1
		if quiet >= 5 then break end
	end
	return true, line
end

-- Walk up to somebody and talk. @a approach = "friendly" | "direct" | "threaten" | "recruit" | "repeat", or nil
-- to hear only the greeting; "trade" asks a dealer for his shop and leaves its screen open (lib/shop.lua works it);
-- give = the name of an item he carries, handed over instead of an approach.
-- Returns { ok, why, message, greeting, said, changes }: `greeting` and `said` list the lines spoken before and
-- after the approach. The conversation is ended afterwards. why:
--     talked    gave    shop (its screen is up)    nobody_there    no_item    no_ap    no_path    refused (the
--     approach is not to be had, see message)  silent (no conversation came of it)    combat    message_box    stopped
function orders.talk(who, name, approach, opts)
	opts = options(opts, { give = true, timeout = true })
	local APPROACH = { friendly = true, direct = true, threaten = true, recruit = true, ["repeat"] = true, trade = true }
	if approach and not APPROACH[approach] then error("orders.talk: unknown approach " .. tostring(approach), 2) end
	if approach and opts.give then error("orders.talk: give is itself the approach", 2) end
	local i, m = find(who)
	local before, log, greeting = changes.snapshot(), lines(), {}
	local spoken = log
	local function result(ok, why, message)
		local r = { ok = ok, why = why, message = message or said(log), greeting = greeting, said = words(name, spoken),
			changes = changes.diff(before) }
		if ja2.popup().kind == "talk" then
			ja2.popupOp("talk", { action = "done" })
			ja2.wait(800)
			ja2.waitIdle()
		end
		return r
	end

	local why, text = take(i, m.name)
	if why then return result(false, why, text) end
	local function nearest()
		local best, far
		for _, c in ipairs(ja2.state().tactical.civilians or {}) do
			local d = c.name == name and not c.dead and battle.distance(m.gridNo, c.gridNo)
			if d and (not far or d < far) then best, far = c, d end
		end
		return best
	end
	local person = nearest()
	if not person then return result(false, "nobody_there") end

	local slot
	if opts.give then
		slot = slotWith(m.name, function(_, item) return item.item == opts.give end)
		if not slot then return result(false, "no_item") end
		if clickSlot(m.name, slot).action ~= "take" then return result(false, "no_item", said(log)) end
	end
	local want = opts.give and "give" or "talk"
	local function putBack() if slot and ja2.inventory().hand then clickSlot(m.name, slot) end end
	-- Only ever click on the cursor for it: with a weapon's cursor the same click is a shot.
	-- People walk about, so look again where they are now. A merc who happens to turn round by himself at that very
	-- moment forgets the order without a word: then ask once more.
	local how
	for try = 1, 2 do
		local cursor, x, y
		for _ = 1, 4 do
			cursor, x, y = aimAt(person.gridNo, { -30, -25, -35, -20, -15, -40 }, function(c) return c.shape == want end)
			if cursor then break end
			person = nearest() or person
		end
		if not cursor or cursor.why == "no_ap" or cursor.why == "no_path" then
			if try == 2 then break end -- `still`, from the first time
			putBack()
			return result(false, cursor and cursor.why or x and x.why ~= "" and x.why or "no_cursor")
		end
		clickOn(m.name, x, y, want)
		-- The game locks the pointer from the give until the menu is up: that can take a while after he stands there.
		how = waitFor(m.name, opts.timeout or 120000, function() return ja2.cursor().mode == "busy" and "busy" or nil end)
		if how ~= "still" or battle.tactical().inCombat or (opts.give and not ja2.inventory().hand) then break end
		person = nearest() or person
	end
	if how ~= "menu" or ja2.popup().kind ~= "talk" then
		if how == "message_box" then return result(false, how, ja2.state().messageBoxText) end
		-- Some hand it back or take it without a word.
		if opts.give and not ja2.inventory().hand and not slotWith(m.name, function(n, item) return n == slot and item.item == opts.give end) then
			return result(true, "gave")
		end
		putBack()
		return result(false, how == "still" and "silent" or how)
	end

	local open, line = listen()
	if opts.give then return result(true, "gave") end
	greeting = words(name, log)
	if #greeting == 0 and line then greeting = { line } end
	if not approach then
		spoken = lines()
		return result(true, "talked")
	end
	if not open then return result(false, "silent") end
	spoken = lines()
	-- In a dealer's menu the row to hand something over is the one for his shop.
	local row = approach == "trade" and "give" or approach
	local r = ja2.popupOp("talk", { action = "choose", approach = row })
	if not r.ok then return result(false, "refused", r.why) end
	listen()
	if approach == "trade" then
		for _ = 1, 20 do
			if ja2.screen() == "SHOPKEEPER_SCREEN" then
				ja2.waitIdle()
				return result(true, "shop")
			end
			if ja2.popup().kind == "talk" or ja2.state().messageBox then break end
			ja2.wait(250)
		end
		if not ja2.state().messageBox then return result(false, "refused") end
	end
	if ja2.state().messageBox then return result(false, "message_box", ja2.state().messageBoxText) end
	return result(true, "talked")
end

-- Shoot at somebody who is not hostile (yet), in real time or in a turn: he stands on tile @a grid, in sight. The
-- cursor offers to talk to him first; a right click turns that into the attack cursor. Returns { ok, why, message,
-- target, changes }: `target` is the name the cursor gave him, and ok means that the shot was fired. why:
--     fired    no_target    not_fired    message_box
-- and the cursor's other reasons. A shot in real time that hits usually starts the fight.
function orders.attack(who, grid)
	if type(grid) ~= "number" then error("orders.attack: the target is a tile", 2) end
	local i, m = find(who)
	local before, log = changes.snapshot(), lines()
	local target
	local function result(ok, why, message)
		return { ok = ok, why = why, message = message or said(log), target = target, changes = changes.diff(before) }
	end

	local why, text = take(i, m.name)
	if why then return result(false, why, text) end
	local function person(c) return c.mode == "talk" or c.mode == "melee" or (c.mode == "target" and c.target ~= "") end
	local cursor, x, y = aimAt(grid, { -20, -30, -10, -40, 0 }, person)
	if not cursor then return result(false, x and x.why ~= "" and x.why or "no_target") end
	if cursor.mode == "talk" then
		ja2.click({ x = x, y = y }, { button = "right" })
		ja2.wait(700)
		cursor = ja2.cursor()
	end
	local blade = cursor.mode == "melee"
	if not blade and (cursor.mode ~= "target" or cursor.shape ~= "fire") then
		return result(false, cursor.why ~= "" and cursor.why or "no_target")
	end
	target = cursor.target
	local ammo = battle.card(battle.selected()).ammo
	ja2.click{ x = x, y = y }
	-- In a turn the first click with a blade only takes aim.
	if blade and battle.tactical().inCombat then
		ja2.wait(500)
		if ja2.cursor().aim > 0 then ja2.click{ x = x, y = y } end
	end
	ja2.step(4)
	battle.waitShot()
	if ja2.state().messageBox then return result(false, "message_box", ja2.state().messageBoxText) end
	if blade then return result(true, "struck") end
	local card = battle.card(battle.selected() or 1)
	if card.name == m.name and card.ammo == ammo then return result(false, "not_fired") end
	return result(true, "fired")
end

-- Shoot at a place where nobody is in sight: the spot a shot came from, or where an enemy went down behind cover.
-- The cursor offers to walk there; a right click turns that into the attack cursor, and in a turn
-- the chance shows once the first click has taken aim. Returns { ok, why, message, ap, chance, changes }: `ap` and
-- `chance` (nil in real time) are what the cursor showed. why:
--     fired    seen (somebody is in sight there: use aimedShot)    no_ap    no_target    not_fired    message_box
--     friend (one of ours is under the pointer, message: who)    no_gun (his hand is empty)
--     jammed (no shot: the gun jammed, or still is; the next try can clear it)
-- and the cursor's other reasons.
function orders.shootPlace(who, grid)
	if type(grid) ~= "number" then error("orders.shootPlace: the target is a tile", 2) end
	local i, m = find(who)
	local before, log, ap, chance = changes.snapshot(), lines(), 0, nil
	local function result(ok, why, message)
		return { ok = ok, why = why, message = message or said(log), ap = ap, chance = chance, changes = changes.diff(before) }
	end

	local why, text = take(i, m.name)
	if why then return result(false, why, text) end
	if battle.byGrid(grid) then return result(false, "seen") end
	if not ja2.inventory(m.name).pockets[HAND] then return result(false, "no_gun") end
	local cursor, x, y = aimAt(grid, { 0 }, function() return true end)
	if not cursor then return result(false, x and x.why ~= "" and x.why or "no_target") end
	if cursor.mode ~= "target" then
		ja2.click({ x = x, y = y }, { button = "right" })
		ja2.wait(700)
		cursor = ja2.cursor()
	end
	if cursor.mode ~= "target" then return result(false, cursor.why ~= "" and cursor.why or "no_target") end
	for _, friend in ipairs(battle.mercs()) do
		if friend.name == cursor.target then
			ja2.key("escape")
			return result(false, "friend", friend.name)
		end
	end
	ap = cursor.ap
	if cursor.why == "no_ap" or (battle.tactical().inCombat and cursor.apLeft < cursor.ap) then
		ja2.key("escape") -- back to the walking cursor
		return result(false, "no_ap")
	end
	local ammo = battle.card(battle.selected()).ammo
	ja2.click{ x = x, y = y }
	-- In a turn the first click only takes aim, and then the cursor does show a chance.
	if battle.tactical().inCombat then
		ja2.wait(500)
		cursor = ja2.cursor()
		if cursor.mode == "target" and cursor.aim > 0 then
			chance = cursor.hit
			ja2.click{ x = x, y = y }
		end
	end
	ja2.step(4)
	battle.waitShot()
	if ja2.state().messageBox then return result(false, "message_box", ja2.state().messageBoxText) end
	if not battle.tactical().inCombat and ja2.cursor().mode == "target" then ja2.key("escape") end
	local card = battle.card(battle.selected() or 1)
	local how = shotEnd(m.name, card.name ~= m.name or card.ammo ~= ammo)
	return result(how == "fired", how)
end

-- What the cursor over a door says about it: "opened", "closed" or nil.
local function doorSays(cursor)
	for _, line in ipairs(cursor.lines or {}) do
		local word = tostring(line.text):lower()
		-- A door he has tried and found locked, or knows is trapped, says that instead of "closed".
		if word:find("^open") then return "opened" end
		if word:find("^clos") or word:find("^locked") or word:find("^trapped") then return "closed" end
	end
	return nil
end

-- The places to look for a door round its tile. An open leaf stands to the side of it, and of a double door the other
-- leaf can be the one straight above.
local DOOR_SPOTS = {}
for _, dx in ipairs{ 0, 20, -20, 10, -10 } do
	for _, dy in ipairs{ 0, -10, -20, -30, -45 } do DOOR_SPOTS[#DOOR_SPOTS + 1] = { dx, dy } end
end

-- Hover the door of a tile: the leaf that stands on it, or else a door beside it. Returns the cursor and the place, or
-- nil. Ctrl is held by the caller.
local function doorAt(grid)
	ja2.camera{ grid = grid, instant = true }
	ja2.step(6)
	local shown, x, y = pcall(ja2.gridPos, grid)
	if not shown then return nil end
	local function read(spot)
		ja2.hover{ x = x + spot[1], y = y + spot[2] }
		ja2.wait(600)
		local cursor = ja2.cursor()
		if not cursor.overHud and doorSays(cursor) then return cursor, x + spot[1], y + spot[2] end
	end
	local beside
	for _, spot in ipairs(DOOR_SPOTS) do
		ja2.hover{ x = x + spot[1], y = y + spot[2] }
		ja2.step(4)
		local over = ja2.pick().interactive
		if over == grid then
			local cursor, cx, cy = read(spot)
			if cursor then return cursor, cx, cy end
		elseif not beside and over ~= -1 and (math.abs(over - grid) == 1 or math.abs(over - grid) == 160) then
			beside = spot
		end
	end
	if beside then return read(beside) end
end

-- Send a merc to open or shut a door: @a grid is the doorway's tile or the one beside it, @a want "open" or
-- "close". Each leaf of a double door is a door of its own, on its own tile. An open door only answers to the
-- hand cursor, so ctrl is held for as long as the mouse is on it.
-- He goes to whichever side is the shorter walk. To shut somebody in, shut it from outside and then order him to a
-- tile inside: out of combat he passes a shut door, and it is shut behind him.
-- Returns { ok, why, message, door, enemies, changes }; `door` is what the cursor read before. why:
--     done   already   it was so before
--     no_door          nothing to use there
--     menu             the door is locked and its menu is up
--     no_ap  unchanged  enemy_seen  combat  message_box  timeout
-- A locked door stays shut when a try at the lock fails: order it again for the menu.
function orders.door(who, grid, want)
	if want ~= "open" and want ~= "close" then error("orders.door: open or close", 2) end
	local i, m = find(who)
	local before, log = changes.snapshot(), lines()
	local door
	local function result(ok, why, message)
		return { ok = ok, why = why, message = message or said(log), door = door,
			enemies = battle.enemies(), changes = changes.diff(before) }
	end

	local why, text = take(i, m.name)
	if why then return result(false, why, text) end
	local goal = want == "open" and "opened" or "closed"
	local function look()
		ja2.keydown("ctrl")
		ja2.wait(200)
		return doorAt(grid)
	end

	local cursor, x, y = look()
	if not cursor then
		ja2.keyup("ctrl")
		return result(false, "no_door")
	end
	door = doorSays(cursor)
	if door == goal then
		ja2.keyup("ctrl")
		return result(true, "already")
	end
	local fight = battle.tactical().inCombat
	ja2.click{ x = x, y = y }
	if fight then
		ja2.wait(500)
		if ja2.cursor().mode == "use" and state(m.name).gridNo == m.gridNo then ja2.click{ x = x, y = y } end
	end
	ja2.keyup("ctrl")
	local stop = waitFor(m.name, 30000)
	if stop ~= "still" then return result(false, stop) end
	-- He can stand still a moment before the door has swung.
	local done = false
	for _ = 1, 6 do
		cursor = look()
		done = cursor and doorSays(cursor) == goal
		if done then break end
		ja2.wait(400)
	end
	ja2.keyup("ctrl")
	return result(done, done and "done" or "unchanged")
end

-- How far above the tile the pointer finds each part of somebody who stands or crouches, the likeliest first.
local PARTS = {
	head  = { -56, -50, -44, -62, -38, -32, -26, -20, -14, -8, -68 },
	torso = { -30, -36, -24, -42, -18, -12, -6 },
	legs  = { -10, -4, -16, 0, 4 },
}

-- The body part the cursor names, as the screen writes it; nil when it names none.
local function aimedPart(cursor)
	for _, line in ipairs(cursor.lines) do
		if line.kind == "where" then return line.text end
	end
end

-- One aimed shot at the enemy on a tile. @a target is a tile or an enemy of battle.enemies(); aim = how many extra
-- levels of aim to take (0-3, left out: none), min = the lowest chance to hit, in percent, to shoot at, part = "head",
-- "torso" or "legs" to aim there (left out: wherever the pointer lands), tank = true to shoot at a tank all the same
-- (bullets do nothing to it, a rocket does), burst = true to fire a burst, without aim or part (left out: a single shot).
-- Returns { ok, why, message, chance, aim, ap, part, hit, damage, before, after, inSight, changes }: `chance`, `aim`,
-- `ap` and `part` (the screen's word for the body part) are what the cursor showed for the shot, `damage` the points
-- that floated up over somebody (nil: none), the rest is battle.fireAt's result.
-- `hit` is nil when he is out of sight afterwards and no number showed. ok means he shot. why:
--     fired    below_min (nothing was fired)    no_target    no_part (somebody lying down, say)    tank    no_ap
--     no_burst (the weapon fires single shots only)    not_in_fight    message_box    not_fired
--     no_gun (his hand is empty)
--     jammed (no shot: the gun jammed, or still is; the next try can clear it)
-- and the cursor's other reasons. A weapon that cannot aim that far, or a merc without the AP for it, shoots at the
-- highest level there is; `aim` tells which.
function orders.aimedShot(who, target, opts)
	opts = options(opts, { aim = true, min = true, part = true, burst = true, tank = true })
	if opts.burst and (opts.aim or opts.part) then error("orders.aimedShot: a burst takes no aim and no part", 2) end
	if opts.part and not PARTS[opts.part] then error("orders.aimedShot: part is head, torso or legs", 2) end
	local aim, min = opts.aim or 0, opts.min or 0
	if type(aim) ~= "number" or aim < 0 or aim ~= math.floor(aim) then error("orders.aimedShot: aim is a whole number from 0", 2) end
	if type(min) ~= "number" or min < 0 or min > 100 then error("orders.aimedShot: min is a chance in percent", 2) end
	local grid = type(target) == "table" and target.gridNo or target
	if type(grid) ~= "number" then error("orders.aimedShot: the target is a tile or an enemy", 2) end
	local i, m = find(who)
	local before, log = changes.snapshot(), lines()
	local shot = { chance = 0, aim = 0, ap = 0 }
	local function result(ok, why, message)
		shot.ok, shot.why, shot.message, shot.changes = ok, why, message or said(log), changes.diff(before)
		return shot
	end

	local why, text = take(i, m.name)
	if why then return result(false, why, text) end
	if not battle.tactical().inCombat then return result(false, "not_in_fight") end
	if not ja2.inventory(m.name).pockets[HAND] then return result(false, "no_gun") end
	local enemy = battle.byGrid(grid)
	if not enemy then return result(false, "no_target") end
	if enemy.tank and not opts.tank then return result(false, "tank", "a tank: bullets do nothing to it") end

	-- The cursor takes a moment to work the chance out.
	local function read()
		local c
		for _ = 1, 20 do
			c = ja2.cursor()
			if c.mode ~= "busy" and c.hit >= 0 then break end
			ja2.wait(200)
		end
		shot.chance, shot.ap = c.hit, c.ap
		return c
	end
	-- The game keeps the aim while the pointer stays on a target, and drops it when the pointer leaves.
	local function lowerAim()
		-- The shooter himself may be off the screen when the target is far away.
		local seen, px, py = pcall(ja2.gridPos, m.gridNo)
		if not seen then
			_, px, py = pcall(ja2.gridPos, grid)
			if type(px) ~= "number" then return end
			px = px > 640 and px - 200 or px + 200
		end
		ja2.move(px, py)
		ja2.wait(400)
	end
	lowerAim()
	-- Low points as well, for somebody who lies down.
	local cursor, x, y = aimAt(grid, { -20, -30, -10, -40, -4, 0 }, function(c)
		return c.mode == "target" and (c.shape == "fire" or c.shape == "burst" or c.why == "no_ap" or c.why == "out_of_reach")
	end)
	-- The mode stays with the weapon, and a burst takes no aim: change to the one asked for first.
	local wanted = opts.burst and "burst" or "fire"
	for _ = 1, 3 do
		if not cursor or cursor.shape == wanted or (cursor.shape ~= "burst" and cursor.shape ~= "fire") then break end
		ja2.key("b")
		ja2.wait(700)
		cursor = ja2.cursor()
	end
	if cursor and cursor.shape == "burst" and not opts.burst then return result(false, "burst") end
	if cursor and cursor.shape == "fire" and opts.burst then return result(false, "no_burst") end
	if not cursor then return result(false, x and x.why ~= "" and x.why or "no_target") end
	if opts.part and cursor.shape == "fire" and (aimedPart(cursor) or ""):lower() ~= opts.part then
		cursor, x, y = aimAt(grid, PARTS[opts.part], function(c)
			return c.mode == "target" and c.shape == "fire" and (aimedPart(c) or ""):lower() == opts.part
		end)
		if not cursor then
			lowerAim()
			return result(false, "no_part")
		end
	end
	cursor = read()
	shot.part = aimedPart(cursor)
	if cursor.why == "no_ap" or cursor.why == "out_of_reach" then return result(false, cursor.why) end

	-- Each right click aims one level longer; past the highest level the game starts over at the lowest. A click can
	-- get lost right after another order, so go by the level the cursor shows, not by the clicks.
	local function click()
		ja2.click({ x = x, y = y }, { button = "right" })
		ja2.wait(600)
		cursor = read()
	end
	local lost = 0
	while shot.aim < aim and cursor.why ~= "full_aim" and cursor.why ~= "no_ap_aim" and lost < 3 do
		local level = cursor.aim
		click()
		if cursor.aim > level then
			shot.aim = shot.aim + 1
		elseif cursor.aim < level then
			for _ = 1, 10 do
				if cursor.aim == level then break end
				click()
			end
			ja2.expect(cursor.aim == level, "the aim goes back up to its highest level")
			break
		else
			lost = lost + 1
		end
	end
	if cursor.why == "no_ap" or shot.chance < min then
		lowerAim()
		return result(false, cursor.why == "no_ap" and "no_ap" or "below_min")
	end

	local ammo = battle.card(battle.selected()).ammo
	local was = battle.condition(enemy)
	ja2.click{ x = x, y = y }
	ja2.step(4)
	local points = 0
	for _, n in ipairs(battle.watchShot()) do points = points + n end
	if points > 0 then shot.damage = points end
	local now = battle.condition(battle.byGrid(grid))
	shot.before, shot.after = was, now
	if type(was) == "number" then
		shot.after = now or 0
		shot.hit = shot.after < was
	else
		shot.inSight = now ~= nil
		if shot.damage or shot.inSight then shot.hit = shot.damage ~= nil or now ~= was end
	end
	-- A burst can jam after its first rounds have hit.
	local how = shotEnd(m.name, battle.card(battle.selected()).ammo ~= ammo or shot.hit)
	return result(how == "fired", how)
end

-- Plant the charge he holds (orders.ready puts it there) on the tile he stands on or one beside it. A charge with a
-- detonator asks for a number: `setting` = 1-4 is the timer (the turns left, the same span in real time) or the remote
-- detonator's frequency, 4 when left out. A mine has nothing to set and is buried. The way clear again is up to the
-- script, and the timer runs from here on.
-- Returns { ok, why, message, item, setting, changes }. why:
--     planted    too_far (he would walk there by himself, over ground nobody has tried)    no_charge (nothing in his
--     hand that can be planted)    no_ap    not_planted    message_box
-- and the cursor's other reasons.
function orders.plant(who, grid, opts)
	opts = options(opts, { setting = true })
	if type(grid) ~= "number" then error("orders.plant: the place is a tile", 2) end
	local setting = opts.setting or 4
	if setting ~= 1 and setting ~= 2 and setting ~= 3 and setting ~= 4 then
		error("orders.plant: setting is a number from 1 to 4", 2)
	end
	local i, m = find(who)
	local before, log = changes.snapshot(), lines()
	local held = ja2.inventory(m.name).pockets[HAND]
	local item = held and held.item
	local function result(ok, why, message)
		return { ok = ok, why = why, message = message or said(log), item = item, setting = ok and setting or nil,
			changes = changes.diff(before) }
	end
	if not item then return result(false, "no_charge") end
	if math.abs(m.gridNo % 160 - grid % 160) > 1 or math.abs(m.gridNo // 160 - grid // 160) > 1 then
		return result(false, "too_far")
	end

	local why, text = take(i, m.name)
	if why then return result(false, why, text) end
	local cursor, x, y = aimAt(grid, { 0 }, function() return true end)
	if not cursor then return result(false, x and x.why ~= "" and x.why or "no_target") end
	if cursor.shape ~= "bomb" then
		ja2.click({ x = x, y = y }, { button = "right" })
		ja2.wait(700)
		cursor = ja2.cursor()
	end
	if cursor.why == "no_ap" then
		ja2.key("escape")
		return result(false, "no_ap")
	end
	if cursor.shape ~= "bomb" then
		ja2.key("escape")
		return result(false, "no_charge")
	end

	local function gone()
		local now = ja2.inventory(m.name).pockets[HAND]
		return not now or now.item ~= item
	end
	-- A click can do no more than bring him to his knees, or take aim in a turn.
	for _ = 1, 3 do
		ja2.click{ x = x, y = y }
		for _ = 1, 20 do
			ja2.wait(200)
			if ja2.state().messageBox or gone() then break end
		end
		if ja2.state().messageBox or gone() then break end
	end
	if ja2.state().messageBox then
		local number = { id = ("msgbox.%d"):format(setting) }
		if not ja2.exists(number) then return result(false, "message_box", ja2.state().messageBoxText) end
		ja2.click(number)
		for _ = 1, 10 do
			ja2.wait(200)
			if gone() then break end
		end
	end
	if not gone() then return result(false, "not_planted") end
	return result(true, "planted")
end

return orders
