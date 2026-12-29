# Driving the game headless: scripts, sessions and `ja2ctl`

The game can run with no window and no audio device, driven by a Lua script
or, command by command, from the shell. It is the real game (same screens, same
rules, same save files), not a mock, so this is useful for end-to-end tests,
reproducing bugs, and letting an agent play or inspect the game.

```bash
python tools/ja2ctl.py start                   # boot a headless session (to the main menu)
python tools/ja2ctl.py ui                      # what can be clicked right now?
python tools/ja2ctl.py text                    # what text is on screen?
python tools/ja2ctl.py click "New Game"        # click by label (or: click 320 240)
python tools/ja2ctl.py shot                    # screenshot -> prints the PNG path
python tools/ja2ctl.py state                   # screen, time, money, sector, mercs
python tools/ja2ctl.py stop

python tools/ja2ctl.py run tests/e2e/new_game_to_tactical.lua --isolated   # one-shot script
```

The design rationale is in [plan/headless-automation.md](plan/headless-automation.md).

## How it works

- **Virtual time.** In automation mode the clock only moves when the driver
  steps frames (1/60 s of game time per frame by default). Between commands the
  game is frozen, and when a script waits it runs as fast as the CPU allows:
  starting a campaign, hiring a merc and landing in Omerta takes about 45 s
  of game time and under 2 s of wall-clock time.
- **Headless.** No window or renderer is created. The game still draws every
  frame into its CPU-side frame buffer, so screenshots and pixel reads are
  exact. Composing the finished picture (the dirty regions, then the native UI
  layer blended over them) only happens when something reads it — a
  screenshot, a pixel, the text on screen — so stepping a wait of thousands of
  frames costs no pixel work at all, which is what keeps the resolution matrix
  fast. Animations follow the same rule: a transition that blocks the game loop
  (the sector-load zoom, the pre-battle and laptop ones) draws nothing for a
  headless run — its frames are rendered for nobody, since a read cannot happen
  while it runs — and only its end state is drawn; a loading screen draws one
  frame per progress step to a window and none to a headless run. Each frame is
  still *counted*, so the animation costs exactly the game time it always did.
  Pass `-show` (or `ja2ctl ... --show`) to watch in a window instead; a
  window presents every frame as it is stepped.
- **Real sound timing without a device.** Sounds are consumed in step with
  virtual time, so speech, dialogue and "is the merc still talking" behave as
  in normal play.
- **Reproducible.** The random number generator is seeded (`-seed`, default
  1), and real keyboard/mouse input is ignored while a driver is in control.
  The same script with the same seed produces the same frames
  (`tests/e2e/check_determinism.py` checks this).
- **Reading the screen as data.** Every string the game prints is recorded
  and checked against the final frame, so `texts()` returns what is actually
  visible. Every clickable mouse region and button is listed with a label:
  its text, the caption drawn on or beside it (like an HTML `<label>`), its
  tooltip, or a name set in code (`button->SetName("Close help")`) for
  image-only widgets.
- **Knowing when the game is idle.** "Idle" means no screen change or fade
  pending, no laptop page "loading", no window animating, nobody talking,
  no helicopter drop, nobody walking, no enemy turn in progress, and no
  native-UI scroll still moving, for a few frames in a row. `waitIdle()`
  replaces fixed sleeps. A walk stopped for lack of AP is idle once other
  activity settles; its saved Continue Path target does not hold the wait open.
  A native-UI *animated* scroll (RmlUi's smooth-scroll
  controller) counts as in flight while the page keeps moving, and the wait
  for it is bounded, so a scroll that never settles cannot hold it open; an
  instant scroll (a scrollbar thumb drag, Tab's `ScrollIntoView`) is already
  where the gesture left it and is not waited for.

## Command line

Flags for the `ja2` binary (any other flag, such as `-res 1280x720` or
`-gamedir`, works as usual):

| Flag | Meaning |
|---|---|
| `-run FILE` | Run a Lua script (or a legacy `.txt` e2e script) and exit with its result. `-uitest FILE` is an alias. |
| `-serve PORT` | Serve requests on `127.0.0.1:PORT` (`0` = any free port) until told to shut down. |
| `-session-file F` | With `-serve`: write `{"port":..,"pid":..}` to F once listening. |
| `-load SAVE` | Load this save (file name without `.sav`) before handing over. |
| `-seed N` | Random seed (default 1). |
| `-show` | Show a window instead of running headless. |
| `-home DIR` | Use DIR instead of the normal config/save directory (same as `JA2_HOME=DIR`). |
| `-log FILE` | Write the log to FILE. Without it the game logs to `ja2.log` in the temp directory, shared by everything that runs; `ja2ctl` always passes its own. |
| `-out DIR` | Where relative screenshot paths go. |
| `-arg VALUE` | Passed to the script as `ja2.args[n]`. Repeatable. |
| `-lua-path DIR` | Also look for `require()`d modules in DIR. Repeatable. |
| `-no-intro` | Skip the splash screen and intro videos. |
| `-frame-ms MS` | Game time per frame (default 16.667). |
| `-timeout S` | Kill the process after S seconds of wall-clock time. |
| `-freeze-wall-clock INSTANT` | Pin the **wall** clock (as opposed to `-frame-ms`, which pins game time): seconds since the epoch, or an ISO-8601 UTC instant like `2001-02-03T04:05:06Z`. For the time the UI *shows* — a save's filename, its "Today 19:47" — rather than time the engine measures. A frozen instant is always rendered in UTC, so the machine's timezone cannot change what is printed. |
| `-version-label TEXT` | The version string the UI shows. The default is the build's, `git rev-parse --short HEAD` included, which is right for a bug report but makes any screen showing it differ per commit. |

The last two exist so a run is reproducible on another machine; see
[tests/e2e/golden/README.md](../tests/e2e/golden/README.md#why-a-golden-image-is-portable),
which is what `check_resolution.py` passes them for.

The driver takes over once the game is ready: at the main menu, or in the
loaded save with `-load`.

Exit codes: `0` passed, `1` an expectation failed, `2` script or setup error,
`3` the game threw, `4` a wait timed out (or the watchdog fired). A failing
script prints the error with a Lua stack trace and saves `failure.png` in the
output directory.

## `ja2ctl`

`tools/ja2ctl.py` (Python 3, standard library only) manages sessions and talks
to them. It finds the binary in `_bin/` or `build/` (or `$JA2_BIN`) and on
Windows adds the MSYS2 MinGW runtime to `PATH` for the game.

Each worktree gets sessions of its own: the session root and the default session
name are derived from the checkout (`~/.ja2ctl/sessions/<worktree-id>/<name>`,
where `<worktree-id>` is the repo folder name plus a short hash of its path), so
two agents in two worktrees never see, stop or reuse each other's sessions.
Override the root with `$JA2CTL_SESSIONS` and the name with `-s NAME` or
`$JA2CTL_SESSION`.

A session is a directory of its own: a home directory (a `ja2.json` pointing at
the game data from your normal `ja2.json`), save games, screenshots, and its own
`ja2.log` — `ja2ctl log` prints it, so nothing runs against a shared log file.
Sessions are independent processes, each on a free port handed out by the OS
(never a fixed one), so any number can run side by side. A session whose game
process has died is reaped on the next `start` or `stop --all`.

Starting a session again under the same name keeps its **saved games** and nothing
else: settings, screenshots and the log start new, so a session behaves the same way
each time. `start` says how many saves it kept. `start --fresh` deletes them too and
names what it deletes. `run --isolated` has a throwaway home and never sees them.

The game outlives the terminal that started it, an ssh connection to Windows included
(the game leaves the job object sshd kills at logout). Where the job does not allow
that, `start` says that the session ends with the connection.

| Command | |
|---|---|
| `start [--load SAVE\|FILE.sav] [--seed N] [--show] [--res WxH] [--saves DIR] [--fresh]` | Start a session. The saved games of its last run stay unless `--fresh` is given. `--load` also accepts a path to a `.sav` file. `--saves` shares a save directory. |
| `stop [--all]`, `list` | `--all` stops this worktree's sessions and reaps the dead ones. |
| `log [-n N] [--path]` | The session's game log, last N lines, or just its path. Works after the session has stopped. |
| `screen`, `state`, `ui [--all]`, `text` | Look. Native elements show as `native` with their `#id`. |
| `audit` | Layout problems: legacy regions off screen and the native layout audit. |
| `native`, `uimode KEY legacy\|native\|default`, `uiscale S`, `vm NAME` | The native UI: state, per-screen `ui_mode`, UI scale, a view model's fields. |
| `click / rclick / dblclick / hover / wait-for / find TARGET [--exact] [--index N] [--id]` | TARGET is a label or text, `X Y`, or a native element id as `#credits.back` (or with `--id`). |
| `wait-gone TARGET` | |
| `key COMBO [TIMES]`, `type TEXT` | Keys such as `ESC`, `enter`, `space`, `pause`, `alt+c`, `ctrl+s`. |
| `move X Y`, `drag X0 Y0 X1 Y1`, `wheel DY` | |
| `step [N]`, `wait MS`, `wait-idle [MS]`, `wait-screen NAME [MS]` | Advance game time. |
| `shot [PATH]`, `pixel X Y` | |
| `saves`, `save NAME [DESC]`, `load NAME` | |
| `eval LUA` | Run any Lua in the session; `return` a value to print it. |
| `run SCRIPT [--isolated] [--load ..] [--out DIR] [--arg V]` | One-shot run without a session. `--isolated` uses a fresh throwaway home. Every run writes a log of its own (never the shared `ja2.log` of the temp directory); a failing run keeps it and prints the path. |

Every reply ends with a status line such as
`[MAP_SCREEN frame 545 t=9099ms idle]`. `--json` prints the raw reply.

`ja2ctl start` passes `-lua-path tests/e2e`, so the test helpers work
interactively:

```bash
python tools/ja2ctl.py eval 'return require("lib.campaign").startWithMerc("Barry").sector'
```

## The Lua API

Scripts get a global `ja2` table. Waits and input advance game time; anything
that can wait takes an optional timeout in milliseconds of game time. A wait for
a locator also gives up on the wall clock, after three times its timeout and at
least 30 seconds: game time crawls on a slow renderer, and a wrong id should not
hold a script for minutes.

**Time**

| | |
|---|---|
| `ja2.step([n])` | Advance n frames (default 1); returns the frame number. |
| `ja2.wait(ms)` | Advance ms of game time. |
| `ja2.waitIdle([timeout])` | Until the game is idle (see above). |
| `ja2.waitScreen(name, [timeout])` | Until `ja2.screen() == name` and idle. |
| `ja2.waitFor(locator, [timeout])` | Until the locator resolves to something enabled that nothing covers; returns it. The error says when it is there but disabled, or covered, and by what. |
| `ja2.waitGone(locator, [timeout])` | Until it no longer resolves. |
| `ja2.waitUntil(fn, [timeout], [what])` | Until `fn()` returns true. |
| `ja2.waitPixel(x, y, "#rrggbb", [tol], [timeout])`, `ja2.waitStable(x, y, [timeout])` | Pixel-based waits. |
| `ja2.frame()`, `ja2.time()` | Frames stepped, game milliseconds elapsed. |
| `ja2.reseed([seed])` | Reset the RNG to a defined state: everything after a flow point is a function of `seed` (or the run's `-seed`) alone, not of how many incidental numbers the screens driven before it drew. The campaign steps call it at a new game and entering the map; staging a battle reseeds itself ([`e2e-tactical-battles.md`](plan/e2e-tactical-battles.md), issue #177). |
| `ja2.composes()` | Full frames rendered (composes) since start-up: a headless session composes on demand, so this is what a load or an animation is allowed to cost. |

**Input.** Each call takes the frames a real user would take (move, press,
release).

| | |
|---|---|
| `ja2.click(locator \| x, y, [{button="right", count=2, timeout=ms}])` | Waits for the target as `ja2.waitFor` does, then clicks its centre. Returns what was clicked. |
| `ja2.rclick`, `ja2.dblclick`, `ja2.hover` | Same arguments. |
| `ja2.move(x, y)`, `ja2.mousedown([btn])`, `ja2.mouseup([btn])`, `ja2.drag(x0, y0, x1, y1)`, `ja2.wheel(dy, [x, y])`, `ja2.mouse()` | `btn` is `"left"` (default), `"right"` or `"middle"`; `mousedown`/`mouseup` hold a button across frames (a scrollbar drag, RmlUi's middle-button autoscroll). |
| `ja2.key(combo, [times])`, `ja2.keydown(key)`, `ja2.keyup(key)` | `"ESC"`, `"enter"`, `"f1"`, `"a"`, `"alt+c"`, `"shift+tab"`, ... |
| `ja2.type(text)` | Types like a keyboard: a key event and a text event per character. |

**Locators.** Either a string (case-insensitive substring of a label, button
text, tooltip, name, or any text on screen), or a table:
`{text=..., exact=true, index=2, within={x=,y=,w=,h=}}`, `{id="credits.back"}` (a native element by id) or `{x=, y=}`. Whole
matches win over partial ones, then reading order. Only things a click would
actually reach count: a button behind a modal dialog does not.

An unknown name in a locator or an options table is an error that lists the names there
are, so a misspelt `whithin` does not click something else. `button`, `count` and
`timeout` belong in the options table after the locator:
`ja2.click({id="map.next"}, {button="right"})`.

**Looking**

To know what is on the screen, read it as text: `print(require("lib.screen").read())` (`tests/e2e/lib/screen.lua`)
gives the squad, the enemies in sight, the ground around the selected merc with the people on it and the last
messages in tactical; the clock, the team, the enemy marks and an open battle panel on the map; the texts and buttons
on any other screen. A screenshot is for how something looks.

| | |
|---|---|
| `ja2.screen()` | `"MAINMENU_SCREEN"`, `"LAPTOP_SCREEN"`, `"MAP_SCREEN"`, `"GAME_SCREEN"` (tactical), `"MSG_BOX_SCREEN"`, ... |
| `ja2.idle()` | |
| `ja2.ui([{all=true}])` | Clickable elements: `{kind, label, text, name, help, x, y, w, h, enabled, clickable}`. Native ones come first with `kind = "native"`, `id` (their element id), `role`, `focused` and, when another element would take the click, `coveredBy` (the id of that one). |
| `ja2.texts()` | Visible text: `{text, x, y, w, h}`. |
| `ja2.find(locator)`, `ja2.exists(locator)` | |
| `ja2.pixel(x, y)`, `ja2.pixelIs(x, y, "#rrggbb", [tol])` | |
| `ja2.screenshot(path)` | PNG; relative paths go to `-out`. Returns the full path. |
| `ja2.state()` | `screen, frame, ms, idle, dataSource, messageBox, messageBoxText, time{day,hour,minute,totalMinutes,totalSeconds,paused,compressed}, money, sector, laptopMode, preBattle{active, sector, enemyCount, canEnter, canRetreat, canAuto}, vehicles[{name,sector,destination,betweenSectors,passengers,helicopter,airborne}], tactical{inCombat,currentTeam,ourTurn,interrupt,enemyInSector,attackBusy,autoBandage, enemies[{id,name,class,life,lifeMax,gridNo,dead,level,direction,stance,morale,aimorale,ap,known,visible,los,cover,screenX,screenY}], militia[{name,class,life,lifeMax,gridNo,dead,level,direction,stance,morale,aimorale,ap}], civilians[{name,profile,life,gridNo,dead}]}, mercs[{name,profile,sector,assignment,assignmentName,life,lifeMax,bleeding,bandaged,medkits[{slot,item,count,status,points}],energy,energyMax,betweenSectors,path,vehicle,inSector,gridNo,finalDestination,action,treating,level,direction,stance,morale,ap,maxAp,screenX,screenY}]` — `dataSource` is `synthetic` for a generated `Data/` tree (tools/assets/synthetic.py leaves a `SYNTHETIC` marker) and `real` otherwise, so a log or a screenshot says which game data the run used. A wound is `lifeMax - life`: `bleeding` is the part still open, `bandaged` the part that is dressed but not healed; both are there on the map screen as well. `action` is what a merc still has to do when he gets there (`"PICKUPITEM"`, `"OPENDOOR"`, `"GIVEAID"`, `"TALK"`, …) and missing when nothing waits: with one he can stand still for a second while he gets up for it. `treating` is the name of whoever he is giving first aid to at the moment. `medkits` lists the medical kits a merc carries: `status` is the condition of the first one in the stack in percent, `points` the sum over the stack, which is what first aid uses up. `interrupt` is true while one side interrupts the other's turn. `autoBandage` is `"working"` or `"complete"` while the game's automatic first aid is up, else nil. `enemies` holds **every** living enemy, seen or not (a killed one leaves the list with its corpse): use `ja2.playerView()` to play fair |
| `ja2.playerView()` | The enemies as the player knows them: `inCombat, ourTurn, inSight[{name,gridNo,level,direction,stance,health,tank,screenX,screenY}]` with `health` as the word the HUD shows and `tank` true for a tank, and `remembered[{gridNo,level,how,turnsAgo,screenX,screenY}]`, the places where one was last `"seen"` or `"heard"`. See [Playing a fight](#playing-a-fight). |
| `ja2.battleReport()` | The battle in the loaded sector as data (`nil` until one has started): `started, finished, sector, outcome` (`player`/`enemy`/`draw`/`unresolved`), `endedBy` (`wiped_out`/`lull`/`in_progress`), `rounds, seconds, contactSeconds, firstCasualtySeconds, firstBreakSeconds, disengageSeconds`, `objective{grid,side,held}`, and per-side `player`/`enemy` tallies `{soldiers,alive,dead,wounded,lifeStart,lifeEnd,shots,hits,impacts,damageDealt,damageTaken,breaks}` — see [plan/ai-evaluation.md](plan/ai-evaluation.md). |
| `ja2.gridPos(gridNo, [level])` | Screen point to click to hit that tactical tile. |
| `ja2.gridAt(x, y)` | Tactical tile under a screen point (or -1). |
| `ja2.camera([spec])` | The tactical camera (#38). Reads `x, y` (fractional world coordinates), `tileX, tileY, onTileCentre, viewport, view, zoom, zoomQ, uiScale, layered`, the eased centring move `target/animating/settled` and the game's `slide{active, target}`. Writes: `{ x, y }` or `{ grid = n }` **ease** the centre there, `{ instant = true }` places it at once, `{ slideTo = n }` starts the game's own slide. An ease counts as in flight for `ja2.waitIdle()`. |
| `ja2.ground([spec])` | The tactical ground as text, one character per tile: `{x, y, w, h, rows{"..."}, things{{kind, x, y, gridNo, side, open}}}`. `spec` is `{ grid = n }` or `{ x =, y = }` with `radius` (12); by default the selected merc, else the middle of the view. `things` lists the doors, windows and containers; `side` says on which edge of the tile a door or window is. It shows what the player can see: a room nobody has looked into is `?`, and locks, traps and mines are left out; only a mine with a blue flag on it is there. The characters are in `Automation/GroundPicture.h`. |
| `ja2.overhead()` | The overhead map as data, open or not: `marks{{kind, x, y, gridNo, name, selected, onRoof}}` of the mercs, enemies, militia, civilians, vehicles and piles in sight, the squad, the view box and the hover. |
| `ja2.los(fromGrid, toGrid, [fromLevel], [toLevel])` | Is there an unobstructed line of sight between two tiles? A wall or a closed door blocks it; independent of distance and of who is looking. |

**Game**

| | |
|---|---|
| `ja2.saves()` | Loadable save names. |
| `ja2.load(name, [timeout])` | Loads through the game's own load path (main menu or in game) and waits until done. |
| `ja2.save(name, [description])` | From the map screen or tactical. Refused where the game itself does not let the player save, for example while the pre-battle panel waits for an answer. |
| `ja2.saveVersion(name)` | The save version stored in a saved game's header (`SAVE_GAME_VERSION` for a save this build wrote). It exists so a test can restore the exact value it found instead of hardcoding one; `ja2.debug("saveversion")` rewrites it. |
| `ja2.quit()` | |
| `ja2.game.npcs()` | The native people registry ([plan/living-world-npc.md](plan/living-world-npc.md)): `{id, name, kind, homeSectors, placedAtStart, quests[{id, name, role}]}` per named character. |
| `ja2.game.quests()` | The native quest registry: `{id, name, title, status, selfResolving, givers[], resolvers[], dialogue[], prerequisites[], reward, reputationHook, deedHook, note}` per quest. `status` is the live `gubQuest` value (`NOT_STARTED`, `IN_PROGRESS`, `DONE`), so a script can assert a transition: `ja2ctl eval 'return ja2.game.quests()'`. |

**Checks**

| | |
|---|---|
| `ja2.assertInsideScreen()` | Fails (exit 1) if any mouse region or button lies outside the screen, or the native layout audit finds a problem (see *Native UI*). `ja2.assertLayout()` is the same; `ja2.layoutProblems()` lists them. |
| `ja2.setVideo{res="1280x720", uiscale=1, worldzoom=0, window=, filter=}` | Changes the video settings at runtime like the Video options do (the current screen is built again); returns the new `screenSize()` plus `uiScale`, `worldZoom`, `layered`. Headless: `res` is the canvas, and the UI scale only applies with a `worldzoom` other than the UI scale. Nothing is written to ja2.json. |
| `ja2.screenSize()` | `{w, h, stdX, stdY}`: screen size and where the classic 640x480 area starts. |
| `ja2.mapSector(x, y)` | `{x, y, w, h, cx, cy}`: where the strategic map shows sector (x, y) (1..16, A = 1), in screen pixels. The map is scaled on big screens, so use this rather than fixed coordinates. |
| `ja2.expect(value, message)` | Fails the script (exit 1) unless value is truthy. |
| `ja2.check(value, message)` | Records a failure and carries on; the script exits 1 at the end. |
| `ja2.log(...)` | To stderr and the log. |
| `ja2.args` | Values of `-arg`. |
| `ja2.worldEquivalence([dir], [{gpu=true, cache=false, scroll={tx,ty}}])` | Phase 8: the current view by the software renderer, the recorded pipeline on the CPU and on the GPU; pixel diffs, op counts, timings, PNGs to `dir`. `cache` records with the static cache on, and `scroll` moves the camera that many tiles between priming it and recording the frame under test (the cache-across-camera-moves guard). |
| `ja2.setWorldRenderer(name)` / `ja2.worldRenderer()` | Switch the world renderer (`software`, `gpu`, `pipeline`; the latter two need the world as a layer: `--worldzoom`, or start with `JA2_WORLD_RENDERER`) / what is active and last-frame stats (instances, `recordMs`, `stripsRecorded`/`stripsReused` for the static cache, `gpuSkipped` when the GPU found the target already held the frame). |
| `ja2.pick()` | What the mouse picks in tactical: `{grid, interactive, target}`. |
| `ja2.debug("light", level, nightLights)`, `("item", grid, item)`, `("mine", grid)`, `("lock", grid, [trapLevel])`, `("corpse", grid, dir)`, `("roof", grid)`, `("explosion", grid, [item])` | Renderer test scenes: ambient light, an item or a corpse on the ground, an armed enemy mine in it, a lock (and a trap) on the cupboard or door there, a room's roof taken off, a live explosion (item defaults to a tear-gas grenade, translucent from its first frame). |
| `ja2.debug("flashitem", grid, [item])` | An unseen item at `grid` that is then spotted, so the new-item locator (and the list beside it) plays; read it back with `ja2.overlays()`. |
| `ja2.debug("civquote")` | The first anonymous civilian in the sector says his line (stage one with `ja2.debug("npcs", {count = 1})`); `ja2.overlays().speech` is the bubble. |
| `ja2.debug("arrows", flags)`, `("burst", [grid, [grid]])` | Hold the up/down arrows (the `ARROWS_*` bits of `Interface.h`; a standing override, `ja2.debug("arrows")` clears it) over the selected merc, or one or two burst impacts on the ground; `ja2.debug("burst")` clears them. Read back with `ja2.overlays()`. |
| `ja2.overlays()` | The tactical world overlays as data (issue #322): `{ paused, locators = {{kind, tone, frame, gridNo, x, y}}, bursts, arrows = {{dir, climb, tones}}, band = {l,t,r,b}\|nil, pools = {{pointer, gridNo, hidden, items = {{item, name, count}}}}, speech = {{text, x, y}} }`. x, y are world pixels, the band is in canvas pixels. |
| `ja2.debug("doormenu", [grid])`, `("pickupmenu")` | Tactical menus directly: the door menu (the nearest door, or the one at `grid`) and the pick-up menu on a small pile of tools at the merc's feet. |
| `ja2.debug("battle", spec)` | Stage a tactical fight in the loaded sector — enemies, gear, skill points, placement, combat — see [plan/e2e-tactical-battles.md](plan/e2e-tactical-battles.md). Fields: `enemies` (count or `{count,class,weapon,distance,grids,units}`), `class`, `weapon`, `enemy_weapon`, `armour`, `distance`, `clear`, `start`, `militia` (a count, or `{count,class,grids,units}`: the player's own AI soldiers, `class` `"green"`/`"regular"`/`"elite"`, staged on their own grids and replacing the sector's militia), `objective` (`{grid, side = "player"|"enemy"}`: the tile the battle is fought over, for `ja2.battleReport()`), and `our` (per-merc `{name,weapon,armour,grid,direction,items,stats,attachments,lbe,pockets,ammo,condition}`). `units` is a list `{{grid,class,weapon,direction,body}, ...}` for pin-point, staggered placements; it overrides `count`/`grids`. `body = "tank"` puts a tank there. |
| `ja2.debug("autoresolve")` | Stage an auto-resolve encounter in the loaded sector. It refuses an active battle or an empty/incomplete friendly roster before changing game state. For an existing encounter, use the game's pre-battle panel where auto-resolve is allowed. |
| `ja2.debug("uilock")`, `("endcombat")` | Take the lock an action of our own merc holds over the tactical screen, without the action (`ja2.cursor().shape` is `"busy"`), and let the fight fade out where it stands. |
| `ja2.debug("interrupt", [name])` | The first enemy of the sector, or the named person of any other team, gets an interrupt on the selected merc, in our turn, but no action points: it stays hidden from the player from start to end. |
| `ja2.debug("jam")` | The next shot of one of our guns jams it. |
| `ja2.debug("fire", gridNo)` | Order the selected merc to shoot at a tile through the real fire-weapon event. |
| `ja2.debug("camera", gridNo)` | Center the tactical view on a tile (normally it follows the selected merc), so a scenario can watch a fight its merc is not at; the next player turn may slide the view back, so call it right before a screenshot. |
| `ja2.loadout(name)` | The equipment schema a merc carries: `weapon`, `ammo`, `ammoType`, `rounds` of `capacity`, `jammed` (a gun in the hand only), `condition`, `attachments` keyed by slot role, `lbe` keyed by kind, `pockets` keyed by pocket, and `armour` by where it is worn with its condition. |
| `ja2.debug("lane", spec)` | Stage a range lane in the loaded sector: one shooter, one target at an exact distance, a fixed seed, both wearing the loadouts given. Fields: `distance` (default 8, and never inside the messy-death range, where one hit can end a soldier), `seed`, `shooter` and `target` (each a loadout table — `name`, `weapon`, `ammo`, `condition`, `attachments`, `lbe`, `pockets`, `armour`, `stats`). The target is a dummy: full health, its armour restored before every shot. See [tests/e2e/README.md](../tests/e2e/README.md). |
| `ja2.debug("laneShot")` | Order one shot down the lane, against the dummy restored to full health and full-condition armour. Returns true when ordered; the reason a refusal happened is in `ja2.lane().refusal`. |
| `ja2.lane()` | The lane and every shot fired down it: the geometry (`shooter`, `target`, `distance`, `targetGrid`, `weapon`, `ammo`, `ammoType`, `condition`, `rounds`, `targetArmour`) and `shots`, one entry per trigger pull with `chanceToHit`, `roll`, `hit`, `impacted`, `noiseVolume`, `conditionBefore`, `conditionAfter`, `wear`, `distance`, `hitLocation`, `impactBeforeArmour`, `armourProtection`, `damage` and `penetrated`, plus `summary` (`shots`, `hits`, `impacts`, `damage`, `protection`, `penetrated`, `noise`). |
| `ja2.debug("campaign", spec)` | Author a whole campaign state on the live globals (money, clock, difficulty, towns, sectors, roster, gear, quests/facts), so a save taken after staging is a real save — see [plan/e2e-campaign-state.md](plan/e2e-campaign-state.md). Staged `money` updates the current balance and the finance file’s balance header without adding or changing ledger entries, so the next real transaction applies its own delta to that amount. Per merc: `sector`, `assignment` (`"squad"`, `"squad_2"`, `"doctor"`, `"patient"`, `"repair"`, `"train_self"`, ...), `contract_days_left`, `weapon`, `armour`, `health`, `life` (a wound, below the max), `energy` (current and max breath, for a tired merc), `stats` (with `life` and `bleeding`, an open wound), `hold` (an item into his hand) and `items` (names, or `{item, count, condition}` tables). Staging also rebases the strategic event queue on the staged clock, so the missed hours between the new game and the staged day do not fire at once; daily events keep their hour. A contract ends `contract_days_left` days after the staged clock, so its renewal offer comes as in a played campaign. |
| `ja2.cursor()` | The tactical cursor as data (#318): `shown`, `mode` (`move`, `target`, `item`, ...), `shape`, `tone`, `marker`, `ap` / `apLeft`, `hit`, `aim`, `why` (the reason when the tone is not ok: `no_ap`, `no_ap_aim` (enough for this shot, not for a longer aim), `no_path`, `next_turn`, ...), `target` (who an attack, a throw or first aid would go to), `tile`, `id` (the legacy `UICursorID`), `lines` (the chip), `path` (`steps`, `solid`, `total`, `now`, `next`, `beyond`, `tiles` (the gridNo of each step)), `markerAt` and `destAt` in world pixels. Hover with `ja2.move(x, y)` and wait a second for the path. |
| `ja2.popup()` | The tactical popups as data (#321): `kind` (`action`, `door`, `pickup`, `stack`, `keyring`, `talk`, `exit` or `none`), `open` (which are open), `last` (the last choice: `kind`, `action`, `what`, `ok`, `why`), and one table per open popup: `menu` (`rows` with `name`, `enabled`, `why`, `ap`), `pickup` (`rows` with `name` and `internal`, the item name `ja2.inventory()` uses), `stack`, `keyring` (`keys` with `fits`, `canUse`, `why`), `talk` (`rows`), `exit` (`single`, `all`, `load`, `jump`) and `speech`. |
| `ja2.popupOp(op, spec)` | One choice of a popup, returning `{ ok, why, last }`: `"menu"` `{cmd = "walk"}`, `"menu_cancel"`, `"pickup"` `{action = "toggle"/"all"/"scroll"/"take"/"cancel"}`, `"stack"` `{action = "click"/"take"/"all"/"more"/"less"/"describe"/"close", i}`, `"keyring"` `{action = "use"/"take"/"put"/"describe"/"close", slot}`, `"key_on_door"` `{grid}`, `"talk"` `{action = "choose"/"who"/"done"/"skip", approach}`, `"exit"` `{action = "single"/"all"/"load"/"go"/"cancel"}`. `ja2.debug("talk", name)`, `("keys", {keys = {...}})` and `("teleport", {grid})` set a scenario up. |
| `ja2.inventory([merc])` | The inventory core as data: `hand` (`item`, `name`, `count`, `status`, `from`, `fromSlot`, or nil), `asking` (`"merge"` or `"permanent"` while a move waits for an answer), `last` (the last move: `ok`, `action`, `why`, `item`, `apFrom`, `apTo`), the merc's `pockets` keyed by slot (a gun also has `ammo`, the shots left, and `clip`, the magazine type) and the open `sheet`. |
| `ja2.inventoryOp(op, spec)` | One inventory move, returning its outcome. `"click"` `{merc, slot, right, ctrl}` on a pocket, `"answer"` `{yes}`, `"apply"` `{merc}` (use the held item on that merc's body: a drink from the canteen, camouflage, a drug; what is left stays in the hand), `"attach"` `{index, right}`, `"unload"`, `"money"` `{which, right}`, `"close"`, `"move"` `{merc, from, to}` (one merc, no cursor), `"plan_card"` `{to}` (what dropping the hand on that merc's card would do: `{ok, action = give|feet|none, why, apFrom, apTo, tiles}`), `"drop_card"` `{to}` (does it), `"plan_slot"` `{merc, slot}` (the verdict of a drop on a pocket, without the click). `"click"`, `"move"` and `"plan_slot"` work on the tactical screen and in a shop only; on any other screen they raise an error and change nothing. |
| `ja2.debug("hand", spec)` | Hold `spec.item` (internal name, `count`) in `spec.merc`'s hand, as a click on a pocket would have. |
| `ja2.campaign()` | Read the campaign state back: `day, hour, minute, money, difficulty, towns, sectors, mercs, quests, facts`. |
| `ja2.debug("aimavailable", [name])` | Make A.I.M. mercs contactable again, undoing the "on assignment" roll a new game makes (chance 5 * experience level). `name` limits it to one merc's nickname; without one the whole A.I.M./M.E.R.C. roster is cleared. A script that hires through the laptop needs this: an on-assignment merc shows a status badge instead of the member page's Contact button. |
| `ja2.debug("entersector", spec)` | Move the team into `spec.sector` and load it in tactical (`clear_enemies`, optional `battle`); the caller waits for `GAME_SCREEN`. |
| `ja2.debug("transition", t)` | Draw one frame of the sector-load transition at progress `t` (0..1): it blocks the game loop and is only drawn where someone can see it, so this is how a tour looks at it. |
| `ja2.debug("npcs", spec)` | Spawn townsfolk (`count`) or named NPCs (`profiles = {"TONY"}`; on the enemy side with `enemy = true`) in the loaded sector; `ja2.state().tactical.civilians` lists them. |

Timeouts report the screen and, if one is open, the message box text, e.g.
`timed out after 120000 ms waiting for screen MAP_SCREEN (screen:
MSG_BOX_SCREEN); a message box is open: "Surrender? YES NO"`.

## Playing the game from a script

The helpers in [`tests/e2e/lib/`](../tests/e2e/README.md) play the way a player does, with the mouse, the keys and
the menus. They work in a script and in a session
(`ja2ctl eval 'return require("lib.battle").endTurn().reason'`). The comments above each function list every reason
it can return.

### Playing a fight

A **playtest** must only know what the player knows. Call `battle.usePlayerView(true)` first: `battle.enemies()`,
`inSight()`, `nearest()` and `byGrid()` then hold only the enemies in sight, and `battle.remembered()` the places where
others were last seen or heard. `ja2.playerView()` is the same as data. `ja2.state().tactical.enemies` lists everybody
in the sector with exact life and action points: it is for **tests** that check the game, not for playing it.

`battle.endTurn()` ends the turn and plays on until there is something to do. It returns
`{ reason, changes, text }`, with `reason` one of `your_turn`, `interrupt` (act, then end the turn again),
`message_box` (still up, `text` is its question), `talk`, `combat_over`, `screen` or `enemy_turn`. Out of turn it returns
`false` and why. `battle.endTurn{answer = true}` answers the boxes itself, for a test that only wants the time to pass.

In a fight some people speak before they attack, and the game waits until their panel is closed: that is `talk`, with
who and the line as `text`. `battle.hearOut()` listens until they are silent, closes the panel and returns the name and
the last line, or nil when nobody talks. `battle.settle()` does so by itself.

To see where things stand without a screenshot, `require("lib.screen").read()` puts the whole screen into words: the
people and the ground around them in a fight, the clock and the team on the map, and first of all what is in the way (a
question, a menu, somebody who talks).

### Orders

`local orders = require("lib.orders")`. A merc is given by name or by squad position. Each order returns
`{ ok, why, message, changes, ... }`: `why` is the outcome in one word and `message` is what the game said. A refused
order is a result, not an error; only a mistake in the script (an unknown stance or option, a merc who is not here)
raises one.

| | |
|---|---|
| `orders.move(who, grid, {stance, gait, max, within, timeout})` | Go to a tile. `stance` is `stand`, `crouch` or `prone`, `gait` `walk`, `run` or `crawl`. Stops when an enemy comes into view (`enemy_seen`, listed in `enemies`); `out_of_ap` means order it again next turn; `occupied` that somebody in sight stands there (`message` says who); `items` that things lie there, where a click picks up instead of walking (`orders.loot`); `detour` that the way there takes more than `max` steps or leaves the tiles in `within` (only a fight shows the way beforehand, elsewhere these two answer `no_preview`); else `no_path`, `no_ap`, `interrupted`, ... |
| `orders.stance(who, stance)` | Take a stance on the spot; `in_stance` when he has it, `stance` when the game refuses, with its reason in `message`. |
| `orders.face(who, grid)` | Turn towards a tile on the spot. `why` is `turned`, `facing` (he looks there already, and it costs nothing), `no_ap`, `no_target` or `not_turned`; `direction` is where he looks now (0 is north, clockwise to 7), `spent` the points it took. Lying down it costs more: he gets up for it. |
| `orders.reload(who)` | Reload the weapon in his hand. `why` is `reloaded`, `full`, `no_ap`, `no_clip` (nothing he could load) or `no_gun`; `before` and `after` are the rounds, `ap` what it took. |
| `orders.bandage(medic, patient, {timeout})` | First aid: takes a medical kit in hand, walks up, dresses the wound and takes the weapon back. The medic needs one of the four orthogonal tiles beside the patient, and in a turn-based fight the wound is dressed when the turn ends: until then a second order answers `already_bandaging`. Returns the patient `before` and `after`, and the kit `points` used. |
| `orders.autoBandage()` | The game's own first aid for everybody after a fight. `treated` lists who was helped; `refused` carries the game's reason in `message`. |
| `orders.loot(who, grid, {take, lock, timeout})` | Pick up what lies on a tile: `take` is `"all"` (the default), `"none"` (only look) or a list of item names. `lock` is how to open a cupboard that asks (`"untrap"`, `"lockpick"`, `"crowbar"`, ...), by hand by default. Returns the `items` that lie there, what was `taken` and which wanted items were `left`: with full pockets the rest is put down again, so the cursor is empty afterwards. While something is on the cursor every order answers `item_on_cursor`. |
| `orders.drop(who, what, count)` | Put things down at his feet: an item name or a slot, `count` of them or all. Returns how many he `dropped`; `why` is `dropped`, `have_not` or `refused` (with the reason as `message`). |
| `orders.door(who, grid, want)` | Open or shut a door (`want` is `open` or `close`) from the nearer side. Each leaf of a double door is a door of its own, on its own tile. `why` is `already`, `no_door`, `menu` (it is locked and its menu is up), ... |
| `orders.talk(who, name, approach, {give, timeout})` | Walk up and talk: `friendly`, `direct`, `threaten`, `recruit` or `repeat`, or hand over an item with `give`. Returns the lines spoken. `trade` opens a dealer's shop (`why` is `shop`). |
| `orders.aimedShot(who, target, {aim, min, part, burst})` | One shot at an enemy or a tile with up to `aim` extra aim. `part` is `head`, `torso` or `legs` (`no_part` when the pointer cannot find it, as on somebody lying down); `burst = true` fires a burst, without aim or part (`no_burst`: the weapon has none). Below a chance to hit of `min` percent it is not fired (`below_min`). Returns the `chance` and `part` the cursor showed, whether it `hit`, and the `damage` that floated up; `hit` is nil when the target is out of sight afterwards and no number showed. With an empty hand it is `no_gun`. At a tank nobody shoots (`tank`): bullets do nothing to it. `{tank = true}` orders it all the same, for a rocket. A gun that jams, or still is jammed, does not fire (`jammed`); the next try can clear it. |
| `orders.shootPlace(who, grid)` | Shoot at a tile where nobody is in sight: where a shot came from, or where an enemy lies behind cover. `why` is `fired`, `seen` (somebody is in sight there: use `aimedShot`), `friend` (one of ours is under the pointer, `message` says who), `no_gun`, `jammed`, `no_ap`, ... |
| `orders.plant(who, grid, {setting})` | Plant the charge in his hand (`orders.ready`) on his own tile or one beside it. `setting` 1-4 answers the question of a charge with a detonator: the timer, or the remote's frequency (default 4). A mine is buried without one. `why` is `planted`, `too_far`, `no_charge`, `no_ap`, `not_planted` or `message_box`. |

### The whole squad

`local squad = require("lib.squad")` is for playing on with everybody at once.

| | |
|---|---|
| `squad.look()` | The mercs, the enemies in sight and the places where others were last seen, a line each. `DOWN` marks a dying merc, `NO BREATH` one too short of energy to get up again, `EMPTY HANDS` one with nothing in his hand. Somebody who talks to the player is named in the first line. |
| `squad.move({{name, x, y, stance = ..., gait = ..., max = ..., within = ..., after = ...}, ...})` | One after the other, each as `orders.move` does it; `after` is a stance to take once there. Stops as soon as an enemy comes into view, a box comes up or a fight begins, so that the rest can be ordered anew. Returns a line each. |
| `squad.stance(stance, names)` | The stance for everybody or for `names`. Returns the lines of those who did not take it, and whether all did. |
| `squad.march({{name, x, y, gait = ...}, ...}, {secs, exact})` | Outside a fight: all walk at the same time; a taken tile is changed for one beside it (not with `exact`). When somebody loses life all of them stop. Returns `arrived`, `stopped`, `contact`, `hurt` or `time`, who is where, and who was hurt. |
| `squad.lead(name, x, y, {trail, steps, water, energy})` | Outside a fight, over ground that may be mined: one merc goes ahead tile by tile, never onto a flagged mine and, unless `water` is set, not into water. Returns `arrived`, `steps`, `hurt`, `contact`, `tired` (less than `energy`, 20) or `blocked`, and the trail of his tiles. A metal detector finds only bombs with a trap level of 10 or less, so a trail is proven only once he has walked it. |
| `squad.follow(names, trail, {gap, gait, near})` | The others come after him in a file, one tile of the trail at a time. Returns what `squad.march` does, or `off_trail` and a name when somebody stands more than `near` (2) tiles from the trail: then nobody goes. |
| `squad.halt(names)` | Outside a fight: those who are still walking stop. |
| `squad.waitUntil(hour, minute)` | Outside a fight: let the clock run. Returns `time`, or `contact` when an enemy, a fight or a box comes up. |
| `squad.leave(side, {squads, fight})` | Outside a fight: every squad here leaves by the `north`, `east`, `south` or `west` edge, where they must stand already. Nobody goes unless everybody can. `fight = true` lets them leave in a fight as well, in our turn. Returns `left` with `to` and `minutes`, or `not_all`, `no_exit`, `nobody_ready`, `contact`, `combat`, `message_box`. |
| `squad.through(x, y, {squads, fight})` | The same through a way out on a tile, such as a hatch or stairs, where they must stand beside it already. `no_exit` means that the tile leads nowhere. |

### Trading

`local shop = require("lib.shop")`, with a dealer's screen open (`orders.talk(who, dealer, "trade")`). `shop.text()` is
the screen in words and `shop.look()` the same as data: the dealer's stock from all pages, our own pockets with what he
gives for each, and what lies on the table. Items go by name, by a row of `shop.look()` or by its `i`.

| | |
|---|---|
| `shop.sell(what, count)` | Offer things. What he does not pay for stays in the pocket (`not_wanted`). Returns the `count` offered and his `value` for all that is offered. |
| `shop.buy(what, count)` | Pick things from the stock, the best condition first. Returns the `count` and the `cost` of all that is picked. |
| `shop.deal({pay})` | Close the deal and put the goods and the change into the pockets. What the offered things do not cover comes from the account (`spent`), or not at all with `{pay = false}` (`needs_money`). |
| `shop.clear()` | Take everything back from the table. |
| `shop.leave()` | Clear the table and close the shop. |

### Passing time on the map

`worldmap.runHours(h)` and `worldmap.travel(name, sector)` run the clock and stop when something happens. They return
`{ reason, changes, text }` with the clock stopped: `time` (the hours are over), `arrived`, `battle`, `contract_offer`,
`message_box`, `update` (an assignment finished), `too_tired`, `merc_left`, `dead`, `sector_lost`, `screen` or
`clock_stopped`. Call the same one again to go on. `worldmap.runHours(h, {stop = false})` dismisses what comes up and
runs the hours out. `worldmap.plot(name, sector)` plots and confirms a route, and fails with what the game said when the
merc is not bound for that sector afterwards. It replaces a route the merc already has; with `{append = true}` it goes on
from the end of it, the way clicks on the map do.

`worldmap.passItem(from, slot, to, toSlot)` moves an item between the pockets of two mercs in the same sector. An
attachment goes onto the gun in `toSlot`, a magazine loads it. Returns the item and how many moved, or nil and the
reason; the cursor is empty afterwards either way. `worldmap.putDown(name, slots)` puts items down in the sector, from one
pocket or a list of them.

`worldmap.contract(name)` lists the offers of a merc's contract menu, and takes one of them with `(name, offer, max)`.
`worldmap.fire(name, gear)` dismisses the merc: the equipment stays in the sector, or goes to the other sector the game
offers when `gear` names it. Returns where it went and the money that came back, or nil and the reason.

### What changed

`changes` is a list of `{ kind, text, ... }` ([`lib/changes.lua`](../tests/e2e/lib/changes.lua)): `hit` (`name`, `from`,
`to`), `bleeding`, `down`, `dead`, `left`, `arrived`, `assignment`, `asleep`, `enemy_seen`, `enemy_noticed`,
`enemy_killed`, `enemy_gone`, `sector_lost` and `message`. It only tells what the player could know.
`changes.find(list, kind, ...)` picks entries out, `changes.describe(list)` makes text of them, and
`changes.snapshot()` with `changes.diff(before)` compares any two moments.

## Native UI

Screens and overlays redesigned for [native-modern-game.md](plan/native-modern-game.md) run on RmlUi over the legacy
game (`src/game/NativeUI/`). Which UI a screen uses is its `ui_mode`, resolved when the screen is entered:
`ja2.setUiMode(key)` override > `"ui_mode"` in `ja2.json` > the default. Keys: `credits`, `mainmenu`, `options`, `saveload`,
`newgame`, `loadscreen`, `mapscreen`, `autoresolve`, `shopkeeper`, `msgbox`, `tooltip`, `toasts`, `cursor` (default legacy). The smallest output the game runs at is 1280x720 (a smaller resolution starts at it), so the native UI always has room.

Headless (and in every automation session) the native layer is drawn in software and blended into the frame, so
screenshots, `ja2.pixel` and goldens include it. Coordinates are the same canvas pixels as everything else.

| | |
|---|---|
| `ja2.setUiMode(key, "legacy" \| "native" \| "default")` | Override a screen's ui_mode for this session (applies at the next entry). |
| `ja2.uiMode(key)` | `{configured, resolved, reason}`. |
| `ja2.nativeUi()` | `{running, renderer, w, h, dp, uiScale, screen, documents, warnings, capturesMouse, focused, modes, overlays = {fps = {on, drawn}, visualizer = {on, drawn}}}`. `overlays.*.drawn` is how many frames the debug overlay has actually been drawn on (the SDL_GPU compositor or the SDL_Renderer fallback); it stays put in a headless run, which presents nothing. |
| `ja2.setUiScale(s)` | The native UI scale (1 = 100 %, up to 3). |
| `ja2.focus(id)` | Give an element keyboard focus (with the focus ring). Tab/arrows/Enter work through `ja2.key`. |
| `ja2.viewModel(name)` | A view model's fields as a table: an open screen's (`"credits"`, `"options"`, ...) or one made for the call, which reads the game now (`"status"`: day, time, money, sector, mercs; `"options"`: the game settings, volumes, video settings and this campaign's options; `"mainmenu"`, `"saveload"`: the saves). |
| `ja2.viewModelCommand(name, command, ...)` | Run a view model command, like a click on its button would. |
| `ja2.toast(text, [kind])` | Show a toast (`info`, `ok`, `warn`, `danger`). |
| `ja2.debug("mock", "phase3/mainmenu")` | Show a static design mock (`assets/ui/mocks/<name>.rml`) through the native runtime until Esc. |
| `ja2.debug("shopkeeper", [dealerId])` | Open the arms-dealer trade screen (`SHOPKEEPER_SCREEN`) with a dealer (default Tony), spawning the dealer next to the selected merc if he is not in the sector. |
| `ja2.debug("mercsitedown")`, `("mercbackup")` | The M.E.R.C. server goes down (the broken link) and comes back up (the "site is back" mail and Speck's comment), the two states the site's daily-update event produces. Test aids: the real path needs a mid-campaign day, an arrived listing and a roll. Read the state back with `ja2.viewModel("laptop").merc_site_down`. |
| `ja2.debug("merccancelled")` | M.E.R.C. has cancelled the account over unpaid bills (its mercs quit at midnight until everything is paid). |
| `ja2.debug("mercdaily")` | One midnight merc update (`MercDailyUpdate`): away mercs count down and return and a left message is mailed. It does nothing on day 1, as in the game, so stage a later day first. |
| `ja2.feedback()` | The UI feedback lines (placement refusals like "X does not fit here: ...") as an array of strings, oldest first; they are not in `ja2.messages()`. |
| `ja2.messages([n])` | The message log as an array of strings, oldest first; with `n` only the last `n` lines (the map screen log / tactical scroll). Assert feedback such as "does not fit here" without a screenshot. |
| `ja2.debug("msgbox", text, [kind])` | Open a message box from the current screen (`ok`, `yesno`, `yesnolie`, `okskip`, `four`); `ja2.lastMessageBoxResult()` is what it returned. |
| `ja2.debug("saveversion", name, version)` | Rewrite the version stored in a saved game's header in place, so that loading it exercises the real `SaveLoadCompatibility` comparison (the version/mods warning) — bit 1, the version bullet, because a different build or a fake-mod session cannot otherwise be staged headlessly. Nothing else about the save changes; read the old value with `ja2.saveVersion(name)` first and restore it before loading. |

**Element ids.** Every element with an `id` in a native document is addressable: `ja2.click{id="credits.back"}`,
`ja2.find{id="msgbox.yes"}`, `ja2ctl click '#credits.back'`. Ids are stable English names with dots
(`screen.part[index].name`). The label is the element's `data-label`, else its text, else its `title` (tooltip).

**Layout audit** (`ja2.layoutProblems()`, part of `assertInsideScreen`): for every visible native element, nothing
lies off the output unless a clipping container hides it, nothing is cut sideways by a clipping container
(scroll areas may cut vertically), no text is wider than its box (truncated) unless the element has a `title`, and no
two interactive elements overlap. Mark decorative or deliberately clipped parts `class="audit-skip"`.

**Idle.** Native screens have no loading states of their own; a scrolling screen (credits) counts as idle, like its
legacy version.

## The server protocol

`ja2 -serve PORT` accepts one JSON object per line on `127.0.0.1:PORT` and
answers with one line each. Connections may be opened and closed freely:

```json
{"id": 1, "lua": "return ja2.screen()"}
{"id": 2, "call": "click", "args": [{"text": "Ok", "exact": true}]}
{"id": 3, "call": "shutdown"}
```

```json
{"id": 1, "ok": true, "result": "MAINMENU_SCREEN", "screen": "MAINMENU_SCREEN", "frame": 45, "ms": 766, "idle": true}
{"id": 2, "ok": false, "error": "timed out after 10000 ms waiting for exact \"Ok\" ...", "kind": "timeout", ...}
```

`call` invokes `ja2.<name>(args...)`. `kind` is one of `script`,
`expectation`, `timeout`, `crash`, `exited`. The game does not advance between
requests.

## Tests

End-to-end tests live in [`tests/e2e/`](../tests/e2e/README.md) and run
through CTest (they need the game data and the Python environment from
`uv sync`):

```bash
ctest -L e2e -j8 --output-on-failure      # in the build directory
python tools/dev.py e2e --changed         # only the areas a diff vs master can affect, + smoke
```

Every test carries area labels (`tactical`, `mapscreen`, ...), so `ctest -L tactical` runs one area; `ctest -L smoke` is the fast tier. `dev.py e2e --changed` maps the diff's paths to areas and falls back to the whole suite for a path it cannot place. See [tests/e2e/README.md](../tests/e2e/README.md#running).

## Making more of the UI addressable

When a widget's caption is part of its image, name it where it is created:

```cpp
GUIButtonRef const b = QuickCreateButton(img, x, y, MSYS_PRIORITY_HIGHEST, MenuButtonCallback);
b->SetName("New Game");           // or region.SetName(...) for a MOUSE_REGION
```

The name is never displayed. Use a stable English name, not a translated
string. When a screen has a state that input should wait out (an animation,
a fake loading delay), expose it as a predicate (`LaptopIsBusy()`,
`MainMenuIsReady()`, `HeliDropInProgress()`) and check it in
`NothingInFlight()` in `src/game/Automation/AutomationSession.cc`.
