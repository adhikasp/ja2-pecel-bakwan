-- Buying and selling through lib/shop.lua: the stock and our own things as data, one item offered off a stack, a deal
-- each way with the money followed, and leaving with something still on the table. Runs at 1280x720 or more (the
-- library reads the native dealer's screen).
local campaign = require("lib.campaign")
local orders = require("lib.orders")
local shop = require("lib.shop")

ja2.waitScreen("MAINMENU_SCREEN")
ja2.waitIdle()
campaign.newGame()
campaign.hireFromAim("Barry", "One Week", true)
campaign.landInArulco()

-- Three pistol magazines, to have something that lies in one stack.
local CLIP9_15 = 71
local grid = math.tointeger(require("lib.battle").merc("Barry").gridNo)
for _ = 1, 3 do ja2.debug("item", grid, CLIP9_15) end
ja2.waitIdle()
ja2.expect(orders.loot("Barry", grid).ok, "Barry picks the magazines up")

ja2.debug("shopkeeper")
ja2.waitScreen("SHOPKEEPER_SCREEN")
ja2.waitIdle()
if ja2.nativeUi().screen ~= "shopkeeper" then return end

local MAGAZINE, LOADER = "9mm Pistol Magazine", ".38 Speed Loader"

-- The rows of @a list called @a name, and how many things they hold together.
local function count(list, name)
	local n, found = 0, {}
	for _, r in ipairs(list) do
		if r.name == name then
			n = n + r.count
			found[#found + 1] = r
		end
	end
	return n, found
end

-- What is there.
local start = shop.look()
ja2.log(shop.text())
ja2.expect(start.dealer == "Tony" and not start.repairs, "Tony sells")
ja2.expect(start.money > 0 and start.cash > 0, "both sides have money")
ja2.expect(#start.stock > 1 and count(start.stock, LOADER) > 1, "his stock has speed loaders")
ja2.expect(count(start.mine, MAGAZINE) == 3, "Barry has three magazines")

-- One off the stack: the rest stays in the pocket, and what lies on the table is a plain magazine.
local sale = shop.sell(MAGAZINE)
ja2.expect(sale.ok and sale.count == 1 and sale.value > 0, "one magazine is offered")
local now = shop.look()
ja2.expect(count(now.mine, MAGAZINE) == 2, "two magazines are left in the pocket")
local n, on_table = count(now.offered, MAGAZINE)
ja2.expect(n == 1 and not on_table[1].attachments, "one magazine without attachments lies on the table")
local cleared = shop.clear()
ja2.expect(cleared.ok, "the table is cleared: " .. tostring(cleared.why))
now = shop.look()
ja2.expect(#now.offered == 0 and count(now.mine, MAGAZINE) == 3, "all three are back")
for _, r in ipairs(now.mine) do
	ja2.expect(r.name ~= MAGAZINE or not r.attachments, "and none of them grew attachments")
end

-- What cannot be done, and nothing changes.
ja2.expect(shop.sell("Steel Helmet").why == "not_wanted", "Tony does not want a helmet")
ja2.expect(shop.sell("Mortar").why == "not_carried", "Barry has no mortar")
ja2.expect(shop.buy("Mortar").why == "not_in_stock", "nor has Tony")
ja2.expect(shop.deal().why == "nothing_to_deal", "an empty table is no deal")

-- Sell two; the money comes in cash and goes into a pocket.
sale = shop.sell(MAGAZINE, 2)
ja2.expect(sale.ok and sale.count == 2, "two magazines are offered")
local deal = shop.deal()
ja2.expect(deal.ok and deal.spent == 0, "sold: " .. tostring(deal.why) .. " " .. tostring(deal.message))
now = shop.look()
ja2.expect(count(now.mine, MAGAZINE) == 1 and #now.offered == 0, "one magazine is left and the table is empty")
ja2.expect(start.cash - now.cash == sale.value, "Tony paid what he had offered")

-- Buy two from the account: refused when that is not allowed, then paid.
local loaders = count(now.mine, LOADER)
local purchase = shop.buy(LOADER, 2)
ja2.expect(purchase.ok and purchase.count == 2 and purchase.cost > 0, "two speed loaders on the table")
deal = shop.deal{ pay = false }
ja2.expect(deal.why == "needs_money", "not from the account: " .. tostring(deal.message))
ja2.expect(#shop.look().buying > 0, "and they still lie there")
deal = shop.deal()
ja2.expect(deal.ok and deal.spent == purchase.cost, "bought: " .. tostring(deal.why) .. " " .. tostring(deal.message))
now = shop.look()
ja2.expect(count(now.mine, LOADER) == loaders + 2, "Barry has two more loaders")
ja2.expect(now.money == start.money - purchase.cost, "and the account paid for them")

-- Leaving takes back what is still offered.
ja2.expect(shop.sell(MAGAZINE).ok, "the last magazine is offered")
local left = shop.leave()
ja2.expect(left.ok and #left.left == 0 and ja2.screen() == "GAME_SCREEN", "the shop is closed")
local kept = 0
for _, p in pairs(ja2.inventory("Barry").pockets) do
	if p.name == MAGAZINE or p.item == "CLIP9_15" then kept = kept + p.count end
end
ja2.expect(kept == 1, "and Barry has his magazine")
