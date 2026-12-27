#pragma once

/** @file
 * One tile of the ground as one character, for `ja2.ground()` (docs/automation.md "Looking"). Only the choice of the
 * character is here, so that it can be tested without a map; `GroundScenario.cc` reads the tiles.
 */
namespace Automation
{
	/** What the player can tell about a tile. */
	struct GroundTile
	{
		bool offMap = false;
		bool hidden = false;    ///< under the roof of a room nobody has looked into
		bool wall = false;      ///< a wall on the south or the east side of the tile
		bool window = false;    ///< that wall has a window
		bool door = false;
		bool doorOpen = false;  ///< as the player last saw it
		bool fence = false;
		bool tree = false;
		bool container = false; ///< a thing that opens and is no door: a crate, a locker, a cupboard
		int height = 0;         ///< of the tallest thing in the way, 0 (none) to 4 (higher than a man)
		bool water = false;
		bool road = false;
		bool floor = false;     ///< a floor inside a building
		bool grass = false;     ///< high grass
	};

	inline char GroundChar(GroundTile const& t)
	{
		if (t.offMap) return ' ';
		if (t.door)   return t.doorOpen ? '\'' : '+';
		if (t.window) return 'w';
		if (t.wall)   return '#';
		if (t.hidden) return '?';
		if (t.container) return 'c';
		if (t.tree)   return 'T';
		if (t.fence)  return 'f';
		if (t.height >= 3) return 'O';
		if (t.height == 2) return 'o';
		if (t.height == 1) return '-';
		if (t.water)  return '~';
		if (t.floor)  return '_';
		if (t.road)   return '=';
		if (t.grass)  return '"';
		return '.';
	}
}
