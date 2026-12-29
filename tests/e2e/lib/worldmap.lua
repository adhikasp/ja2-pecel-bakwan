-- Shared steps for the world-map e2e (docs/plan/e2e-campaign-state.md, issue #69):
-- stage a campaign and land on the native strategic map, drive it by element id
-- (plot a route, run the clock, assign a merc), and read the result back through
-- ja2.state() / ja2.campaign(). Load with: local worldmap = require("lib.worldmap")
local campaign = require("lib.campaign")
local changes = require("lib.changes")

local worldmap = {}

-- Stage a campaign and land on the map screen. The default is Barry and Ivan in
-- A9 (ours), on squad 1, day 3, $60,000; spec overrides the ja2.debug("campaign")
-- fields (mercs and sectors replace the defaults when given). Staging clears the
-- "game just started" flag, so the map screen takes input without a landing.
function worldmap.staged(spec)
	spec = spec or {}
	campaign.newGame()
	local mercs = spec.mercs or {
		{ name = "Barry", sector = "A9", assignment = "squad", contract_days_left = 7 },
		{ name = "Ivan", sector = "A9", assignment = "squad", contract_days_left = 7 },
	}
	local sectors = { ["A9"] = { enemy = false } }
	for k, v in pairs(spec.sectors or {}) do sectors[k] = v end
	ja2.debug("campaign", {
		day = spec.day or 3, hour = spec.hour or 8, minute = spec.minute or 0,
		money = spec.money or 60000,
		mercs = mercs, sectors = sectors,
	})
	ja2.step(2)
	campaign.toMap()
	campaign.dismissHelp()
	return ja2.state()
end

function worldmap.vm() return ja2.viewModel("mapscreen") end

function worldmap.merc(name)
	for _, m in ipairs(ja2.state().mercs) do if m.name == name then return m end end
end

local function teamRow(name)
	for _, r in ipairs(worldmap.vm().team) do if r.name == name then return r end end
	error("no team row for " .. name)
end

-- The team row (gCharactersList line) of a merc: the number the element ids use.
function worldmap.line(name) return math.tointeger(teamRow(name).line) end

-- Skyrider's helicopter from ja2.state().vehicles.
function worldmap.helicopter()
	for _, v in ipairs(ja2.state().vehicles) do if v.helicopter then return v end end
end

-- What a merc carries, by internal item name, from ja2.campaign().
function worldmap.hasItem(name, item)
	for _, m in ipairs(ja2.campaign().mercs) do
		if m.name == name then
			for _, it in ipairs(m.items) do if it.item == item then return true end end
		end
	end
	return false
end

-- A line of the legacy popup boxes drawn as native menus, by text. A prefix match,
-- so "Squad 1" finds "Squad  1 ( 0/6 )" but not "Squad 10".
function worldmap.menuLine(text)
	for _, l in ipairs(worldmap.vm().mlines) do
		local t = l.text:gsub("%s+", " ")
		if t == text or (t:sub(1, #text) == text and not t:sub(#text + 1, #text + 1):match("%d")) then return l end
	end
end

-- Click a menu line, waiting for the submenu to open (menus appear a frame or two
-- after the line that opens them).
function worldmap.clickMenu(text, timeout)
	local l
	ja2.waitUntil(function() l = worldmap.menuLine(text) return l ~= nil end,
		timeout or 5000, "menu line " .. text)
	ja2.click{ id = "map.popup[" .. math.tointeger(l.box) .. "].line[" .. math.tointeger(l.line) .. "]" }
	ja2.waitIdle()
end

-- Close whatever menus are open, the innermost first: an open menu holds the clock.
function worldmap.closeMenus()
	local st = ja2.state()
	if st.messageBox then error("closeMenus: a message box is open: " .. tostring(st.messageBoxText), 2) end
	if ja2.exists{ id = "map.contract.cancel" } then
		ja2.click{ id = "map.contract.cancel" }
		ja2.waitIdle()
	end
	for _ = 1, 4 do
		local last
		for _, l in ipairs(worldmap.vm().mlines) do
			if l.text == "Cancel" and (not last or l.box >= last.box) then last = l end
		end
		if not last then return end
		ja2.click{ id = "map.popup[" .. math.tointeger(last.box) .. "].line[" .. math.tointeger(last.line) .. "]" }
		ja2.waitIdle()
	end
end

-- Several rows stay selected after a route for a squad, and the game gives an assignment or a route to all of them:
-- select this merc alone.
local function selectOnly(name)
	local line = worldmap.line(name)
	for _, row in ipairs(worldmap.vm().team) do
		if row.multi then
			ja2.click{ id = "map.team[" .. line .. "].name" }
			ja2.waitIdle()
			return
		end
	end
end

-- The assignment menu: click the cell, then one line per level
-- ("Doctor"; "Train", "Militia"; "Repair", "Items"; ...); "Squad 2" alone finds its own way through "On Duty". Returns
-- true and the assignment the merc has now, or false and the text of the box that came up instead (a refusal, which it
-- closes again, or a price to agree to, which stays open). With a line that cannot be chosen (a healthy merc as Patient)
-- or a level left out, it closes the menus and returns false with "not available: Patient" or "choose one: Items, ...";
-- the lines to choose from are then the third result, as a list.
function worldmap.assign(name, ...)
	worldmap.closeMenus()
	selectOnly(name)
	ja2.click{ id = "map.team[" .. worldmap.line(name) .. "].assignment" }
	ja2.waitIdle()
	local path = { ... }
	if path[1]:match("^Squad") then table.insert(path, 1, "On Duty") end
	local before = {}
	for _, text in ipairs(path) do
		local earlier = before
		before = {}
		for _, l in ipairs(worldmap.vm().mlines) do before[l.box] = true end
		-- A menu appears a frame or two after the click that opens it. Without the line it must not stay open: an open
		-- menu holds the clock.
		if not pcall(worldmap.clickMenu, text, 2000) then
			local lines = {}
			for _, l in ipairs(worldmap.vm().mlines) do
				if not earlier[l.box] and l.text ~= "Cancel" then lines[#lines + 1] = l.text end
			end
			worldmap.closeMenus()
			return false, ("no line %s in the menu: %s"):format(text, table.concat(lines, ", ")), lines
		end
	end
	local st = ja2.state()
	if st.messageBox then
		-- A refusal ("... doesn't have a medical kit.") has only OK, and the menu is still open behind it. A question
		-- (what training costs) stays for the caller to answer.
		if not ja2.exists{ id = "msgbox.yes" } and ja2.exists{ id = "msgbox.ok" } then
			ja2.click{ id = "msgbox.ok" }
			ja2.waitIdle()
			if not ja2.state().messageBox then worldmap.closeMenus() end
		end
		return false, st.messageBoxText
	end
	local lines, choices = worldmap.vm().mlines, {}
	if #lines == 0 then return true, worldmap.merc(name).assignmentName end
	for _, l in ipairs(lines) do
		if not before[l.box] and l.text ~= "Cancel" and not l.cls:find("shaded") then choices[#choices + 1] = l.text end
	end
	worldmap.closeMenus()
	if #choices > 0 then return false, "choose one: " .. table.concat(choices, ", "), choices end
	return false, "not available: " .. table.concat(path, ", ")
end

-- Dismiss the message or update box that is up, if any, and the box that asks who travels (a click on the sector
-- that is selected already opens it).
function worldmap.dismiss()
	if ja2.state().messageBox and ja2.exists{ id = "msgbox.ok" } then
		ja2.click{ id = "msgbox.ok" }
		ja2.waitIdle()
	end
	if worldmap.vm().update_open then
		ja2.click{ id = "map.update.stop" }
		ja2.waitIdle()
	end
	if worldmap.vm().modal == "move" then
		ja2.click{ id = "map.move.cancel" }
		ja2.waitIdle()
	end
end

-- An assignment update holds time until Continue, even if the selected rate
-- still says "60 min". Handle that first; otherwise use actual clock movement
-- to distinguish a running clock from interrupted time compression.
-- With @a stop, it leaves whatever holds the clock alone. An open sector inventory is closed: the clock refuses to run
-- beside it.
function worldmap.resume(stop)
	worldmap.closeStore()
	for _ = 1, 8 do
		if stop and worldmap.vm().update_open then return end
		local before = ja2.state().time.totalSeconds
		ja2.step(2)
		-- a battle or a box that came up meanwhile covers the clock's buttons
		if worldmap.blocker() then return end
		local vm = worldmap.vm()
		if vm.update_open then
			ja2.click{ id = "map.update.continue" }
		elseif ja2.state().time.totalSeconds > before then
			for _ = 1, 4 do
				vm = worldmap.vm()
				if vm.update_open or vm.rate == "60 min" then break end
				ja2.click{ id = "map.time.faster" }
				ja2.waitIdle()
			end
			if not worldmap.vm().update_open then return end
		elseif vm.paused then
			ja2.click{ id = "map.time.pause" }
		else
			ja2.click{ id = "map.time.faster" }
		end
		ja2.waitIdle()
	end
end

-- What holds the clock until the player answers it, as a reason and its details, or nil. (An assignment
-- update holds it too, but needs only its Continue: worldmap.resume clicks that.)
function worldmap.blocker()
	local s = ja2.state()
	if s.preBattle and s.preBattle.active then
		return "battle", { sector = s.preBattle.sector, text = "enemies met in " .. tostring(s.preBattle.sector) }
	end
	if s.messageBox then return "message_box", { text = s.messageBoxText } end
	if s.screen ~= "MAP_SCREEN" then return "screen", { text = s.screen } end
	local vm = worldmap.vm()
	-- The same panel stands there for a battle that is already being fought in a sector.
	if vm.pb_open then
		return "battle", { sector = vm.pb_sector, text = tostring(vm.pb_title) .. " in " .. tostring(vm.pb_sector) }
	end
	if vm.modal == "contract" and not vm.modal_esc then
		return "contract_offer", { text = (vm.modal_title .. " " .. (vm.modal_lead or "")):gsub("%s+$", "") }
	end
	if #vm.mlines > 0 then return "menu", { text = "a menu is open: " .. vm.mlines[1].text } end
	return nil
end

-- Wait for something, keeping the clock running: events (a confirmation, an
-- arrival) stop time along the way, so a wait re-resumes whenever it sees a pause.
-- When something that needs an answer holds the clock instead, it fails at once and says what.
function worldmap.waitFor(pred, timeout, what)
	what = what or "condition"
	if not worldmap.blocker() then worldmap.resume() end
	local held = 0
	ja2.waitUntil(function()
		if pred() then return true end
		local reason, about = worldmap.blocker()
		held = reason and held + 1 or 0
		if held >= 30 then error(("stopped before %s: %s (%s)"):format(what, reason, tostring(about.text)), 0) end
		if not reason and worldmap.vm().paused then worldmap.resume() end
		return false
	end, timeout or 60000, what)
end

-- Stop the clock, so nothing more happens while the caller looks at the report.
local function pause()
	if worldmap.blocker() then return end
	if not worldmap.vm().paused then
		ja2.click{ id = "map.time.pause" }
		ja2.waitIdle()
	end
end

-- Something in a list of changes that a player would stop the clock for.
local STOPS = { dead = "dead", left = "merc_left", sector_lost = "sector_lost", asleep = "too_tired" }

-- Run the clock until @a done(state) is true (or gives a reason of its own and its details) or something happens. The core of runHours and travel; the
-- reasons are listed at runHours.
local function run(done, reached)
	local before = changes.snapshot()
	local function report(reason, about)
		pause()
		local r = { reason = reason, changes = changes.diff(before) }
		for k, v in pairs(about or {}) do r[k] = v end
		return r
	end

	if worldmap.vm().update_open then -- one we stopped for last time
		ja2.click{ id = "map.update.continue" }
		ja2.waitIdle()
	end
	local last, still, polls = -1, 0, 0
	while true do
		local s = ja2.state()
		local over, details = done(s)
		if over then return report(type(over) == "string" and over or reached, details) end

		local reason, about = worldmap.blocker()
		if reason then return report(reason, about) end
		if worldmap.vm().update_open then return report("update", { text = worldmap.vm().update_title }) end

		-- The full comparison reads every sector: often enough at this pace is a few times an hour.
		polls = polls + 1
		if polls % 4 == 0 then
			local c = changes.find(changes.diff(before), "dead", "left", "sector_lost", "asleep")
			if c then return report(STOPS[c.kind], { text = c.text, merc = c.name, sector = c.sector }) end
		end

		if s.time.totalSeconds > last then
			last, still = s.time.totalSeconds, 0
		else
			still = still + 1
			if still >= 10 then return report("clock_stopped", { text = worldmap.vm().ui_message }) end
		end
		if worldmap.vm().paused or worldmap.vm().rate ~= "60 min" then worldmap.resume(true) end
		ja2.wait(100)
	end
end

-- Run the clock for h game hours at full compression, or until something happens (issue #457). Returns a
-- report { reason, changes, text }, with the clock stopped:
--
--     time            the hours are over
--     battle          enemies met: the pre-battle panel is up; `sector`
--     contract_offer  a contract runs out and its offer waits for an answer
--     message_box     a box waits for an answer; `text` is its question
--     menu            a menu of the map stands open, an assignment list or a contract: closeMenus() shuts it
--     update          an assignment finished; the next call goes on from it
--     too_tired       a merc went to sleep; `merc`
--     merc_left, dead `merc`
--     sector_lost     the enemy took a sector of ours; `sector`
--     screen          the game left the map; `text` is the screen's name
--     clock_stopped   the clock does not move, and none of the above says why
--
-- `changes` lists what happened meanwhile (lib/changes.lua). A script that only wants the time to pass gives
-- { stop = false }: whatever box pops up on the way (an assignment finished, a contract update) is dismissed.
function worldmap.runHours(h, opts)
	if opts and opts.stop == false then
		local before = changes.snapshot()
		for _ = 1, h do
			worldmap.resume()
			ja2.wait(1000)
			worldmap.dismiss()
		end
		worldmap.resume()
		return { reason = "time", changes = changes.diff(before) }
	end
	local finish = ja2.state().time.totalMinutes + h * 60
	return run(function(s) return s.time.totalMinutes >= finish end, "time")
end

-- The sectors where the map shows an enemy, { [sector] = "?" or the count }: what a
-- player sees with the TEAMS filter on (it is switched on for it).
function worldmap.enemies()
	local st = ja2.state()
	if st.messageBox then error("enemies: a message box is open: " .. tostring(st.messageBoxText), 2) end
	if worldmap.vm().update_open then
		ja2.click{ id = "map.update.stop" }
		ja2.waitIdle()
	end
	if not worldmap.vm().f_teams then ja2.click{ id = "map.filter.teams" } ja2.waitIdle() end
	local seen = {}
	for _, s in ipairs(worldmap.vm().sectors) do
		if s.enemy ~= "" then seen[s.code] = s.enemy end
	end
	return seen
end

-- Open the inventory page of a visited sector. An item on the cursor (nothing on
-- the map shows it) would keep the page on its own sector, so that is an error.
local function openStore(sector)
	local held = ja2.inventory(ja2.state().mercs[1].name).hand
	if held then error("cannot open " .. sector .. ": " .. held.name .. " is on the cursor", 3) end
	worldmap.closeStore()
	-- With the ITEMS filter on, a click on the sector opens its page; with TEAMS it
	-- would pick the mercs there up instead.
	if not worldmap.vm().f_items then ja2.click{ id = "map.filter.items" } ja2.waitIdle() end
	ja2.click{ id = "map.sector[" .. sector .. "]" }
	ja2.waitIdle()
	if not worldmap.vm().pool_open then ja2.click{ id = "map.sector.inventory" } end
	-- not worldmap.waitFor: that runs the clock
	ja2.waitUntil(function() return worldmap.vm().pool_open end, 5000, "the sector inventory of " .. sector)
	local shown = worldmap.vm().s_code
	if shown ~= sector then
		worldmap.closeStore()
		error("the inventory opened on " .. tostring(shown) .. ", not " .. sector, 3)
	end
end

-- Close the sector inventory page, if it is open.
function worldmap.closeStore()
	if not worldmap.vm().pool_open then return end
	ja2.click{ id = "map.inv.done" }
	if pcall(ja2.waitUntil, function() return not worldmap.vm().pool_open end, 5000) then return end
	-- With an item in hand the page stays.
	for _, m in ipairs(ja2.state().mercs) do
		local held = ja2.inventory(m.name).hand
		if held then error("the sector inventory stays open: " .. held.name .. " is on the cursor", 0) end
	end
	error("the sector inventory stays open", 0)
end

-- What lies in a visited sector, read from its inventory page: a list of
-- { item, name, count, condition, reachable }. The page is closed again.
function worldmap.store(sector)
	openStore(sector)
	local list = {}
	for _, p in ipairs(ja2.stock().piles or {}) do
		list[#list + 1] = { item = p.internalName, name = p.name, count = p.count, condition = p.condition, reachable = p.reachable }
	end
	worldmap.closeStore()
	return list
end

-- Have a merc take items from the sector he stands in: every pile whose internal
-- name is in @a items ({ "M870", "CLIP12G_7" }). To leave some for the others, name the number of piles
-- ({ KEVLAR_HELMET = 1, "CANTEEN" }); those in the best condition go first. Returns what he has more of now,
-- { [item] = count }: less than the pile when his pockets are full. When that is nothing, also returns why.
function worldmap.takeItems(name, items)
	local wanted, had = {}, {}
	for k, v in pairs(items) do
		if type(k) == "number" then wanted[v] = math.huge else wanted[k] = v end
	end
	local function carried()
		local sum = {}
		for _, o in pairs(ja2.inventory(name).pockets) do sum[o.item] = (sum[o.item] or 0) + o.count end
		return sum
	end
	had = carried()
	openStore(worldmap.merc(name).sector)
	ja2.click{ id = "map.team[" .. worldmap.line(name) .. "].name" }
	ja2.waitIdle()
	if not worldmap.vm().gear_open then
		ja2.key("return")
		ja2.waitUntil(function() return worldmap.vm().gear_open end, 5000, name .. "'s gear")
	end
	-- Opening the gear can put the sector's page away behind its button.
	ja2.wait(300)
	if ja2.exists{ id = "map.inv.openpool" } then ja2.click{ id = "map.inv.openpool" } end
	ja2.waitUntil(function() return ja2.exists{ id = "map.inv.take" } end, 5000, "the sector inventory beside the gear")
	local marked, piles = 0, {}
	for _, p in ipairs(ja2.stock().piles or {}) do
		if wanted[p.internalName] and p.reachable then piles[#piles + 1] = p end
	end
	table.sort(piles, function(a, b)
		if a.condition ~= b.condition then return a.condition > b.condition end
		return a.index < b.index
	end)
	for _, p in ipairs(piles) do
		if wanted[p.internalName] > 0 then
			wanted[p.internalName] = wanted[p.internalName] - 1
			ja2.stockOp("mark", tostring(p.index))
			marked = marked + 1
		end
	end
	if marked > 0 then
		ja2.waitIdle()
		ja2.click{ id = "map.inv.take" }
		ja2.waitIdle()
	end
	worldmap.closeStore()
	local got = {}
	for item, count in pairs(carried()) do
		if count > (had[item] or 0) then got[item] = count - (had[item] or 0) end
	end
	-- Without a vest, belt or pack most things do not fit; the game then leaves them lying.
	if marked == 0 then return got, "nothing of that lies within reach" end
	if next(got) == nil then return got, "nothing of that fits " .. name end
	return got
end

-- Open the gear of merc @a name on the map.
local function openGear(name)
	ja2.click{ id = ("map.team[%d].name"):format(worldmap.line(name)) }
	ja2.waitIdle()
	if not worldmap.vm().gear_open then
		ja2.key("return")
		ja2.waitIdle()
	end
end

-- Put the item on the cursor away with merc @a name: into slot @a slot, or when it does not go in there (unless
-- @a only), into the first free pocket that takes it. True when the cursor is empty afterwards.
local function stow(name, slot, only)
	openGear(name)
	local try = { slot }
	for s = 10, only and 9 or 21 do try[#try + 1] = s end
	for i, s in ipairs(try) do
		if not ja2.inventory(name).hand then return true end
		-- Only free pockets after the first: a click on a full one would swap.
		if i == 1 or not ja2.inventory(name).pockets[s] then
			ja2.click{ id = ("map.inv.slot[%d]"):format(s) }
			ja2.waitIdle()
		end
	end
	return not ja2.inventory(name).hand
end

-- A pocket's content in one line, to see whether anything about it changed.
local function content(o)
	if not o then return "" end
	local parts = { o.item, tostring(o.count), tostring(o.status), tostring(o.ammo), tostring(o.clip) }
	for _, a in ipairs(o.attach) do parts[#parts + 1] = a end
	table.sort(parts)
	return table.concat(parts, " ")
end

-- Pass one item on the map, as a player does it by hand: out of slot @a slot of merc @a from into slot @a toSlot of
-- merc @a to, both in one sector (slots as the keys of ja2.inventory(name).pockets). A magazine passed onto its gun
-- is loaded, an attachment is fixed onto the item in @a toSlot. What was there, or the part of a stack that found no
-- room, comes to the cursor and goes back into @a slot (or a free pocket of @a from). Two stacks change places whole.
-- Returns the item's name and how many went over, or nil and the reason (the pocket is too small, @a slot was
-- empty, or what lies in @a toSlot does not go into @a slot), and then the item is back with @a from. The cursor is empty afterwards; if not, the reason says so.
function worldmap.passItem(from, slot, to, toSlot)
	-- Checked before anything is picked up: a wrong call must not leave the item on the cursor.
	if type(slot) ~= "number" or type(toSlot) ~= "number" then
		error("worldmap.passItem(from, slot, to, toSlot) needs both slots as numbers", 2)
	end
	local id = "map.inv.slot[%d]"
	local item = ja2.inventory(from).pockets[slot]
	if not item then return nil, "nothing in slot " .. slot end
	worldmap.open()
	worldmap.closeMenus() -- it would cover the lower pockets
	worldmap.closeStore()
	if ja2.inventory(from).hand then return nil, ja2.inventory(from).hand.name .. " is on the cursor already" end
	openGear(from)
	ja2.click{ id = id:format(slot) }
	ja2.waitIdle()
	local picked = ja2.inventory(from).hand
	if not picked then return nil, item.name .. " does not come out of slot " .. slot end
	openGear(to)
	-- With something on the cursor the game only turns to a merc who may take it. Otherwise the panel still shows
	-- @a from, and a click would put the item into a slot of theirs.
	if not teamRow(to).selected then
		local back = stow(from, slot)
		ja2.key("return")
		ja2.waitIdle()
		if not back then return nil, item.name .. " is still on the cursor: " .. from .. " has no pocket for it" end
		return nil, ("the game does not let %s take things from %s now: enemies in the sector, or not in one place"):format(to, from)
	end
	local before = content(ja2.inventory(to).pockets[toSlot])
	ja2.click{ id = id:format(toSlot) }
	ja2.waitIdle()
	-- An attachment opens the item's description, and goes into one of the places there.
	if worldmap.vm().desc_open then
		for n = 0, 3 do
			local at = { id = ("map.desc.attach[%d]"):format(n) }
			if not ja2.inventory(to).hand then break end
			if ja2.exists(at) then
				ja2.click(at)
				ja2.waitIdle()
			end
		end
		ja2.click{ id = "map.desc.done" }
		ja2.waitIdle()
	end
	local said = worldmap.vm().ui_message or ""
	local held = ja2.inventory(to).hand
	local after = content(ja2.inventory(to).pockets[toSlot])
	-- A click takes one item of a stack, or all of it: count what was on the cursor.
	local moved = picked.count - (held and held.item == item.item and held.count or 0)
	if moved <= 0 and after ~= before then moved = picked.count end -- the same kind of item, swapped
	local clean = not held
	if held and held.item ~= item.item and not stow(from, slot, true) then
		local rest = ja2.inventory(from).hand
		openGear(to)
		ja2.click{ id = id:format(toSlot) }
		ja2.waitIdle()
		if rest and rest.item == item.item then
			-- A click takes one item of a stack. What came out lies in @a slot now, and the rest of the stack
			-- came to the cursor for it: that went after the first one.
			local left = ja2.inventory(to).hand
			moved = item.count - (left and left.count or 0)
			clean = not left
		else
			-- What came out for it has no place there: they are changed back.
			said = held.name .. " would come out for it, and does not go into slot " .. slot .. " of " .. from
			moved = 0
		end
	end
	clean = clean or stow(from, slot)
	ja2.key("return")
	ja2.waitIdle()
	if not clean then
		return nil, ja2.inventory(from).hand.name .. " is still on the cursor: " .. from .. " has no pocket for it"
	end
	if moved <= 0 or after == before then
		return nil, said ~= "" and said or ("%s does not go into slot %d of %s"):format(item.name, toSlot, to)
	end
	return item.name, moved
end

-- Lay what merc @a name carries in @a slots (one slot or a list) down in the sector they stand in: into the sector
-- inventory, where takeItems finds it. Returns the item names; or nil, the reason
-- and the names of those that went down before it, with nothing left on the cursor.
function worldmap.putDown(name, slots)
	if type(slots) == "number" then slots = { slots } end
	if type(slots) ~= "table" then error("worldmap.putDown(name, slots) needs a slot or a list of slots", 2) end
	worldmap.open()
	local row = teamRow(name)
	if row.location:find("[()]") then return nil, name .. " is between two sectors" end
	openStore(row.location)
	openGear(name)
	-- An item let go over a pile changes places with it. A search that finds nothing leaves only empty grid.
	local function search(text)
		ja2.click{ id = "map.inv.search" }
		ja2.key("backspace", #worldmap.vm().pool_query)
		if text ~= "" then ja2.type(text) end
		ja2.key("enter")
		ja2.waitIdle()
	end
	search("zzz")
	local done, why = {}, nil
	for _, slot in ipairs(slots) do
		local item = ja2.inventory(name).pockets[slot]
		if not item then why = "nothing in slot " .. slot break end
		-- A click takes one item of a stack.
		repeat
			ja2.click{ id = ("map.inv.slot[%d]"):format(slot) }
			ja2.waitIdle()
			if not ja2.inventory(name).hand then why = item.name .. " does not come out of slot " .. slot break end
			ja2.click{ id = "map.inv.grid" }
			ja2.waitIdle()
			if ja2.inventory(name).hand then
				stow(name, slot)
				why = item.name .. " does not go into the sector inventory"
				break
			end
		until not ja2.inventory(name).pockets[slot]
		if why then break end
		done[#done + 1] = item.name
	end
	search("")
	worldmap.closeStore()
	if why then return nil, why, done end
	return done
end

-- Open a merc's contract menu on the map. Returns true, or nil and the reason.
local function contractMenu(name)
	local open, up = worldmap.open()
	if not open then return nil, "the map does not open: " .. tostring(up) end
	worldmap.dismiss()
	worldmap.closeMenus()
	ja2.click{ id = ("map.team[%d].name"):format(worldmap.line(name)) }
	ja2.waitIdle()
	if not ja2.exists{ id = "map.merc.contract" } then return nil, "no contract" end
	ja2.click{ id = "map.merc.contract" }
	if not pcall(ja2.waitUntil, function() return ja2.exists{ id = "map.contract.cancel" } end, 5000) then
		return nil, "no contract menu"
	end
	return true
end

local function leaveContractMenu()
	ja2.click{ id = "map.contract.cancel" }
	ja2.waitIdle()
end

-- What a merc's contract menu on the map offers: a list of { label, price, id }, price in dollars. Empty when he has
-- none (a merc who works for free). With @a offer, a label of the menu such as "Offer One Week", take it: returns
-- the price paid, or nil and the reason, with nothing bought.
function worldmap.contract(name, offer, max)
	local open, why = contractMenu(name)
	if not open then
		if offer then return nil, why end
		return {}, why
	end
	local list = {}
	for _, row in ipairs(worldmap.vm().modal_rows) do
		if row.kind == "offer" then
			local price = tonumber((row.price:gsub("[^%d]", "")))
			list[#list + 1] = { label = row.label, price = price, id = ("map.contract.line[%d]"):format(row.line) }
		end
	end
	local leave = leaveContractMenu
	if not offer then
		leave()
		return list
	end
	for _, o in ipairs(list) do
		if o.label == offer then
			local before = ja2.state().money
			local most = math.min(max or before, before)
			if o.price > most then
				leave()
				return nil, ("%s costs $%d, of $%d"):format(offer, o.price, most)
			end
			ja2.click{ id = o.id }
			ja2.waitIdle()
			local paid = before - ja2.state().money
			if paid > 0 then return paid end
			local said = ja2.state().messageBoxText
			local last = ja2.messages()
			last = last[#last]
			if not said and ja2.exists{ id = "map.contract.cancel" } then leave() end
			return nil, said or ("nothing was paid; last message: " .. tostring(last and last.text or last))
		end
	end
	leave()
	return nil, "no such offer: " .. offer
end

-- Send a merc home for good, through "Dismiss" in the contract menu. @a gear is where the equipment goes: nil for the
-- sector the merc is in, or the short name of the other sector the game offers ("B13"). Returns the sector the
-- equipment went to and the money that came back (a medical deposit), or nil and the reason: with the merc still on the
-- team, except when the sector is not one of those offered - then the game's question is left open, as there is no way
-- back from it.
function worldmap.fire(name, gear)
	local open, why = contractMenu(name)
	if not open then return nil, why end
	local line
	for _, row in ipairs(worldmap.vm().modal_rows) do
		if row.kind == "dismiss" then line = not row.cls:find("disabled", 1, true) and row.line or nil end
	end
	if not line then
		leaveContractMenu()
		return nil, "the game does not let " .. name .. " go now"
	end
	local before = ja2.state().money
	ja2.click{ id = ("map.contract.line[%d]"):format(line) }
	if not pcall(ja2.waitUntil, function() return ja2.exists{ id = "msgbox.yes" } end, 5000) then
		return nil, "the game does not ask whether it is sure: " .. tostring(ja2.state().messageBoxText)
	end
	ja2.click{ id = "msgbox.yes" }
	-- The merc may have something to say first.
	if not pcall(ja2.waitUntil, function()
		return ja2.exists{ id = "msgbox.button1" } or ja2.exists{ id = "msgbox.ok" }
	end, 30000) then
		return nil, "the game does not say where the equipment goes: " .. tostring(ja2.state().messageBoxText)
	end
	local here = worldmap.merc(name).sector
	local offered = {}
	if ja2.exists{ id = "msgbox.button1" } then
		-- Two buttons: the sector the merc is in, and the airport's (or the one the campaign started in).
		offered[here] = "msgbox.button1"
		offered[ja2.find{ id = "msgbox.button2" }.text] = "msgbox.button2"
	else
		offered[here] = "msgbox.ok"
	end
	local button = offered[gear or here]
	if not button then return nil, ("%s is not offered: %s"):format(gear, ja2.state().messageBoxText) end
	ja2.click{ id = button }
	if not pcall(ja2.waitUntil, function() return not worldmap.merc(name) end, 10000) then
		return nil, name .. " is still on the team: " .. tostring(ja2.state().messageBoxText)
	end
	ja2.waitIdle()
	return gear or here, ja2.state().money - before
end

-- Open the map screen from the tactical screen or the laptop. True when it is open, else false and the
-- reason: the screen that is up, or who holds an item on the cursor (that blocks the map key).
function worldmap.open()
	for _ = 1, 3 do
		local screen = ja2.state().screen
		if screen == "MAP_SCREEN" then return true end
		if screen == "LAPTOP_SCREEN" then
			ja2.click{ id = "laptop.tomap" }
		else
			if ja2.viewModel("tactical").detail then
				ja2.key("`")
				ja2.waitIdle()
			end
			ja2.key("m")
		end
		pcall(ja2.waitUntil, function() return ja2.state().screen == "MAP_SCREEN" end, 5000)
	end
	if ja2.state().screen == "MAP_SCREEN" then return true end
	for _, m in ipairs(ja2.state().mercs) do
		local held = ja2.inventory(m.name).hand
		if held then return false, m.name .. " holds " .. held.name .. " on the cursor" end
	end
	return false, ja2.state().screen
end

-- Into the battle of the panel that is up.
local function enterBattle()
	if not ja2.exists{ id = "map.pb.enter" } then return false, "this battle cannot be entered" end
	ja2.click{ id = "map.pb.enter" }
	pcall(ja2.waitUntil, function() return ja2.state().screen ~= "MAP_SCREEN" end, 20000)
	return ja2.state().screen == "GAME_SCREEN", ja2.state().screen
end

-- Go from the map to the tactical screen, to the sector merc @a name stands in. When a battle waits for an answer or is
-- being fought, the panel is all there is to click: this goes into that battle. Returns true, or false and the screen.
function worldmap.enter(name)
	if ja2.state().screen == "MAP_SCREEN" and worldmap.vm().pb_open then return enterBattle() end
	worldmap.open()
	worldmap.closeStore()
	ja2.click{ id = ("map.team[%d].name"):format(worldmap.line(name)) }
	ja2.waitIdle()
	ja2.click{ id = ("map.sector[%s]"):format(worldmap.merc(name).sector) }
	ja2.waitIdle()
	if ja2.exists{ id = "map.move.cancel" } then -- a click on the sector that was selected already
		ja2.click{ id = "map.move.cancel" }
		ja2.waitIdle()
	end
	-- With enemies in that sector the click on it brings the battle panel up.
	if worldmap.vm().pb_open then return enterBattle() end
	worldmap.closeStore()
	ja2.click{ id = "map.tactical" }
	pcall(ja2.waitUntil, function() return ja2.state().screen == "GAME_SCREEN" end, 20000)
	return ja2.state().screen == "GAME_SCREEN", ja2.state().screen
end

-- Is everyone on foot (nobody between sectors)?
function worldmap.landed()
	for _, m in ipairs(ja2.state().mercs) do if m.betweenSectors then return false end end
	return true
end

function worldmap.waitLanded(timeout)
	worldmap.waitFor(worldmap.landed, timeout or 60000, "the squad to arrive")
end

-- The sector where hired mercs land: where the landing mark stands. Needs the airspace view.
function worldmap.landingSector()
	local vm = worldmap.vm()
	if not vm.arrive_on then return nil end
	local left, top = tostring(vm.arrive_style):match("left: ([%d.]+)%%; top: ([%d.]+)%%")
	return string.char(65 + math.floor(top * 16 / 100)) .. math.floor(left * 16 / 100) + 1
end

-- Move that landing point to `sector`, as a player does: the airspace view, a click on the mark, a click on the
-- new sector. Mercs already on their way land there too. Returns what the game says; fails when the game refuses
-- the sector (enemy airspace).
function worldmap.landAt(sector)
	if not worldmap.vm().f_airspace then
		ja2.click{ id = "map.filter.airspace" }
		ja2.waitIdle()
	end
	local from = worldmap.landingSector()
	if from == sector then return "already lands in " .. sector end
	-- A hint that is still up takes the first click.
	if (worldmap.vm().ui_message or "") ~= "" then
		ja2.click{ id = "map.sector[" .. tostring(from) .. "]" }
		ja2.waitIdle()
	end
	if (worldmap.vm().banner or "") == "" then
		ja2.click{ id = "map.sector[" .. tostring(from) .. "]" }
		ja2.waitIdle()
	end
	-- With the helicopter parked there the game asks which of the two is meant: Skyrider (1) or the landing point (2).
	if ja2.state().messageBox and ja2.exists{ id = "msgbox.button2" } then
		ja2.click{ id = "msgbox.button2" }
		ja2.waitIdle()
	end
	if (worldmap.vm().banner or "") == "" then error("a click on the landing mark in " .. tostring(from) .. " did nothing", 0) end
	ja2.click{ id = "map.sector[" .. sector .. "]" }
	ja2.waitIdle()
	local vm = worldmap.vm()
	if (vm.banner or "") ~= "" then
		ja2.key("escape")
		ja2.waitIdle()
		error(("cannot move the landing point to %s: %s"):format(sector, tostring(vm.ui_message)), 0)
	end
	-- The confirmation stays up and would take the next click on the map: close it.
	if (vm.ui_message or "") ~= "" then
		ja2.click{ id = "map.sector[" .. sector .. "]" }
		ja2.waitIdle()
	end
	return vm.ui_message
end

-- Plot a route from the merc's destination cell to a sector and confirm it:
-- click the cell, click the sector (temporary route), click it again (confirm).
-- A route the merc already has is cancelled first (a right click on the cell, which also turns back a squad that is
-- between two sectors): the game itself appends the new sector to it. {append = true} keeps it, to go by way of
-- chosen sectors.
-- Fails when the merc's destination is not that sector afterwards, with what the game said.
function worldmap.plot(name, sector, opts)
	local reason, about = worldmap.blocker()
	if reason then error(("cannot plot a route for %s: %s (%s)"):format(name, reason, tostring(about.text)), 0) end
	-- The sector's inventory lies over the map, and in the airspace view a click plots for the helicopter.
	worldmap.closeStore()
	if worldmap.vm().f_airspace then
		ja2.click{ id = "map.filter.airspace" }
		ja2.waitIdle()
	end
	local before = ja2.messages()
	-- While a map hint is up (the last route's confirmation is one), a click on the map only closes it.
	for _ = 1, 3 do
		if (worldmap.vm().ui_message or "") == "" then break end
		ja2.click{ id = "map.sector[" .. sector .. "]" }
		ja2.waitIdle()
	end

	selectOnly(name)
	local cell = { id = "map.team[" .. worldmap.line(name) .. "].destination" }
	if not (opts and opts.append) and #(worldmap.merc(name).path or {}) > 0 then
		local old = table.concat(worldmap.merc(name).path, " ")
		ja2.click(cell, { button = "right" })
		ja2.waitIdle()
		-- Plotting on would add the new sector to the old route: he would go there first.
		if old:find(" ") and table.concat(worldmap.merc(name).path or {}, " ") == old then
			error(("cannot cancel the route %s of %s: %s"):format(old, name, tostring(worldmap.vm().ui_message)), 0)
		end
		-- "Travel route canceled." is a map hint too: it takes the next click on the map.
		for _ = 1, 3 do
			if (worldmap.vm().ui_message or "") == "" then break end
			ja2.click{ id = "map.sector[" .. sector .. "]" }
			ja2.waitIdle()
		end
	end
	ja2.click(cell)
	ja2.waitIdle()
	-- The destination shows the sector from the first click on, but the squad only goes once plotting is over.
	-- A box over the middle of the cell takes the click that should confirm: then try the cell's corners.
	local id = "map.sector[" .. sector .. "]"
	for i, at in ipairs{ { 0.5, 0.5 }, { 0.5, 0.5 }, { 0.1, 0.9 }, { 0.1, 0.1 } } do
		if worldmap.blocker() or (i > 1 and (worldmap.vm().banner or "") == "") then break end
		local cell = ja2.find{ id = id }
		if i <= 2 then ja2.click{ id = id }
		else ja2.click(math.floor(cell.x + cell.w * at[1]), math.floor(cell.y + cell.h * at[2])) end
		ja2.waitIdle()
	end

	local merc = worldmap.merc(name)
	local confirmed = worldmap.blocker() or (worldmap.vm().banner or "") == ""
	if merc.destination == sector and confirmed then return merc end
	local said = {}
	local s = ja2.state()
	if s.messageBox then said[#said + 1] = s.messageBoxText end
	if (worldmap.vm().ui_message or "") ~= "" then said[#said + 1] = worldmap.vm().ui_message end
	for _, line in ipairs(changes.newMessages(before, ja2.messages())) do said[#said + 1] = line end
	-- Still plotting: give it up. Escape first ends a hint or somebody talking.
	for _ = 1, 4 do
		if s.messageBox or (worldmap.vm().banner or "") == "" then break end
		ja2.key("escape")
		ja2.waitIdle()
	end
	error(("no route for %s to %s: the destination is %s%s. %s"):format(name, sector, tostring(merc.destination),
		confirmed and "" or ", never confirmed",
		#said > 0 and "The game says: " .. table.concat(said, " / ") or "The game gives no reason."), 0)
end

-- Plot a route and run the clock until the merc is there or something happens on the way. Returns a report as
-- worldmap.runHours does, with the merc's state as `merc_state` and two more reasons: "arrived", and
-- "route_lost" when the merc stands still with no route to that sector. After a stop, calling it again goes on
-- along the route.
function worldmap.travel(name, sector)
	local merc = worldmap.merc(name)
	if not merc then error("no merc " .. name .. " on the team", 0) end
	local plotting = (worldmap.vm().banner or "") ~= ""
	-- With a battle or a box up no route can be plotted: the run below reports it.
	if not worldmap.blocker() and merc.sector ~= sector and (merc.destination ~= sector or plotting) then
		worldmap.plot(name, sector)
	end
	local idle = 0
	local report = run(function(s)
		for _, m in ipairs(s.mercs) do
			if m.name == name then
				if m.sector == sector and not m.betweenSectors then return true end
				idle = (m.betweenSectors or worldmap.merc(name).destination == sector) and 0 or idle + 1
				if idle >= 5 then return "route_lost", { text = name .. " stays in " .. tostring(m.sector) } end
			end
		end
		return false
	end, "arrived")
	report.merc_state = worldmap.merc(name)
	return report
end

return worldmap
