-- Parity tour of the native auto-resolve battle panel (docs/ui/autoresolve.md, section 8), driven by element id with
-- the game state checked. Below 1280x720 the native UI cannot run: the legacy screen is used (covered by
-- menus_tour.lua), so only the mode is checked here.
local shots = require("lib.shots")
local campaign = require("lib.campaign")

ja2.waitScreen("MAINMENU_SCREEN")
ja2.waitIdle()
local size = ja2.screenSize()
local native = size.w >= 1280 and size.h >= 720

campaign.startWithMerc("Barry")
ja2.save("before-ar-parity") -- restore Barry for the live-battle case, regardless of the result here

-- The mercs land under the helicopter's exit animation, whose length is a function of the screen width
-- (Merc_Entering.cc: REPEAT_HELI_MOVEAWAY repeats frames in proportion to it: 74 frames at 1280x720, 229
-- at 3440x1440), and the game keeps drawing random numbers while it runs, so the RNG state here - and so
-- the fight this panel stages - is a function of the resolution, not of the seed (issue #403). The battle
-- is the state this tour's shots depend on: re-pin the RNG now, so it is a function of the seed alone.
campaign.reseed()

if not native then
	ja2.expect(ja2.nativeUi().screen == "", "auto-resolve is legacy below 1280x720")
	return
end

local landed = ja2.state().tactical
ja2.expect(not landed.inCombat, "the landing fixture has no active tactical battle")
-- Into a battle in the landed sector (the same hook menus_tour.lua reaches through the pre-battle panel).
ja2.debug("autoresolve")
ja2.waitScreen("AUTORESOLVE_SCREEN")
ja2.waitIdle()
ja2.step(3)

local function vm() return ja2.viewModel("autoresolve") end
local function id(s) return {id = s} end

ja2.expect(ja2.nativeUi().screen == "autoresolve", "the native auto-resolve runs")
ja2.expect(ja2.nativeUi().warnings == 0, "no RmlUi warnings")
ja2.expect(vm().active, "the battle model is live")
ja2.expect(vm().header ~= "", "the battle header is shown")
ja2.expect(vm().sector ~= "", "the sector is shown")
ja2.expect(#vm().mercs == 1 and vm().mercs[1].name == "Barry", "the normal fight rosters Barry")
ja2.expect(#vm().enemies > 0, "the normal fight rosters its enemies")
ja2.expect(vm().show_speed, "the speed controls are shown while the battle runs")
shots.take("autoresolve_running.png", true)

-- Pause / play / fast
ja2.click(id("ar.pause"))
ja2.waitIdle()
ja2.expect(vm().paused, "Pause pauses the battle")
shots.take("autoresolve_paused.png", true)
ja2.click(id("ar.play"))
ja2.waitIdle()
ja2.expect(vm().playing, "Play resumes the battle")
ja2.click(id("ar.fast"))
ja2.waitIdle()
ja2.expect(vm().fast, "Fast forward")

-- Layout audit at a bigger UI scale while the panel is fully populated.
ja2.setUiScale(1.5)
ja2.waitIdle()
for _, p in ipairs(ja2.layoutProblems()) do ja2.log("layout at 150%: " .. p) end
shots.take("autoresolve_scale150.png")
ja2.setUiScale(1)
ja2.waitIdle()

-- Retreat a merc (a click on its card). The battle can end as a retreat straight after, so the result and the Done
-- button are handled whichever way it goes. The hint text on the card is the same the legacy cell mouse-over shows.
ja2.click(id("ar.merc[0]"))
ja2.waitIdle()
ja2.expect(vm().mercs[1].retreating or vm().mercs[1].retreated, "clicking a merc orders it to retreat")

-- Finish resolves the rest of the battle over the next frames.
if vm().show_speed then ja2.click(id("ar.finish")) end
for _ = 1, 120 do
	if vm().result ~= "" then break end
	ja2.step(1)
end
ja2.expect(vm().result ~= "", "the battle result is shown")
shots.take("autoresolve_result.png", true)
if vm().show_done then
	ja2.click(id("ar.done"))
end
ja2.waitScreen("MAP_SCREEN")
ja2.expect(ja2.screen() == "MAP_SCREEN", "back on the map screen")

-- #429: entering an already active tactical battle is not a preview. The
-- debug shortcut must refuse, leaving both the tactical and strategic state alone.
ja2.load("before-ar-parity")
ja2.waitScreen("GAME_SCREEN")
local battle = require("lib.battle")
local live = campaign.stepIntoBattle{
	sector = "B13",
	enemies = { count = 5, class = "administrator", distance = 7 },
}
local before = ja2.state()
ja2.expect(before.sector == "B13" and live.inCombat and live.ourTurn and #battle.enemies() == 5,
	"Drassen has a real tactical fight on the player's turn")
-- Give the strategic garrison a different total from the five enemies on
-- the field: FakeEncounter would overwrite it if called before the guard.
ja2.debug("campaign", {sectors = {B13 = {admins = 7}}})
local merc = battle.merc("Barry")
ja2.expect(merc and merc.life > 0, "Barry is alive in the fight")
local ok, err = pcall(ja2.debug, "autoresolve")
ja2.log(("Live auto-resolve: accepted=%s, sector=%s, mercs=%d, enemies=%d"):format(
	tostring(ok), before.sector, #battle.mercs(), #battle.enemies()))
ja2.expect(not ok and tostring(err):find("use the pre%-battle panel") ~= nil,
	"the live-battle call refuses with guidance, got " .. tostring(err))
ja2.step(3)
local after = ja2.state()
local sameMerc = battle.merc("Barry")
ja2.expect(after.screen == "GAME_SCREEN" and after.sector == before.sector and after.tactical.inCombat,
	"the refusal leaves tactical combat running instead of queuing auto-resolve")
ja2.expect(sameMerc and sameMerc.life == merc.life and sameMerc.gridNo == merc.gridNo and #battle.enemies() == 5,
	"the refusal leaves the active merc and enemies untouched")
ja2.expect(ja2.campaign().sectors.B13.admins == 7, "the refusal did not rewrite the strategic garrison")
ja2.expect(battle.select(1), "Barry can still be selected in tactical")
local crouch = ja2.tactical.run("stance.crouch")
ja2.expect(crouch.ran, "a normal tactical action is still available after refusal")
ja2.waitIdle()
