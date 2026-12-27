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

-- The team row (gCharactersList line) of a merc: the number the element ids use.
function worldmap.line(name)
	for _, r in ipairs(worldmap.vm().team) do if r.name == name then return math.tointeger(r.line) end end
	error("no team row for " .. name)
end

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

-- The assignment menu: click the cell, then one line per level
-- ("Doctor", "On Duty", "Squad 2", "Train", "Practice", ...).
function worldmap.assign(name, ...)
	ja2.click{ id = "map.team[" .. worldmap.line(name) .. "].assignment" }
	ja2.waitIdle()
	for _, text in ipairs({ ... }) do worldmap.clickMenu(text) end
end

-- Dismiss the message or update box that is up, if any.
function worldmap.dismiss()
	if ja2.state().messageBox and ja2.exists{ id = "msgbox.ok" } then
		ja2.click{ id = "msgbox.ok" }
		ja2.waitIdle()
	end
	if worldmap.vm().update_open then
		ja2.click{ id = "map.update.stop" }
		ja2.waitIdle()
	end
end

-- An assignment update holds time until Continue, even if the selected rate
-- still says "60 min". Handle that first; otherwise use actual clock movement
-- to distinguish a running clock from interrupted time compression.
-- With @a stop, it leaves whatever holds the clock alone.
function worldmap.resume(stop)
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
	if vm.modal == "contract" and not vm.modal_esc then
		return "contract_offer", { text = (vm.modal_title .. " " .. (vm.modal_lead or "")):gsub("%s+$", "") }
	end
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

-- Run the clock until @a done(state) is true or something happens. The core of runHours and travel; the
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
		if done(s) then return report(reached) end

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

-- Is everyone on foot (nobody between sectors)?
function worldmap.landed()
	for _, m in ipairs(ja2.state().mercs) do if m.betweenSectors then return false end end
	return true
end

function worldmap.waitLanded(timeout)
	worldmap.waitFor(worldmap.landed, timeout or 60000, "the squad to arrive")
end

-- Plot a route from the merc's destination cell to a sector and confirm it:
-- click the cell, click the sector (temporary route), click it again (confirm).
-- Fails when the merc's destination is not that sector afterwards, with what the game said.
function worldmap.plot(name, sector)
	local reason, about = worldmap.blocker()
	if reason then error(("cannot plot a route for %s: %s (%s)"):format(name, reason, tostring(about.text)), 0) end
	local before = ja2.messages()
	-- While a map hint is up (the last route's confirmation is one), a click on the map only closes it.
	for _ = 1, 3 do
		if (worldmap.vm().ui_message or "") == "" then break end
		ja2.click{ id = "map.sector[" .. sector .. "]" }
		ja2.waitIdle()
	end

	ja2.click{ id = "map.team[" .. worldmap.line(name) .. "].destination" }
	ja2.waitIdle()
	for _ = 1, 2 do
		if worldmap.blocker() then break end
		ja2.click{ id = "map.sector[" .. sector .. "]" }
		ja2.waitIdle()
	end

	local merc = worldmap.merc(name)
	if merc.destination == sector then return merc end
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
	error(("no route for %s to %s: the destination is %s. %s"):format(name, sector, tostring(merc.destination),
		#said > 0 and "The game says: " .. table.concat(said, " / ") or "The game gives no reason."), 0)
end

-- Plot a route and run the clock until the merc is there or something happens on the way. Returns a report as
-- worldmap.runHours does, with the merc's state as `merc_state` and one more reason, "arrived". After a stop,
-- calling it again goes on along the route.
function worldmap.travel(name, sector)
	local merc = worldmap.merc(name)
	if not merc then error("no merc " .. name .. " on the team", 0) end
	-- With a battle or a box up no route can be plotted: the run below reports it.
	if not worldmap.blocker() and merc.sector ~= sector and merc.destination ~= sector then worldmap.plot(name, sector) end
	local report = run(function(s)
		for _, m in ipairs(s.mercs) do
			if m.name == name then return m.sector == sector and not m.betweenSectors end
		end
		return false
	end, "arrived")
	report.merc_state = worldmap.merc(name)
	return report
end

return worldmap
