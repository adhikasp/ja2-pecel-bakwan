-- Where the pockets can be reached, and the tactical buttons that an item in the hand locks (#464, #465).
--
-- The single-merc panel's pockets are only on the tactical screen (and at a shop): ja2.inventoryOp must leave them alone
-- on the strategic map and in auto-resolve. An item picked up in tactical and put down on the strategic map must free
-- End Turn, the map button and the options button again. The map's native gear panel needs 1280x720.
local campaign = require("lib.campaign")
local worldmap = require("lib.worldmap")

local LETTER = 10 -- the pocket with Enrico's letter

ja2.waitScreen("MAINMENU_SCREEN")
ja2.waitIdle()
local size = ja2.screenSize()
if size.w < 1280 or size.h < 720 then
	ja2.log("inventory_screens: needs the native UI, 1280x720 or larger")
	return
end

campaign.startWithMerc("Barry")

local function hand() return ja2.inventory("Barry").hand end
local function letter() return ja2.inventory("Barry").pockets[LETTER] end
local function free()
	local t = ja2.viewModel("tactical")
	return t.c_nav_map and t.c_nav_options
end
local function refused(where)
	for _, op in ipairs({ "click", "plan_slot", "move" }) do
		local ok, err = pcall(ja2.inventoryOp, op, { merc = "Barry", slot = LETTER, from = LETTER, to = LETTER + 1 })
		ja2.expect(not ok and tostring(err):find("not on this screen", 1, true),
			("%s: %s says that the pockets are not on this screen (%s)"):format(where, op, tostring(err)))
	end
	ja2.expect(letter() and not hand(), where .. ": the letter stays in its pocket")
end

ja2.expect(letter() ~= nil, "Barry carries the letter")
ja2.expect(free(), "the map and options buttons work after landing")

-- the strategic map
ja2.key("m")
ja2.waitScreen("MAP_SCREEN")
ja2.wait(1000)
refused("on the map")
ja2.key("escape")
ja2.waitScreen("GAME_SCREEN")
ja2.waitIdle()

-- pick the letter up in tactical, and let a battle take us off that screen with the letter in the hand
ja2.expect(ja2.inventoryOp("click", { merc = "Barry", slot = LETTER }).ok, "the letter is picked up in tactical")
ja2.expect(hand() and not free(), "an item in the hand locks the buttons")
ja2.save("letter-in-hand", "letter in hand")
ja2.wait(500)
ja2.debug("autoresolve")
ja2.waitScreen("AUTORESOLVE_SCREEN")
ja2.waitIdle()
ja2.step(3)
local ok = pcall(ja2.inventoryOp, "click", { merc = "Barry", slot = LETTER })
ja2.expect(not ok and hand() and not letter(), "auto-resolve: the click changes nothing")
-- retreat, so that Barry lives, and leave the result behind
ja2.click({ id = "ar.retreat" })
ja2.waitIdle()
if ja2.viewModel("autoresolve").show_speed then ja2.click({ id = "ar.finish" }) end
ja2.waitUntil(function() return ja2.viewModel("autoresolve").show_done end, 30000)
ja2.click({ id = "ar.done" })
ja2.waitScreen("MAP_SCREEN")
ja2.wait(2500)

-- put it down on the map
ja2.click({ id = "map.team[" .. worldmap.line("Barry") .. "].name" })
ja2.wait(600)
if not worldmap.vm().gear_open then
	ja2.click({ id = "map.merc.inventory" })
	ja2.wait(900)
end
ja2.click({ id = "map.inv.slot[" .. LETTER .. "]" })
ja2.wait(600)
ja2.expect(letter() and not hand(), "the letter is back in its pocket")
ja2.expect(free(), "putting the item down on the map frees the buttons")

-- a save made with an item in the hand comes back with the item and the lock
ja2.key("return")
ja2.wait(600)
ja2.load("letter-in-hand")
ja2.wait(2500)
ja2.expect(hand() and not free(), "the loaded hand locks the buttons")
ja2.expect(ja2.inventoryOp("click", { merc = "Barry", slot = LETTER }).ok and free(), "putting it down frees them")
ja2.log("inventory_screens: OK")
