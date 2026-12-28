-- Hiring at A.I.M. through the laptop, as a player does it.
--
--   local aim = dofile("tests/e2e/lib/aim.lua")
--   aim.list()                         every member: name, status, fees, deposit, gear
--   aim.hire("Steroid", "week", true)  call, take a week with the gear, pay

local aim = {}

local lengths = { day = 0, week = 1, ["two weeks"] = 2 }

local function page() return ja2.viewModel("laptop") end

-- Waits until test() holds; false after `ms`.
local function waitFor(test, ms)
	for _ = 1, (ms or 10000) // 200 do
		if test() then return true end
		ja2.wait(200)
	end
	return test()
end

-- "$1,115" -> 1115
local function dollars(text) return tonumber((tostring(text or ""):gsub("[^%d]", ""))) or 0 end

-- Opens the page of the first member, from the map or from anywhere in the laptop.
local function openMember()
	if ja2.state().screen ~= "LAPTOP_SCREEN" then
		ja2.key("l")
		assert(waitFor(function() return ja2.state().screen == "LAPTOP_SCREEN" end), "the laptop did not open")
		ja2.waitIdle()
	end
	if ja2.exists{ id = "aim.member.next" } then return end
	if not ja2.exists{ id = "web.bookmark.aim" } then
		ja2.click{ id = "laptop.app.web" }
		assert(waitFor(function() return ja2.exists{ id = "web.bookmark.aim" } end), "the web browser did not open")
	end
	ja2.click{ id = "web.bookmark.aim" }
	assert(waitFor(function() return ja2.exists{ id = "aim.nav.members" } end), "the A.I.M. site did not open")
	ja2.click{ id = "aim.nav.members" }
	ja2.wait(800)
	for _, e in ipairs(ja2.ui()) do
		if e.id and e.id:find("^aim%.member%[") then ja2.click{ id = e.id } break end
	end
	assert(waitFor(function() return ja2.exists{ id = "aim.member.next" } end), "no member page opened")
end

local function nextMember()
	local before = page().am_name
	ja2.click{ id = "aim.member.next" }
	return waitFor(function() return page().am_name ~= before end, 3000)
end

-- Every member once: { name, status ("" = free), day, week, gear, deposit, items = {names} }.
function aim.list()
	openMember()
	local list, seen = {}, {}
	while not seen[page().am_name] do
		local p = page()
		seen[p.am_name] = true
		local items = {}
		for _, item in ipairs(p.am_gear) do items[#items + 1] = item.title .. (item.value or "") end
		list[#list + 1] = { name = p.am_name, status = p.am_status, day = dollars(p.am_fee1), week = dollars(p.am_fee7),
			gear = dollars(p.am_gear_cost), deposit = dollars(p.am_medical), items = items }
		if not nextMember() then break end
	end
	return list
end

-- Hires `name` for "day", "week" or "two weeks", with the gear unless gear is false.
-- Returns { total, after, arrival } (dollars, and the text that says where and when), or nil and the reason; nothing is paid then.
function aim.hire(name, length, gear)
	local index = assert(lengths[length], "length: day, week or two weeks")
	openMember()
	local first = page().am_name
	while page().am_name ~= name do
		if not nextMember() or page().am_name == first then return nil, "no member called " .. name end
	end
	if page().am_status ~= "" then return nil, name .. ": " .. page().am_status end

	ja2.click{ id = "aim.contact" }
	-- the hire button comes when the merc has answered; an answering machine never offers it
	if not waitFor(function() return ja2.exists{ id = "aim.hire.tohire" } end, 20000) then
		return nil, name .. " did not answer"
	end
	ja2.click{ id = "aim.hire.tohire" }
	if not waitFor(function() return ja2.exists{ id = "aim.hire.transfer" } end, 20000) then
		return nil, name .. " refused: " .. tostring(page().hire_quote)
	end
	ja2.click{ id = "aim.hire.length[" .. index .. "]" }
	ja2.click{ id = gear == false and "aim.hire.gear.none" or "aim.hire.gear.buy" }
	ja2.wait(300)
	local p = page()
	local deal = { total = dollars(p.hire_total), after = dollars(p.hire_after) }
	if not p.hire_affordable then
		ja2.click{ id = "aim.hire.cancel3" }
		return nil, name .. " costs " .. p.hire_total
	end
	ja2.click{ id = "aim.hire.transfer" }
	if not waitFor(function() return page().hire_state == "hired" end, 15000) then
		return nil, "the transfer did not go through: " .. tostring(page().hire_message)
	end
	ja2.click{ id = "aim.hire.done" }
	-- then a box says where and when the merc lands
	if waitFor(function() return ja2.state().messageBox end, 5000) then
		deal.arrival = ja2.state().messageBoxText
		ja2.key("return")
		waitFor(function() return not ja2.state().messageBox end, 3000)
	end
	return deal
end

return aim
