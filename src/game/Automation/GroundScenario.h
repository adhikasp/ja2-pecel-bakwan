#pragma once

#include "AutomationLua.h"

/** @file
 * The tactical map around a place as text, so that a script does not need a screenshot to see where the walls, the
 * doors and the cover are.
 *
 *   ja2.ground{ grid = n | x =, y =, radius = 12 }   (default: the selected merc, else the middle of the view)
 *     { x, y, w, h,                      the north-west tile and the size
 *       rows = { "..#+.." ... },         a character per tile, north at the top (`GroundPicture.h`)
 *       things = { { kind = "door"|"window"|"container", x, y, gridNo, side = "south"|"east"|nil, open }... } }
 *
 * It tells what the player sees: a room nobody has looked into is hidden, a door is open or shut as it was last seen,
 * and neither people nor mines nor locks and traps are in it. People and piles in sight are in `ja2.overhead()`.
 */
namespace Automation
{
	sol::table GroundState(sol::state& L, sol::optional<sol::table> spec);
}
