#include "gtest/gtest.h"

#include "DefaultContentManagerUT.h"
#include "Items.h"
#include "Soldier_Control.h"
#include "Soldier_Profile_Type.h"

using CashTest = DefaultContentManagerUT::BaseTest;

namespace
{
void WearBasicGear(SOLDIERTYPE& soldier)
{
	CreateItem(LBE_VEST, 100, &soldier.inv[LBE_VESTPOS]);
	CreateItem(LBE_BELT, 100, &soldier.inv[LBE_BELTPOS]);
	CreateItem(LBE_PACK, 100, &soldier.inv[LBE_PACKPOS]);
}

UINT32 CarriedCash(SOLDIERTYPE const& soldier)
{
	UINT32 total = 0;
	for (auto const& slot : soldier.inv)
	{
		if (slot.usItem == MONEY) total += slot.uiMoneyAmount;
	}
	return total;
}
}

TEST_F(CashTest, CarmenPaysTheWholeBountyWithoutPayingTwice)
{
	for (UINT32 const heads : { 1, 2, 3, 4, 7 })
	{
		SCOPED_TRACE(heads);
		SOLDIERTYPE giver{};
		WearBasicGear(giver);
		SOLDIERTYPE receiver{};
		WearBasicGear(receiver);
		// This is the cash balance recorded by the strategic event after the
		// heads are delivered; the tactical gift reads it on collection.
		MERCPROFILESTRUCT carmen{};
		carmen.uiMoney = heads * 10000;
		FillCashPockets(giver, carmen.uiMoney);
		EXPECT_EQ(CarriedCash(giver), heads * 10000);

		OBJECTTYPE cash{};
		CreateMoney(TakeNpcCashGift(giver, carmen), &cash);
		EXPECT_TRUE(AutoPlaceObject(&receiver, &cash, TRUE));
		EXPECT_EQ(CarriedCash(receiver), heads * 10000);
		for (INT8 pos = POCK1POS; pos <= POCK12POS; ++pos)
		{
			auto const& slot = receiver.inv[pos];
			if (slot.usItem == MONEY)
			{
				EXPECT_LE(slot.uiMoneyAmount, MoneySlotLimit(pos));
			}
		}
		EXPECT_EQ(CarriedCash(giver), 0u);
		EXPECT_EQ(carmen.uiMoney, 0u);
		EXPECT_EQ(TakeNpcCashGift(giver, carmen), 0u);
	}
}

TEST_F(CashTest, GiftIncludesBalanceThatCouldNotFitInGiverPockets)
{
	SOLDIERTYPE giver{};
	MERCPROFILESTRUCT profile{};
	profile.uiMoney = 40000;
	CreateMoney(20000, &giver.inv[POCK1POS]);
	EXPECT_EQ(TakeNpcCashGift(giver, profile), 40000u);
	EXPECT_EQ(CarriedCash(giver), 0u);
	EXPECT_EQ(TakeNpcCashGift(giver, profile), 0u);
}

TEST_F(CashTest, GiftsAlsoIncludeEveryPhysicalStackWhenThereIsNoSavedBalance)
{
	SOLDIERTYPE giver{};
	MERCPROFILESTRUCT profile{};
	CreateMoney(20000, &giver.inv[POCK1POS]);
	CreateMoney(10000, &giver.inv[POCK5POS]);
	EXPECT_EQ(TakeNpcCashGift(giver, profile), 30000u);
	EXPECT_EQ(CarriedCash(giver), 0u);
}

TEST_F(CashTest, OverfilledPocketDoesNotEatIncomingCash)
{
	SOLDIERTYPE soldier{};
	WearBasicGear(soldier);
	OBJECTTYPE incoming{};
	CreateMoney(23000, &soldier.inv[POCK1POS]);
	CreateMoney(3000, &incoming);
	ASSERT_TRUE(PlaceObject(&soldier, POCK1POS, &incoming));
	EXPECT_EQ(soldier.inv[POCK1POS].uiMoneyAmount, 23000u);
	EXPECT_EQ(incoming.uiMoneyAmount, 3000u);
	EXPECT_TRUE(AutoPlaceObject(&soldier, &incoming, FALSE));
	EXPECT_EQ(CarriedCash(soldier), 26000u);
}

TEST_F(CashTest, PlacementKeepsTheCashThatDoesNotFitInThePocket)
{
	SOLDIERTYPE soldier{};
	WearBasicGear(soldier);
	OBJECTTYPE incoming{};
	CreateMoney(30000, &incoming);
	ASSERT_TRUE(PlaceObject(&soldier, POCK7POS, &incoming));
	EXPECT_EQ(soldier.inv[POCK7POS].uiMoneyAmount, 10000u);
	EXPECT_EQ(incoming.uiMoneyAmount, 20000u);
	EXPECT_TRUE(AutoPlaceObject(&soldier, &incoming, FALSE));
	EXPECT_EQ(CarriedCash(soldier), 30000u);
}

TEST_F(CashTest, UnplacedRemainderIsStillAvailableToDrop)
{
	SOLDIERTYPE receiver{};
	for (INT8 pos = HANDPOS; pos <= POCK12POS; ++pos)
	{
		CreateMoney(MoneySlotLimit(pos), &receiver.inv[pos]);
	}
	WearBasicGear(receiver);
	receiver.inv[POCK1POS].uiMoneyAmount -= 5000;
	UINT32 const before = CarriedCash(receiver);
	OBJECTTYPE cash{};
	CreateMoney(30000, &cash);
	EXPECT_FALSE(AutoPlaceObject(&receiver, &cash, TRUE));
	EXPECT_EQ(CarriedCash(receiver) - before, 5000u);
	EXPECT_EQ(cash.uiMoneyAmount, 25000u);
}
