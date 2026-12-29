-- A player's normal map-to-battle transition, not debug("placement"), which
-- starts on an already active tactical screen and misses the entry handoff.
local campaign = require("lib.campaign")
local map = require("lib.worldmap")
local shots = require("lib.shots")

local team = {}
for _, name in ipairs({ "Barry", "Ivan", "Buns", "Grizzly", "Fox" }) do
	team[#team + 1] = { name = name, sector = "A13", assignment = "squad", contract_days_left = 7 }
end
map.staged{
	mercs = team,
	sectors = { A13 = { enemy = false } }, -- Leave B13 on the original garrison rules.
}
campaign.assertDataSource()
map.plot("Barry", "B13")
map.waitFor(function() return map.vm().pb_open end, 60000, "the Drassen pre-battle panel")
ja2.expect(map.vm().pb_sector:find("B13"), "the encounter is at Drassen airport")
local entered, where = map.enter("Barry")
ja2.expect(entered, "entering goes through the panel into the battle (" .. tostring(where) .. ")")
ja2.step(8)

local overhead = ja2.overhead()
ja2.expect(overhead.open and overhead.native and overhead.placement, "sector entry opens native placement before the tactical HUD starts")
ja2.expect(overhead.placed.total == #team, "placement lists all five mercs")
ja2.click{ id = "ovh.spread" }
ja2.step(4)
ja2.expect(ja2.overhead().placed.canFinish, "the five mercs are placed")
shots.take("placement-ready.png")
ja2.click{ id = "ovh.done" }
ja2.step(12)
ja2.expect(not ja2.overhead().open, "Done closes placement")
ja2.expect(ja2.tactical.roster().filled == #team, "the tactical roster is populated")
-- enemyInSector is a discovery flag: the north edge can be out of sight.
local tactical = ja2.state().tactical
ja2.expect(#tactical.enemies == 5, "all five enemies were inserted, got " .. #tactical.enemies)
local crouch = ja2.tactical.run("stance.crouch")
ja2.expect(crouch.ran, "the tactical hotkeys have a usable selected merc")
-- Capture the stable tactical screen, not the transient arrival dialogue.
ja2.waitUntil(function() return not ja2.exists{ id = "tac.speech.bubble" } end, 12000, "arrival speech to finish")
shots.take("tactical-ready.png")
ja2.key("m")
ja2.waitScreen("MAP_SCREEN")

-- Back into the sector, with the enemies still there: the click on it brings the battle panel up, and map.enter goes on
-- through it.
entered, where = map.enter("Barry")
ja2.expect(entered, "back into the sector (" .. tostring(where) .. ")")
