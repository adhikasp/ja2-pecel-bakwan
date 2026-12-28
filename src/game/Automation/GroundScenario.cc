#include "GroundScenario.h"
#include "GroundPicture.h"

#include "Isometric_Utils.h"
#include "Keys.h"
#include "Map_Information.h"
#include "Overhead.h"
#include "Render_Fun.h"
#include "Soldier_Control.h"
#include "Structure.h"
#include "Structure_Internals.h"
#include "TileDef.h"
#include "WorldDef.h"
#include "RenderWorld.h"

#include <algorithm>
#include <stdexcept>
#include <string>

namespace Automation
{

namespace
{
bool HiddenRoom(int const grid)
{
	UINT8 room;
	return InAHiddenRoom(static_cast<UINT16>(grid), &room);
}

/** The tile behind a wall or a door of this orientation, or -1. */
int OtherSide(int const x, int const y, Orientation const o)
{
	if (o & ORIENT_LEFT) return y + 1 < WORLD_ROWS ? (y + 1) * WORLD_COLS + x : -1;
	if (o & ORIENT_RIGHT) return x + 1 < WORLD_COLS ? y * WORLD_COLS + x + 1 : -1;
	return -1;
}

char const* SideName(Orientation const o)
{
	return o & ORIENT_LEFT ? "south" : o & ORIENT_RIGHT ? "east" : nullptr;
}

/** Open or shut as the player last saw it: a door somebody opened out of sight still looks shut. */
bool LooksOpen(STRUCTURE const& s)
{
	DOOR_STATUS const* const d = GetDoorStatus(s.sBaseGridNo);
	if (d && !(d->ubFlags & DOOR_PERCEIVED_NOTSET)) return d->ubFlags & DOOR_PERCEIVED_OPEN;
	return s.fFlags & STRUCTURE_OPEN;
}
}

sol::table GroundState(sol::state& L, sol::optional<sol::table> spec)
{
	if (!gfWorldLoaded) throw std::runtime_error("ja2.ground: no sector is loaded");

	int cx, cy, radius = 12;
	SOLDIERTYPE const* const sel = GetSelectedMan();
	int centre = sel && sel->bInSector && sel->sGridNo != NOWHERE
					 ? sel->sGridNo
					 : MAPROWCOLTOPOS(gsRenderCenterY / CELL_Y_SIZE, gsRenderCenterX / CELL_X_SIZE);
	sol::optional<int> px, py;
	if (spec)
	{
		centre = spec->get<sol::optional<int>>("grid").value_or(centre);
		px = spec->get<sol::optional<int>>("x");
		py = spec->get<sol::optional<int>>("y");
		radius = spec->get<sol::optional<int>>("radius").value_or(radius);
	}
	if (px.has_value() != py.has_value()) throw std::invalid_argument("ja2.ground: give both x and y");
	if (centre < 0 || centre >= WORLD_MAX) throw std::out_of_range("ja2.ground: no such grid number");
	cx = px.value_or(centre % WORLD_COLS);
	cy = py.value_or(centre / WORLD_COLS);
	radius = std::clamp(radius, 0, WORLD_COLS);

	int const x0 = std::max(cx - radius, 0), x1 = std::min(cx + radius, WORLD_COLS - 1);
	int const y0 = std::max(cy - radius, 0), y1 = std::min(cy + radius, WORLD_ROWS - 1);
	if (x0 > x1 || y0 > y1) throw std::out_of_range("ja2.ground: that place is off the map");

	sol::table rows = L.create_table(), things = L.create_table();
	int nThings = 1;
	for (int y = y0; y <= y1; ++y)
	{
		std::string row;
		for (int x = x0; x <= x1; ++x)
		{
			int const grid = y * WORLD_COLS + x;
			GroundTile t;
			t.offMap = !GridNoOnVisibleWorldTile(static_cast<INT16>(grid));
			t.hidden = HiddenRoom(grid);
			t.flagged = gpWorldLevelData[grid].uiFlags & MAPELEMENT_PLAYER_MINE_PRESENT;
			auto const thing = [&](char const* const kind, STRUCTURE const& s, bool const open)
			{
				sol::table e = L.create_table();
				e["kind"] = kind;
				e["x"] = x;
				e["y"] = y;
				e["gridNo"] = grid;
				e["open"] = open;
				if (char const* const side = SideName(s.ubWallOrientation)) e["side"] = side;
				things[nThings++] = e;
			};

			for (STRUCTURE const* s = gpWorldLevelData[grid].pStructureHead; s && !t.offMap; s = s->pNext)
			{
				// who and what moves about is for ja2.overhead(), which only has what is in sight
				if (s->fFlags & (STRUCTURE_PERSON | STRUCTURE_MOBILE | STRUCTURE_CORPSE)) continue;
				if (s->sCubeOffset != STRUCTURE_ON_GROUND || s->fFlags & STRUCTURE_ROOF) continue;

				if (s->fFlags & STRUCTURE_WALLSTUFF)
				{
					// a wall between two rooms nobody has seen is as unknown as they are
					int const other = OtherSide(x, y, s->ubWallOrientation);
					if (t.hidden && (other < 0 || HiddenRoom(other))) continue;
					if (s->fFlags & STRUCTURE_ANYDOOR)
					{
						t.door = true;
						t.doorOpen = LooksOpen(*s);
						if (s->fFlags & STRUCTURE_BASE_TILE) thing("door", *s, t.doorOpen);
					}
					else if (s->fFlags & STRUCTURE_WALLNWINDOW)
					{
						t.window = true;
						thing("window", *s, s->fFlags & STRUCTURE_OPEN);
					}
					else
						t.wall = true;
					continue;
				}
				if (t.hidden) continue;
				if (s->fFlags & STRUCTURE_OPENABLE && !(s->fFlags & STRUCTURE_SWITCH))
				{
					t.container = true;
					if (s->fFlags & STRUCTURE_BASE_TILE) thing("container", *s, s->fFlags & STRUCTURE_OPEN);
				}
				else if (s->fFlags & STRUCTURE_TREE)
					t.tree = true;
				else if (s->fFlags & STRUCTURE_ANYFENCE)
				{
					// the same test as IsJumpableFencePresentAtGridno()
					t.fence = true;
					if (!(s->fFlags & STRUCTURE_FENCE) || s->fFlags & STRUCTURE_SPECIAL) t.highFence = true;
				}
				if (!(s->fFlags & STRUCTURE_PASSABLE))
				{
					t.height = std::max<int>(t.height, StructureHeight(const_cast<STRUCTURE*>(s)));
				}
			}

			switch (gpWorldLevelData[grid].ubTerrainID)
			{
			case DEEP_WATER: t.deep = true; [[fallthrough]];
			case MED_WATER:
			case LOW_WATER: t.water = true; break;
			case PAVED_ROAD:
			case DIRT_ROAD: t.road = true; break;
			case FLAT_FLOOR: t.floor = true; break;
			case HIGH_GRASS: t.grass = true; break;
			default: break;
			}
			row += GroundChar(t);
		}
		rows[y - y0 + 1] = row;
	}

	sol::table r = L.create_table();
	r["x"] = x0;
	r["y"] = y0;
	r["w"] = x1 - x0 + 1;
	r["h"] = y1 - y0 + 1;
	r["rows"] = rows;
	r["things"] = things;
	return r;
}

}
