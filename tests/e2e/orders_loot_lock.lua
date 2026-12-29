-- A locked cupboard and a trapped one through orders.loot (lib/orders.lua) with its `lock` option: what it says when the
-- lock holds, when the tool is missing and when the trap goes off, and what lies inside once it is open.
-- docs/automation.md "Orders".
local campaign = require("lib.campaign")
local battle = require("lib.battle")
local changes = require("lib.changes")
local orders = require("lib.orders")

local LOCKED, TRAPPED = 13563, 13876 -- two cupboards in C13

ja2.waitScreen("MAINMENU_SCREEN")
campaign.assertDataSource()
campaign.startWithTeam({ "Barry", "Ivan" })
campaign.enterSector{ sector = "C13", clear_enemies = true }

local function expect(what, r, ok, why)
	ja2.log(("%s: %s %s\n%s"):format(what, r.why, r.message or "", changes.describe(r.changes)))
	ja2.expect(r.ok == ok and r.why == why, ("%s: expected %s, got %s (%s)"):format(what, why, r.why, tostring(r.message)))
	ja2.expect(ja2.popup().kind == "none" and not ja2.state().messageBox, what .. ": no menu and no box is left open")
	return r
end

for _, item in ipairs({ 71, 72 }) do ja2.debug("item", LOCKED, item) end
ja2.debug("lock", LOCKED)
ja2.step(4)
expect("by hand", orders.loot("Barry", LOCKED), false, "locked")
expect("without a crowbar", orders.loot("Barry", LOCKED, { lock = "crowbar" }), false, "crowbar")
expect("without a key", orders.loot("Barry", LOCKED, { lock = "keyring" }), false, "key")
expect("a trap that is not there", orders.loot("Barry", LOCKED, { lock = "examine" }), false, "locked")

-- With his boot, as often as it takes. The kick that opens it shows what is inside, as an open cupboard does.
local r
for _ = 1, 40 do
	r = orders.loot("Barry", LOCKED, { take = "none", lock = "boot" })
	if r.why ~= "locked" then break end
end
expect("the boot", r, true, "looked")
ja2.expect(r.items and #r.items == 2, "both magazines are in it")
r = expect("the magazines", orders.loot("Barry", LOCKED), true, "taken")
ja2.expect(r.taken.CLIP9_15 and r.taken.CLIP9_30, "he has both")

-- A trap nobody has looked for goes off.
ja2.debug("lock", TRAPPED, 3)
ja2.step(2)
local life = battle.merc("Ivan").life
expect("the trapped one", orders.loot("Ivan", TRAPPED, { lock = "boot" }), false, "trapped")
ja2.expect(battle.merc("Ivan").life < life, "Ivan is hurt")
