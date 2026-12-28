#include "gtest/gtest.h"

#include "GroundPicture.h"

using Automation::GroundChar;
using Automation::GroundTile;

TEST(GroundPicture, anEmptyTileShowsItsGround)
{
	GroundTile t;
	EXPECT_EQ(GroundChar(t), '.');
	t.grass = true;
	EXPECT_EQ(GroundChar(t), '"');
	t.road = true;
	EXPECT_EQ(GroundChar(t), '=');
	t.floor = true;
	EXPECT_EQ(GroundChar(t), '_');
	t.water = true;
	EXPECT_EQ(GroundChar(t), '~');
	t.deep = true;
	EXPECT_EQ(GroundChar(t), '%');
}

TEST(GroundPicture, aFenceNobodyClimbsLooksDifferent)
{
	GroundTile t;
	t.fence = true;
	t.height = 4;
	EXPECT_EQ(GroundChar(t), 'f');
	t.highFence = true;
	EXPECT_EQ(GroundChar(t), 'F');
}

TEST(GroundPicture, theFlagOfAMineIsAlwaysShown)
{
	GroundTile t;
	t.flagged = true;
	t.grass = true;
	EXPECT_EQ(GroundChar(t), 'x');
	t.tree = true;
	EXPECT_EQ(GroundChar(t), 'x');
}

TEST(GroundPicture, coverIsShownByItsHeight)
{
	GroundTile t;
	t.road = true;
	t.height = 1;
	EXPECT_EQ(GroundChar(t), '-');
	t.height = 2;
	EXPECT_EQ(GroundChar(t), 'o');
	t.height = 3;
	EXPECT_EQ(GroundChar(t), 'O');
	t.height = 4;
	EXPECT_EQ(GroundChar(t), 'O');
	t.tree = true;
	EXPECT_EQ(GroundChar(t), 'T');
}

TEST(GroundPicture, aHiddenRoomShowsOnlyItsOutsideWall)
{
	GroundTile t;
	t.hidden = true;
	t.floor = true;
	t.container = true;
	EXPECT_EQ(GroundChar(t), '?');
	t.wall = true;
	EXPECT_EQ(GroundChar(t), '#');
	t.window = true;
	EXPECT_EQ(GroundChar(t), 'w');
	t.door = true;
	EXPECT_EQ(GroundChar(t), '+');
	t.doorOpen = true;
	EXPECT_EQ(GroundChar(t), '\'');
	t.offMap = true;
	EXPECT_EQ(GroundChar(t), ' ');
}
