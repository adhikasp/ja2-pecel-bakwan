-- What is on the screen, in words: read this instead of a screenshot. Needs only reads, so it changes nothing.
--   local screen = require("lib.screen")
--   print(screen.read())                    the screen that is up, whichever it is
--   print(screen.ground("Ice", 12))         the ground around a merc or a tile, people drawn on it
-- It tells what the player sees: enemies in sight, not the others (lib/battle.lua's list is not used).

local screen = {}

local COLS = 160
local STANCE = { [6] = "stand", [3] = "crouch", [1] = "prone" }

local function xy(grid) return grid % COLS, grid // COLS end
local function place(grid) return ("(%d,%d)"):format(xy(grid)) end
local function filled(s) return s ~= nil and s ~= "" end

-- The marks of the overview: people and piles in sight. The overview need not be open.
local function marks()
	local ok, o = pcall(ja2.overhead)
	return ok and o.marks or {}
end

local function centreOf(where)
	if type(where) == "number" then return where end
	if type(where) == "table" then return where.y * COLS + where.x end
	for _, m in ipairs(ja2.state().mercs) do
		if m.name == where then
			if not m.inSector then error(("screen.ground: %s is not in the loaded sector"):format(where), 0) end
			return m.gridNo
		end
	end
	if where then error(("screen.ground: no merc called %s"):format(tostring(where)), 0) end
end

local LEGEND = "# wall  w window  + shut door  ' open door  c container  T tree  f fence  F fence too high to climb  - o O cover low/half/full  "
	.. "_ floor  = road  . ground  ~ water  % deep water  \" high grass  x flagged mine  ? unseen room  0-9 our mercs (named below)  ! enemy  & other people  * pile"

-- The ground around @a where (a merc's name, a grid number or {x=,y=}; default the selected merc) with the people and
-- the piles in sight on it, then who is who and the doors. A wall belongs to the south or the east side of its tile.
function screen.ground(where, radius)
	local g = ja2.ground{ grid = centreOf(where), radius = radius or 12 }
	local over, who = {}, {}
	local function put(x, y, c) over[y * COLS + x] = c end
	local rank = { item = 1, civilian = 2, vehicle = 2, militia = 3, merc = 4, enemy = 5 }
	local list = marks()
	table.sort(list, function(a, b) return (rank[a.kind] or 0) < (rank[b.kind] or 0) end)
	local digit = 0
	for _, m in ipairs(list) do
		local x, y = xy(m.gridNo)
		if x >= g.x and x < g.x + g.w and y >= g.y and y < g.y + g.h then
			local c = "&"
			if m.kind == "enemy" then c = "!"
			elseif m.kind == "item" then c = "*"
			elseif m.kind == "merc" then
				digit = digit + 1
				c = tostring(digit % 10)
			end
			put(x, y, c)
			if m.kind ~= "item" then who[#who + 1] = ("%s %s %s%s"):format(c, filled(m.name) and m.name or m.kind, place(m.gridNo), m.onRoof and " on the roof" or "") end
		end
	end
	local out = { ("      x from %d, the ruler marks the tens"):format(g.x) }
	local ruler = {}
	for x = g.x, g.x + g.w - 1 do ruler[#ruler + 1] = x % 10 == 0 and tostring(x // 10 % 10) or " " end
	out[#out + 1] = "      " .. table.concat(ruler)
	for i, row in ipairs(g.rows) do
		local y, line = g.y + i - 1, {}
		for j = 1, #row do line[j] = over[y * COLS + g.x + j - 1] or row:sub(j, j) end
		out[#out + 1] = ("%5d %s"):format(y, table.concat(line))
	end
	if #who > 0 then out[#out + 1] = table.concat(who, "; ") end
	local things = {}
	for _, t in ipairs(g.things) do
		if t.kind ~= "window" then
			things[#things + 1] = ("%s (%d,%d)%s%s"):format(t.kind, t.x, t.y, t.side and " " .. t.side or "", t.open and " open" or "")
		end
	end
	if #things > 0 then out[#out + 1] = table.concat(things, "; ") end
	return table.concat(out, "\n")
end

-- What the characters of screen.ground mean.
function screen.legend() return LEGEND end

-- The last @a n messages of the log.
local function messages(out, n)
	local m = ja2.messages()
	for i = math.max(1, #m - n + 1), #m do out[#out + 1] = "msg: " .. tostring(m[i]) end
end

local function tactical(out, radius)
	local st = ja2.state()
	local t, pv, vm = st.tactical, ja2.playerView(), ja2.viewModel("tactical")
	local time = st.time or {}
	out[#out + 1] = ("tactical %s, Day %s %02d:%02d, %s"):format(tostring(st.sector), tostring(time.day), time.hour or 0, time.minute or 0,
		t.inCombat and (t.ourTurn and (t.interrupt and "INTERRUPT" or "OUR TURN") or "ENEMY TURN") or "real time")
	local cards = {}
	for i, c in ipairs(vm.cards or {}) do cards[c.name] = { i = i, c = c } end
	for _, m in ipairs(st.mercs) do
		if m.inSector and m.life > 0 then
			local card = cards[m.name]
			out[#out + 1] = ("%-8s %d/%d%s e%d ap%d %s %s%s"):format(m.name, m.life, m.lifeMax, m.bleeding > 0 and " bleeds " .. m.bleeding or "",
				m.energy, m.ap, STANCE[m.stance] or tostring(m.stance), place(m.gridNo),
				card and (" card %d%s"):format(card.i, filled(card.c.ammo) and " ammo " .. card.c.ammo or "") or "")
		end
	end
	for _, e in ipairs(pv.inSight) do
		out[#out + 1] = ("SEEN  %s%s %s, %s"):format(place(e.gridNo), e.level > 0 and " on the roof" or "", STANCE[e.stance] or tostring(e.stance), tostring(e.health))
	end
	for _, r in ipairs(pv.remembered) do
		out[#out + 1] = ("last %s %s%s, %s turns ago"):format(r.how, place(r.gridNo), r.level > 0 and " on the roof" or "", tostring(r.turnsAgo))
	end
	local people = {}
	for _, m in ipairs(marks()) do
		if m.kind == "civilian" or m.kind == "militia" or m.kind == "vehicle" then
			people[#people + 1] = ("%s %s"):format(filled(m.name) and m.name or m.kind, place(m.gridNo))
		end
	end
	if #people > 0 then out[#out + 1] = "others in sight: " .. table.concat(people, "; ") end
	local ok, ground = pcall(screen.ground, nil, radius)
	out[#out + 1] = ground
	if not ok then out[#out] = "no ground: " .. tostring(ground) end
end

local function map(out)
	local v = ja2.viewModel("mapscreen")
	out[#out + 1] = ("map: %s %s, %s%s, time %s%s"):format(v.day, v.clock, v.money, filled(v.income) and " " .. v.income or "", v.rate, v.paused and ", stopped" or "")
	local mercs = {}
	for _, m in ipairs(ja2.state().mercs) do mercs[m.name] = m end
	for _, r in ipairs(v.team) do
		local m = mercs[r.name]
		out[#out + 1] = ("%-8s %s%s%s in %s%s, %s left"):format(r.name, m and ("%d/%d"):format(m.life, m.lifeMax) or "",
			m and m.bleeding > 0 and " bleeds " .. m.bleeding or "", " " .. r.assignment, r.location,
			filled(r.destination) and r.destination ~= "-" and " to " .. r.destination or "", tostring(r.contract))
	end
	out[#out + 1] = ("selected %s %s, %s, mercs %s, enemies %s, piles %s, loyalty %s"):format(v.s_code, v.s_name, v.s_sub, v.s_mercs, v.s_enemy,
		v.s_items, tostring(v.s_loyalty)) .. (filled(v.s_mine) and ", mine " .. v.s_mine or "") .. (filled(v.s_training) and ", training " .. v.s_training or "")
	local enemies, militia = {}, {}
	for _, s in ipairs(v.sectors) do
		if filled(s.enemy) then enemies[#enemies + 1] = s.code .. "=" .. s.enemy end
		if filled(s.militia) then militia[#militia + 1] = s.code .. "=" .. s.militia end
	end
	out[#out + 1] = "enemy marks: " .. (#enemies > 0 and table.concat(enemies, " ") or "none")
	if #militia > 0 then out[#out + 1] = "militia: " .. table.concat(militia, " ") end
	if v.pb_open then
		out[#out + 1] = ("BATTLE %s %s: enemies %s, our mercs %s, militia %s; auto %s, enter %s, retreat %s"):format(v.pb_title, v.pb_sector, v.pb_enemy,
			v.pb_mercs, v.pb_militia, tostring(v.pb_can_auto), tostring(v.pb_can_enter), tostring(v.pb_can_retreat))
	end
	for _, k in ipairs{ "banner", "banner_sub", "ui_message", "modal_title", "modal_lead", "update_title" } do
		if filled(v[k]) then out[#out + 1] = k .. ": " .. v[k] end
	end
end

-- Any other screen: the text on it and what can be clicked.
local function plain(out)
	local seen = {}
	for _, t in ipairs(ja2.texts()) do
		if filled(t.text) and not seen[t.text] then
			seen[t.text] = true
			out[#out + 1] = t.text
		end
	end
	local buttons = {}
	for _, e in ipairs(ja2.ui()) do
		if e.enabled ~= false and filled(e.id or e.text) then buttons[#buttons + 1] = e.id or e.text end
	end
	if #buttons > 0 then out[#out + 1] = "click: " .. table.concat(buttons, ", ") end
end

-- The menu or panel that is open over the tactical screen, on one line, or nil.
local function popup()
	local p = ja2.popup()
	local kind = p.kind
	if not filled(kind) or kind == "none" then return nil end
	if kind == "talk" then
		return ("TALK: %s%s: %s"):format(p.talk.name, p.talk.speaking and " is speaking" or " waits", p.talk.line)
	elseif kind == "exit" then
		return "MENU: exit" .. (p.exit and p.exit.to and " to " .. tostring(p.exit.to) or "")
	end
	return "MENU: " .. kind
end

-- The screen that is up as text. @a options: radius (of the ground in tactical, 12), messages (how many, 5).
function screen.read(options)
	options = options or {}
	local st, name, out = ja2.state(), ja2.screen(), {}
	if st.messageBox then out[#out + 1] = "BOX: " .. tostring(st.messageBoxText) end
	local aid = st.tactical and st.tactical.autoBandage
	if aid == "complete" then out[#out + 1] = "FIRST AID WINDOW: finished, waits for Done"
	elseif aid then out[#out + 1] = "FIRST AID WINDOW: " .. aid end
	if name == "GAME_SCREEN" then
		out[#out + 1] = popup()
		tactical(out, options.radius)
	elseif name == "MAP_SCREEN" then map(out)
	else
		out[#out + 1] = name
		plain(out)
	end
	messages(out, options.messages or 5)
	return table.concat(out, "\n")
end

return screen
