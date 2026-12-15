-- Replay Carmen's original dialogue after the strategic bounty has been credited.
-- Original data only; the synthetic NPC record has no payout branch.
package.path = (debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "") .. "?.lua;" .. package.path
local campaign = require("lib.campaign")
local bounty = tonumber(ja2.args and ja2.args[1]) or 30000

campaign.newGame()
campaign.hireFromAim("Ivan", "One Week", false)
campaign.landInArulco()
ja2.waitIdle()
ja2.debug("campaign", { progress = { quests = { KILL_TERRORISTS = "in_progress" } } })

local function cash()
	local sum = 0
	for _, slot in pairs(ja2.inventory("Ivan").pockets) do
		if slot.item == "MONEY" then
			sum = sum + slot.money
		end
	end
	return sum
end

local before = cash()
ja2.debug("npcs", { count = 0, profiles = { "Carmen" }, cash = bounty })
ja2.waitIdle()
ja2.debug("talk", "Carmen")

-- The new balance is only observable after the real dialogue event runs.
-- Advance through the original speech and leave room for the legacy give animation.
for _ = 1, 16 do
	ja2.wait(1000)
	local panel = ja2.popup()
	if panel.kind == "talk" and panel.talk.speaking then
		ja2.popupOp("talk", { action = "skip" })
	end
	if cash() - before == bounty then break end
end

local received = cash() - before
print(("Carmen bounty: owed $%d, received $%d"):format(bounty, received))
ja2.expect(received == bounty, ("Carmen paid $%d of the $%d owed"):format(received, bounty))
