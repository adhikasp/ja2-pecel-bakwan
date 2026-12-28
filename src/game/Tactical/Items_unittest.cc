#include "gtest/gtest.h"

#include "DefaultContentManagerUT.h"
#include "Items.h"

using ItemsTest = DefaultContentManagerUT::BaseTest;

TEST_F(ItemsTest, GetObjFromTakesACleanSingleOffAStack)
{
	OBJECTTYPE stack{};
	CreateItem(CLIP38_6, 6, &stack);
	stack.ubNumberOfObjects = 3;
	stack.bStatus[1] = 4;
	stack.bStatus[2] = 2;

	// The caller's object is not always empty; nothing of it may survive.
	OBJECTTYPE one{};
	one.usItem = KEVLAR_VEST;
	one.usAttachItem[0] = SILENCER;
	one.bAttachStatus[0] = 100;

	GetObjFrom(&stack, 1, &one);

	EXPECT_EQ(one.usItem, CLIP38_6);
	EXPECT_EQ(one.ubNumberOfObjects, 1);
	EXPECT_EQ(one.bStatus[0], 4);
	for (auto const attachment : one.usAttachItem) EXPECT_EQ(attachment, NOTHING);

	EXPECT_EQ(stack.usItem, CLIP38_6);
	EXPECT_EQ(stack.ubNumberOfObjects, 2);
	EXPECT_EQ(stack.bStatus[0], 6);
	EXPECT_EQ(stack.bStatus[1], 2);
}

TEST_F(ItemsTest, GetObjFromMovesASingleItemWhole)
{
	OBJECTTYPE gun{};
	CreateItem(GLOCK_17, 80, &gun);
	gun.usAttachItem[0] = SILENCER;
	gun.bAttachStatus[0] = 70;

	OBJECTTYPE taken{};
	GetObjFrom(&gun, 0, &taken);

	EXPECT_EQ(taken.usItem, GLOCK_17);
	EXPECT_EQ(taken.usAttachItem[0], SILENCER);
	EXPECT_EQ(gun.usItem, NOTHING);
}
