-- Parity tour of the native strategic map screen (docs/ui/mapscreen.md, section 9), driven by element id, with the
-- game state checked after each action. Below 1280x720 the legacy screen runs and only that is checked.
local shots = require("lib.shots")
local mapcampaign = require("lib.mapcampaign")
local campaign = require("lib.campaign")

ja2.waitScreen("MAINMENU_SCREEN")
ja2.waitIdle()
local size = ja2.screenSize()
local native = size.w >= 1280 and size.h >= 720

mapcampaign.start()
if not native then
	ja2.expect(ja2.nativeUi().screen == "", "the map screen is legacy below 1280x720")
	ja2.expect(ja2.exists{text = "Barry", exact = true}, "Barry is in the legacy team list")
	return
end

local function vm() return ja2.viewModel("mapscreen") end
local function merc(name)
	for _, m in ipairs(ja2.state().mercs) do if m.name == name then return m end end
end
local function line(name)
	for _, r in ipairs(vm().team) do if r.name == name then return math.tointeger(r.line) end end
	ja2.expect(false, "no team row for " .. name)
end
local function menuLine(text)
	for _, l in ipairs(vm().mlines) do
		local t = l.text:gsub("%s+", " ")
		if t == text or (t:sub(1, #text) == text and not t:sub(#text + 1, #text + 1):match("%d")) then return l end
	end
end
local function clickMenu(text)
	local l = menuLine(text)
	if not l then for _, m in ipairs(vm().mlines) do ja2.log("menu line: [" .. m.text .. "]") end end
	ja2.expect(l, "the menu has \"" .. text .. "\"")
	ja2.click{id = "map.popup[" .. math.tointeger(l.box) .. "].line[" .. math.tointeger(l.line) .. "]"}
	ja2.waitIdle()
end
local function id(s) return {id = s} end

ja2.expect(ja2.nativeUi().screen == "mapscreen", "the native map screen runs")
ja2.expect(ja2.nativeUi().warnings == 0, "no RmlUi warnings")
local v = vm()
ja2.expect(#v.team == 2, "two mercs in the team table")
ja2.expect(v.s_code == "A9", "Omerta (A9) is the selected sector")
ja2.expect(v.money ~= "", "the balance is shown")
shots.take("mapscreen_default.png", true)

-- I6/A1: select a merc by name; the merc card follows
local barry, ivan = line("Barry"), line("Ivan")
ja2.click(id("map.team[" .. ivan .. "].name"))
ja2.waitIdle()
ja2.expect(vm().m_nick == "Ivan", "clicking Ivan's name selects him")
ja2.click(id("map.team[" .. barry .. "].name"))
ja2.waitIdle()
ja2.expect(vm().m_nick == "Barry", "and Barry again")

-- A6/A7: the assignment menu (the legacy box, drawn natively), train -> practice -> strength
ja2.click(id("map.team[" .. barry .. "].assignment"))
ja2.waitIdle()
ja2.expect(menuLine("Doctor"), "the assignment menu is open")
shots.take("mapscreen_assignment.png", true)
clickMenu("Train")
clickMenu("Practice")
ja2.expect(#vm().menus >= 3, "the attribute menu opens next to the training menu")
shots.take("mapscreen_assignment_train.png")
clickMenu("Strength")
ja2.waitIdle()
ja2.expect(merc("Barry").assignmentName == "Practice", "Barry practises (" .. tostring(merc("Barry").assignmentName) .. ")")
ja2.expect(#vm().menus == 0, "the menus closed")
-- back on the squad: assignment menu -> On Duty (squad menu) -> Squad 1
ja2.click(id("map.team[" .. barry .. "].assignment"))
ja2.waitIdle()
for _, l in ipairs(vm().mlines) do
	if l.text:find("^On Duty") then ja2.click(id("map.popup[" .. math.tointeger(l.box) .. "].line[" .. math.tointeger(l.line) .. "]")) break end
end
ja2.waitIdle()
clickMenu("Squad 1")
ja2.waitIdle()
ja2.expect(merc("Barry").assignment == 0, "Barry is back on squad 1")

-- A12: the contract box as a card modal: offers with prices and the balance after, Dismiss; Cancel and Esc close it
ja2.click(id("map.team[" .. barry .. "].contract"))
ja2.waitIdle()
ja2.expect(vm().modal == "contract", "the contract modal is open")
local offers, dismiss = 0, false
for _, r in ipairs(vm().modal_rows) do
	if r.kind == "offer" then offers = offers + 1; ja2.expect(r.price ~= "" and r.sub ~= "", "an offer shows its price and the balance after") end
	if r.kind == "dismiss" then dismiss = true end
end
ja2.expect(offers == 3 and dismiss, "three offers and Dismiss")
shots.take("mapscreen_contract.png", true)
ja2.click(id("map.contract.cancel"))
ja2.waitIdle()
ja2.expect(vm().modal == "", "Cancel closes it")
ja2.click(id("map.team[" .. barry .. "].contract"))
ja2.waitIdle()
ja2.key("ESC")
ja2.waitIdle()
ja2.expect(vm().modal == "", "Esc closes it")

-- A18: map filters (the legacy hotkeys behind the buttons)
for _, f in ipairs({ "mines", "militia", "items", "airspace", "towns", "teams" }) do
	local before = vm()["f_" .. f]
	ja2.click(id("map.filter." .. f))
	ja2.waitIdle()
	ja2.expect(vm()["f_" .. f] ~= before, "the " .. f .. " filter toggles")
	if f == "airspace" then shots.take("mapscreen_airspace.png") end
	ja2.click(id("map.filter." .. f))
	ja2.waitIdle()
	ja2.expect(vm()["f_" .. f] == before, "and toggles back")
end

-- mines, airspace and items hide the town names; they come back when that view is turned off
ja2.expect(vm().f_towns, "the town names are back after the filters")

-- I29: map UI messages (the militia filter says there is no militia): shown natively, a click dismisses it
if vm().ui_message ~= "" then
	ja2.click(id("map.uimsg"))
	ja2.waitIdle()
	ja2.expect(vm().ui_message == "", "a click dismisses the map message")
end

-- A11: the move box as a modal (a click on the selected sector): groups and mercs with check boxes. A map message
-- still up takes the first click for itself.
for _ = 1, 2 do
	if vm().modal ~= "move" then
		ja2.click(id("map.sector[A9]"))
		ja2.waitIdle()
	end
end
ja2.expect(vm().modal == "move", "the move modal is open")
local mercRows = 0
for _, r in ipairs(vm().modal_rows) do if r.kind == "merc" then mercRows = mercRows + 1 end end
ja2.expect(mercRows == 2, "both mercs are listed")
shots.take("mapscreen_move.png", true)
ja2.click(id("map.move.cancel"))
ja2.waitIdle()
ja2.expect(vm().modal == "", "Cancel closes the move modal")

-- A16: select another sector; the sector panel follows
ja2.click(id("map.sector[B9]"))
ja2.waitIdle()
ja2.expect(vm().s_code == "B9", "B9 selected (" .. vm().s_code .. ")")
ja2.click(id("map.sector[A9]"))
ja2.waitIdle()

-- A9/A10: plot a route from the destination column, confirm with a second click, then cancel it
ja2.click(id("map.team[" .. barry .. "].destination"))
ja2.waitIdle()
ja2.expect(vm().banner ~= "", "plotting mode shows the banner")
ja2.hover(id("map.sector[B9]"))
ja2.waitIdle()
ja2.expect(#vm().route > 0, "the temporary route follows the mouse")
shots.take("mapscreen_plotting.png", true)
-- The banner once lay over the rows O and P, where the queen's palace (P3) is: a hover fails on a covered element.
for _, sector in ipairs{"O3", "P3", "P8", "P13", "B9"} do
	ja2.hover(id("map.sector[" .. sector .. "]"))
	ja2.waitIdle()
end
-- Confirming a route picks a random awake selected merc to confirm it out loud
-- (RandomAwakeSelectedMercConfirmsStrategicMove) and makes him the info char, so which merc the shots
-- below show is a function of the RNG state - and of how many frames (and so how many time-based draws,
-- merc faces blink) the run spent getting here, which is a function of the resolution (issue #403).
-- Confirming is the point this tour's state depends on: re-pin the RNG here, as the campaign steps do at
-- their flow points, so the pick is a function of the seed and not of the resolution.
campaign.reseed()
ja2.click(id("map.sector[B9]"))
ja2.waitIdle()
ja2.click(id("map.sector[B9]"))
ja2.waitIdle()
ja2.expect(vm().banner == "", "a second click confirms the route")
local dest = vm().team[1].destination
ja2.expect(dest:find("B9"), "Barry's destination is B9 (" .. dest .. ")")
ja2.expect(vm().m_nick == "Barry", "the seeded pick is Barry (" .. tostring(vm().m_nick) .. ")")
shots.take("mapscreen_route.png")
ja2.rclick(id("map.team[" .. barry .. "].destination"))
ja2.waitIdle()
ja2.expect(not vm().team[1].destination:find("B9"), "right-click on the destination cancels the route")

-- A21: map levels
ja2.click(id("map.level[1]"))
ja2.waitIdle()
ja2.expect(vm().levels[2].cls:find("on"), "level -1 shown")
ja2.click(id("map.level[0]"))
ja2.waitIdle()

-- zoom and the legend (new)
ja2.click(id("map.zoom.in"))
ja2.waitIdle()
ja2.expect(vm().zoom_text == "150%", "zoomed in")
shots.take("mapscreen_zoom.png")
ja2.click(id("map.zoom.fit"))
ja2.waitIdle()
ja2.expect(vm().zoom_text == "100%", "fit again")

-- A23: the message log
ja2.debug("message", "Parity tour message")
ja2.waitIdle()
ja2.expect(vm().last_message == "Parity tour message", "the last message is on the bar")
ja2.click(id("map.log.expand"))
ja2.waitIdle()
ja2.expect(vm().log_open and #vm().messages > 0, "the log opens with the messages")
ja2.expect(vm().messages[1].day ~= "" and vm().messages[1].time ~= "", "the newest message has its day and time")
shots.take("mapscreen_log.png", true)
ja2.debug("message", "Parity: a payment of $100 for the B9 militia")
ja2.waitIdle()
ja2.click(id("map.log.tab.money"))
ja2.waitIdle()
ja2.expect(#vm().messages >= 1 and vm().messages[1].text:find("%$100"), "the Money tab shows the payment")
ja2.expect(vm().messages[1].go == "B9", "and the sector it names")
ja2.click(id("map.log.go.B9"))
ja2.waitIdle()
ja2.expect(vm().s_code == "B9", "the sector link selects B9 on the map")
ja2.click(id("map.log.tab.all"))
ja2.click(id("map.log.search"))
ja2.type("tour message")
ja2.key("enter")
ja2.waitIdle()
ja2.expect(#vm().messages == 1, "search keeps the one matching message (" .. #vm().messages .. ")")
ja2.expect(vm().f_towns, "typing in the search field is no map hotkey (W did not toggle the towns)")
shots.take("mapscreen_log_search.png")
ja2.click(id("map.log.collapse"))
ja2.waitIdle()

-- A22: time compression
local t0 = ja2.state().time.totalMinutes
ja2.click(id("map.time.pause"))
ja2.wait(3000)
ja2.click(id("map.time.pause"))
ja2.waitIdle()
ja2.expect(ja2.state().time.totalMinutes > t0, "time ran (" .. t0 .. " -> " .. ja2.state().time.totalMinutes .. ")")

-- A14/A15: Ivan's gear and the sector inventory; move an item from his hand to a pocket and back
--
-- Slot ids on the gear panel: the worn gear is 0-6, the three worn LBE slots are 7-9 and
-- the twelve typed pockets are 10-21. SLOT_BIG_POCKET is the pack's first pocket, a large
-- one, so it takes whatever is in the hand; SLOT_POCK_FIRST is the first pocket of a window.
local SLOT_HAND, SLOT_POCK_FIRST, SLOT_BIG_POCKET = 5, 10, 18
ja2.click(id("map.team[" .. ivan .. "].name"))
ja2.waitIdle()
ja2.click(id("map.merc.inventory"))
ja2.waitIdle()
ja2.expect(vm().gear_open, "Ivan's gear is open")
local hand
for _, g in ipairs(vm().gear) do if g.pos == SLOT_HAND then hand = g end end
ja2.expect(hand and hand.art ~= "", "Ivan holds something")
ja2.click(id("map.inv.openpool"))
ja2.waitIdle()
ja2.expect(vm().pool_title ~= "", "the sector inventory is open next to the gear")
-- drag and drop: press on the hand, release over a pocket
local function centre(i) local e = ja2.find(id(i)); return e.x + e.w // 2, e.y + e.h // 2 end
-- the art name carries the scale it is drawn at ("item-9@2"), which differs between
-- the hand and a pocket, so compare the item itself
local function itemOf(art) return (art or ""):match("^(%a+%-?%d+)") or "" end
local hx, hy = centre("map.inv.slot[" .. SLOT_HAND .. "]")
local px, py = centre("map.inv.slot[" .. SLOT_BIG_POCKET .. "]")
ja2.drag(hx, hy, px, py)
ja2.waitIdle()
local moved
for _, g in ipairs(vm().gear) do if g.pos == SLOT_BIG_POCKET then moved = g end end
ja2.expect(moved and itemOf(moved.art) == itemOf(hand.art), "the item moved to a pocket")
shots.take("mapscreen_gear.png", true)
-- and back by click, click
ja2.click(id("map.inv.slot[" .. SLOT_BIG_POCKET .. "]"))
ja2.click(id("map.inv.slot[" .. SLOT_HAND .. "]"))
ja2.waitIdle()
-- the item description (right-click a single item) with its art at a whole-number scale, and Done
ja2.rclick(id("map.inv.slot[" .. SLOT_HAND .. "]"))
ja2.waitIdle()
ja2.expect(vm().desc_open and vm().desc_name ~= "", "the native item description opens")
ja2.expect(vm().desc_art:find("@%d$"), "its picture is drawn at a whole-number scale (" .. vm().desc_art .. ")")
shots.take("mapscreen_description.png", true)
ja2.click(id("map.desc.done"))
ja2.waitIdle()
ja2.expect(not vm().desc_open, "Done closes it")
-- the description's unload is the shared inventory core's: the magazine leaves the gun and lands in the hand
ja2.rclick(id("map.inv.slot[" .. SLOT_HAND .. "]"))
ja2.waitIdle()
ja2.expect(vm().desc_open and vm().desc_gun, "the gun's description offers unload")
local rounds = vm().desc_ammo
ja2.expect(rounds ~= "" and not rounds:match("^0 /"), "the gun is loaded (" .. rounds .. ")")
ja2.click(id("map.desc.unload"))
ja2.waitIdle()
local held = ja2.inventory("Ivan").hand
ja2.expect(held and held.item:find("CLIP"), "the magazine is in the hand after unload")
ja2.expect(vm().desc_ammo:match("^0 /"), "the gun is empty (" .. vm().desc_ammo .. ")")
ja2.click(id("map.desc.done"))
ja2.waitIdle()
-- put the magazine into a pocket again
ja2.click(id("map.inv.slot[" .. SLOT_BIG_POCKET .. "]"))
ja2.waitIdle()
ja2.expect(ja2.inventory("Ivan").hand == nil, "the magazine goes into a pocket")
-- money: split 1500 into 1000 + 100 and take the 100 back, the same steps as the tactical sheet
-- The pockets are typed, so offer the cash to the empty ones until one takes it.
ja2.debug("hand", { merc = "Ivan", item = "MONEY", count = 1500 })
local cashPos
for _, g in ipairs(vm().gear) do
	if not cashPos and g.pos >= SLOT_POCK_FIRST and g.art == "" then
		ja2.click(id("map.inv.slot[" .. math.tointeger(g.pos) .. "]"))
		ja2.waitIdle()
		if ja2.inventory("Ivan").hand == nil then cashPos = math.tointeger(g.pos) end
	end
end
ja2.expect(cashPos, "an empty pocket takes the cash")
ja2.rclick(id("map.inv.slot[" .. cashPos .. "]"))
ja2.waitIdle()
ja2.expect(vm().desc_open and vm().desc_money, "the cash opens the money split")
local function split() return ja2.inventory("Ivan").sheet.money end
ja2.expect(split().total == 1500 and split().removing == 0, "nothing is split off yet")
ja2.click(id("map.money.add1000"))
ja2.click(id("map.money.add100"))
ja2.waitIdle()
ja2.expect(split().removing == 1100 and split().remaining == 400, "+1000 and +100 split off 1100 (" .. split().removing .. ")")
ja2.expect(vm().desc_removing:find("1,?100"), "the screen shows it (" .. vm().desc_removing .. ")")
shots.take("mapscreen_money.png", true)
ja2.rclick(id("map.money.add100"))
ja2.waitIdle()
ja2.expect(split().removing == 1000, "right click takes 100 back (" .. split().removing .. ")")
ja2.click(id("map.desc.done"))
ja2.waitIdle()
ja2.expect(not vm().desc_open, "Done closes the money split")
held = ja2.inventory("Ivan").hand
ja2.expect(held and held.item == "MONEY", "the split-off cash is on the cursor (" .. (held and (held.item .. " x" .. tostring(held.count)) or "nothing") .. ")")
ja2.click(id("map.inv.slot[" .. cashPos .. "]"))
ja2.waitIdle()
ja2.expect(ja2.inventory("Ivan").hand == nil, "the 1000 goes back into the pocket")
-- the stack popup (right-click a stack of two clips), take one, put it back
local stackPos
for _, g in ipairs(vm().gear) do if g.count ~= "" then stackPos = math.tointeger(g.pos) end end
ja2.expect(stackPos, "Ivan carries a stack")
ja2.rclick(id("map.inv.slot[" .. stackPos .. "]"))
ja2.waitIdle()
ja2.expect(vm().stack_open and #vm().stack >= 2, "the native stack popup opens")
shots.take("mapscreen_stack.png", true)
ja2.click(id("map.stack.close"))
ja2.waitIdle()
ja2.expect(not vm().stack_open, "Close closes it")
-- drop both clips of the stack and the helmet in the sector, filter, search, sort, stack & merge them back together
ja2.click(id("map.inv.slot[" .. stackPos .. "]"))
ja2.waitIdle()
local gx, gy = centre("map.inv.grid")
ja2.click(gx, gy)
ja2.waitIdle()
local function poolCount() return #vm().pool end
ja2.expect(poolCount() >= 1, "the clips lie in the sector now")
ja2.click(id("map.inv.cat.ammo"))
ja2.waitIdle()
ja2.expect(poolCount() >= 1, "the ammo filter keeps them")
ja2.click(id("map.inv.cat.armour"))
ja2.waitIdle()
ja2.expect(poolCount() == 0, "the armour filter hides them")
ja2.click(id("map.inv.cat.all"))
ja2.click(id("map.inv.search"))
ja2.type("zzz")
ja2.key("enter")
ja2.waitIdle()
ja2.expect(poolCount() == 0, "a search with no match")
ja2.click(id("map.inv.search"))
ja2.key("backspace", 3)
ja2.key("enter")
ja2.waitIdle()
ja2.click(id("map.inv.sort.name"))
ja2.waitIdle()
-- a second pile of the same clips: drag one more out of a pocket into the sector, so
-- the stash holds two piles for Stack & merge to join
local more
for _, g in ipairs(vm().gear) do if g.pos >= SLOT_POCK_FIRST and g.count ~= "" then more = math.tointeger(g.pos) break end end
ja2.expect(more, "a pocket with a stack of clips to drop as a second pile")
-- the grid has been re-sorted since gx, gy was taken: aim at it again
gx, gy = centre("map.inv.grid")
local sx, sy = centre("map.inv.slot[" .. more .. "]")
ja2.drag(sx, sy, gx, gy)
ja2.waitIdle()
ja2.expect(poolCount() == 2, "two piles in the sector (" .. poolCount() .. ")")
local function total()
	local n = 0
	for _, p in ipairs(vm().pool) do n = n + (p.count == "" and 1 or tonumber(p.count:sub(2))) end
	return n
end
local before = total()
ja2.click(id("map.inv.stack"))
ja2.waitIdle()
-- the stash keeps as many per pile as a pocket takes (getPerPocket); the clips end in full piles, none lost
ja2.expect(total() == before, "Stack & merge keeps every clip (" .. before .. " -> " .. total() .. ")")
ja2.expect(vm().pool[1].count ~= "", "the first pile is full")
shots.take("mapscreen_pool.png", true)
-- put them back
while poolCount() > 0 do
	local slot
	for _, g in ipairs(vm().gear) do if g.pos >= SLOT_POCK_FIRST and g.art == "" then slot = math.tointeger(g.pos) break end end
	ja2.click(id("map.inv.item[" .. math.tointeger(vm().pool[1].index) .. "]"))
	ja2.click(id("map.inv.slot[" .. slot .. "]"))
	ja2.waitIdle()
end
ja2.click(id("map.inv.done"))
ja2.waitIdle()
ja2.expect(not vm().pool_open, "Done closes the inventory")

-- A24: exits and back
ja2.click(id("map.laptop"))
ja2.waitScreen("LAPTOP_SCREEN")
require("lib.campaign").dismissLaptopPopups()
ja2.click("Shut Down")
ja2.waitScreen("MAP_SCREEN")
ja2.click(id("map.options"))
ja2.waitScreen("OPTIONS_SCREEN")
ja2.key("ESC")
ja2.waitScreen("MAP_SCREEN")
ja2.expect(ja2.nativeUi().screen == "mapscreen", "back on the native map screen")

-- layout audit at a bigger UI scale
ja2.setUiScale(1.5)
ja2.waitIdle()
for _, p in ipairs(ja2.layoutProblems()) do ja2.log("layout at 150%: " .. p) end
shots.take("mapscreen_scale150.png")
ja2.setUiScale(2)
ja2.waitIdle()
for _, p in ipairs(ja2.layoutProblems()) do ja2.log("layout at 200%: " .. p) end
shots.take("mapscreen_scale200.png")
ja2.setUiScale(1)
ja2.waitIdle()

ja2.click(id("map.tactical"))
ja2.waitScreen("GAME_SCREEN")
