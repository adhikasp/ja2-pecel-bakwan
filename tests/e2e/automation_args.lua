-- A misspelled or misplaced argument is an error that names it (issue #460). It used to be ignored, so
-- ja2.click{ x = 1, y = 2, button = "right" } clicked the left button and said nothing.
-- docs/automation.md "Lua API".
local campaign = require("lib.campaign")

ja2.waitScreen("MAINMENU_SCREEN")
campaign.assertDataSource()

local function fails(what, words, f, ...)
	local ok, err = pcall(f, ...)
	ja2.expect(not ok, what .. " raises an error")
	for _, word in ipairs(words) do
		ja2.expect(tostring(err):find(word, 1, true) ~= nil, ("%s: the error says %q, got %s"):format(what, word, tostring(err)))
	end
end

-- The mouse's options do not belong in the locator, and the error says where they go.
for _, key in ipairs({ "button", "count", "timeout" }) do
	fails("a locator with " .. key, { "unknown key " .. key, "options table" }, ja2.click, { x = 1, y = 1, [key] = 2 })
end
fails("a misspelled key", { "unknown key idd" }, ja2.click, { idd = "main.new" })
fails("a misspelled key next to a good one", { "unknown key colour" }, ja2.find, { id = "main.new", colour = "red" })
fails("a locator with nothing to find", {}, ja2.click, {})
fails("x without y", {}, ja2.click, { x = 5 })
-- Every call that takes a locator checks it.
fails("ja2.exists", { "unknown key txt" }, ja2.exists, { txt = "New Game" })
fails("ja2.waitFor", { "unknown key txt" }, ja2.waitFor, { txt = "New Game" }, 100)
fails("ja2.waitGone", { "unknown key txt" }, ja2.waitGone, { txt = "New Game" }, 100)
fails("a locator inside a locator", { "unknown key idd" }, ja2.exists, { text = "x", within = { idd = "main" } })

-- The options table is checked the same way.
fails("an unknown option", { "unknown key buton" }, ja2.click, { x = 1, y = 1 }, { buton = "right" })
fails("an unknown button", { "pink" }, ja2.click, { x = 1, y = 1 }, { button = "pink" })
fails("options that are no table", {}, ja2.click, { x = 1, y = 1 }, "right")
fails("an unknown camera key", { "unknown key grd" }, ja2.camera, { grd = 100 })
fails("an unknown ja2.ui key", { "unknown key every" }, ja2.ui, { every = true })

-- What the documentation shows still works.
ja2.move(3, 3)
ja2.click({ x = 3, y = 3 }, { button = "right", count = 1 })
ja2.expect(#ja2.ui{ all = true } >= #ja2.ui(), "ja2.ui{ all = true } lists at least as much as ja2.ui()")
ja2.expect(not ja2.exists{ id = "no.such.thing" }, "a good locator that finds nothing is no error")
ja2.log("arguments OK")
