-- Trading with a dealer, whose screen is open: what he has and what he pays, as data, and buying and selling by
-- name. orders.talk(who, dealer, "trade") opens it. Load with: local shop = require("lib.shop")
--
-- As in lib/orders.lua every order returns a table with `ok`, and with `why` in one word when it did not work;
-- only a mistake in the script raises an error. Nothing changes hands before shop.deal().

local shop = {}

local function vm()
	if ja2.screen() ~= "SHOPKEEPER_SCREEN" then error("shop: no dealer's screen is open (" .. ja2.screen() .. ")", 3) end
	return ja2.viewModel("shopkeeper")
end

local function command(name, i)
	if i then
		ja2.viewModelCommand("shopkeeper", name, i)
	else
		ja2.viewModelCommand("shopkeeper", name)
	end
	ja2.waitIdle()
end

-- Wait up to @a ms for @a done() to say something, and return that.
local function waitFor(ms, done)
	for _ = 1, math.ceil(ms / 100) do
		local r = done()
		if r then return r end
		ja2.wait(100)
	end
	return done()
end

-- "$1,023" as a number.
local function dollars(text) return tonumber((tostring(text):gsub("[^%d%-]", ""))) or 0 end

local function rows(list, page)
	local out = {}
	for _, r in ipairs(list) do
		if r.active and r.qty > 0 then
			out[#out + 1] = {
				i = math.tointeger(r.i), page = page, name = r.name, count = math.tointeger(r.qty),
				price = dollars(r.price), condition = math.tointeger(r.condition), attachments = r.has_attachments,
				offered = r.selected or nil,
			}
		end
	end
	return out
end

-- Turn the stock to @a page; false when it does not get there.
local function turnTo(page)
	for _ = 1, 20 do
		local now = vm().page
		if now == page then return true end
		command(now < page and "pagedown" or "pageup")
		if not waitFor(2000, function() return vm().page ~= now end) then return false end
	end
	return false
end

-- Everything on the screen: { dealer, repairs, money, cash (the dealer's), stock (all pages), mine (the merc's
-- pockets), buying and offered (what lies on the table), cost, value }. `money`, `cash`, `cost` and `value` are
-- numbers. A row is { i, name, count, price, condition, attachments }; in `mine` `i` is the pocket and `price`
-- what the dealer gives for it, 0 when he does not want it.
function shop.look()
	local v = vm()
	local first, stock = v.page, {}
	for page = 1, math.max(1, v.pages) do
		if v.pages > 1 and not turnTo(page) then break end
		for _, r in ipairs(rows(vm().stock, page)) do stock[#stock + 1] = r end
	end
	if v.pages > 1 then turnTo(first) end
	v = vm()
	return {
		dealer = v.dealer_name, repairs = v.repairs, merc = v.merc_name, money = dollars(v.balance), cash = dollars(v.cash),
		stock = stock, mine = rows(v.inventory), buying = rows(v.dealer_offer), offered = rows(v.player_offer),
		cost = dollars(v.total_cost), value = dollars(v.total_value),
	}
end

-- The same as text, one item to a line.
function shop.text()
	local s = shop.look()
	local out = { ("%s: he has $%d, we have $%d; buying for $%d, offered $%d"):format(s.dealer, s.cash, s.money, s.cost,
		s.value) }
	for _, part in ipairs({ "stock", "mine", "buying", "offered" }) do
		if #s[part] > 0 then out[#out + 1] = part .. ":" end
		for _, r in ipairs(s[part]) do
			out[#out + 1] = ("  %d %s%s %d%% $%d%s%s"):format(r.i, r.name, r.count > 1 and " x" .. r.count or "", r.condition,
				r.price, r.attachments and " +attachments" or "", r.offered and " (offered)" or "")
		end
	end
	return table.concat(out, "\n")
end

-- The rows of @a list that @a what means: a row of shop.look(), its `i`, or a name in any case.
local function matching(list, what)
	local i = type(what) == "table" and what.i or what
	local out = {}
	for _, r in ipairs(list) do
		if r.i == i or (type(i) == "string" and r.name:lower() == i:lower()) then out[#out + 1] = r end
	end
	return out
end

local function total(list)
	local n = 0
	for _, r in ipairs(list) do n = n + r.count end
	return n
end

-- Put @a count (1) of the dealer's @a what on the table, the ones in the best condition first. Returns
-- { ok, why, count, cost }: how many went there and what everything on the table costs now. why:
--     not_in_stock    not_enough (he has fewer, or there is no room on the table)    repairman (he sells nothing)
function shop.buy(what, count)
	count = count or 1
	if vm().repairs then return { ok = false, why = "repairman", count = 0 } end
	local found = matching(shop.look().stock, what)
	if #found == 0 then return { ok = false, why = "not_in_stock", count = 0 } end
	table.sort(found, function(a, b) return a.condition > b.condition end)
	local before = total(rows(vm().dealer_offer))
	local function bought() return total(rows(vm().dealer_offer)) - before end
	for _, r in ipairs(found) do
		for _ = 1, r.count do
			local n = bought()
			if n >= count then break end
			command("buy", r.i)
			if not waitFor(1000, function() return bought() > n end) then break end
		end
	end
	local n = bought()
	return { ok = n >= count, why = n < count and "not_enough" or nil, count = n, cost = dollars(vm().total_cost) }
end

-- Offer @a count (1) of the merc's @a what - a pocket's number or a name. What the dealer gives nothing for stays
-- in the pocket. Returns { ok, why, count, value }: how many went on the table and what he gives for everything
-- there now. why:
--     not_carried    not_wanted    not_enough (he carries fewer, or there is no room on the table)
--     repairman (he buys nothing)
function shop.sell(what, count)
	count = count or 1
	if vm().repairs then return { ok = false, why = "repairman", count = 0 } end
	local found, wanted = matching(shop.look().mine, what), {}
	if #found == 0 then return { ok = false, why = "not_carried", count = 0 } end
	for _, r in ipairs(found) do
		if r.price > 0 and not r.offered then wanted[#wanted + 1] = r end
	end
	if #wanted == 0 then return { ok = false, why = "not_wanted", count = 0 } end
	local before = total(rows(vm().player_offer))
	local function offered() return total(rows(vm().player_offer)) - before end
	for _, r in ipairs(wanted) do
		for _ = 1, r.count do
			local n = offered()
			if n >= count then break end
			command("sell", r.i)
			if not waitFor(1000, function() return offered() > n end) then break end
		end
	end
	local n = offered()
	return { ok = n >= count, why = n < count and "not_enough" or nil, count = n, value = dollars(vm().total_value) }
end

-- Put what lies on our side of the table into the merc's pockets; returns the rows that found no room.
local function pickUp()
	for _, r in ipairs(rows(vm().player_offer)) do
		command("takeback", r.i)
		waitFor(1000, function() return #matching(rows(vm().player_offer), r.i) == 0 end)
	end
	return rows(vm().player_offer)
end

-- Clear the table without a deal. Returns { ok, why, left }; no_room when something of ours (`left`) stays there.
function shop.clear()
	for _, r in ipairs(rows(vm().dealer_offer)) do
		command("unbuy_all", r.i)
		waitFor(1000, function() return #matching(rows(vm().dealer_offer), r.i) == 0 end)
	end
	local left = pickUp()
	return { ok = #left == 0, why = #left > 0 and "no_room" or nil, left = left }
end

-- Close the deal and put the goods and the change into the merc's pockets. What the offered things do not cover is
-- paid from the account; { pay = false } refuses that. Returns { ok, why, message, spent, left }: `spent` is what
-- left the account, `left` what found no room in the pockets and still lies on the table. why:
--     nothing_to_deal    refused (he cannot afford it)    needs_money (we cannot, or pay = false)    no_room
function shop.deal(opts)
	opts = opts or {}
	for key in pairs(opts) do
		if key ~= "pay" then error("shop.deal: unknown option " .. tostring(key), 2) end
	end
	local v = vm()
	if v.repairs then return { ok = false, why = "repairman" } end
	if not v.can_transact then return { ok = false, why = "nothing_to_deal" } end
	local money, cost, value = dollars(v.balance), dollars(v.total_cost), dollars(v.total_value)
	local function done()
		if ja2.state().messageBox then return "box" end
		local now = vm()
		if cost > 0 then return #rows(now.dealer_offer) == 0 and "done" end
		return dollars(now.cash) ~= dollars(v.cash) and "done"
	end
	ja2.viewModelCommand("shopkeeper", "transaction") -- may put up a box, over which nothing is ever idle
	local r = waitFor(8000, done)
	if r == "box" then
		-- Either he asks whether the rest may come from the account, or he says that we cannot pay.
		local message = ja2.state().messageBoxText
		local asked = cost > value and cost - value <= money
		if not asked or opts.pay == false then
			ja2.key(asked and "n" or "return")
			waitFor(3000, function() return not ja2.state().messageBox end)
			ja2.waitIdle()
			local why = cost > value and "needs_money" or "no_room"
			return { ok = false, why = why, message = message }
		end
		ja2.key("y")
		waitFor(3000, function() return not ja2.state().messageBox end)
		r = waitFor(5000, done)
	end
	if r ~= "done" then return { ok = false, why = "refused", message = ja2.state().messageBoxText } end
	local left = pickUp()
	return {
		ok = #left == 0, why = #left > 0 and "no_room" or nil, left = left,
		spent = money - dollars(vm().balance),
	}
end

-- Clear the table and go. What finds no room in the pockets (`left`) the dealer hands back in his own way, on the
-- floor if need be. Returns { ok, why, left }; `stuck` when the screen does not close.
function shop.leave()
	local left = shop.clear().left
	-- With something of ours on the table the first Done only gets a reminder.
	for _ = 1, 2 do
		if ja2.screen() ~= "SHOPKEEPER_SCREEN" then break end
		command("done")
		waitFor(15000, function() return ja2.screen() ~= "SHOPKEEPER_SCREEN" end)
	end
	if ja2.screen() == "SHOPKEEPER_SCREEN" then return { ok = false, why = "stuck", left = left } end
	ja2.waitIdle()
	return { ok = true, left = left }
end

return shop
