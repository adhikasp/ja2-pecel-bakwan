#include "gtest/gtest.h"

#include "InventoryAdapter.h"
#include "Overhead.h"
#include "Points.h"
#include "Soldier_Control.h"

namespace
{
// What DeductPoints leaves a mercenary with in turn based combat.
class DeductPointsTest : public testing::Test
{
  protected:
	void SetUp() override
	{
		mFlags = gTacticalStatus.uiFlags;
		gTacticalStatus.uiFlags |= INCOMBAT;
	}

	void TearDown() override { gTacticalStatus.uiFlags = mFlags; }

	int Left(INT8 const before, INT16 const cost, bool const deepensDebt = false)
	{
		mSoldier.bActionPoints = before;
		DeductPoints(&mSoldier, cost, 0, deepensDebt);
		return mSoldier.bActionPoints;
	}

  private:
	SOLDIERTYPE mSoldier{};
	decltype(gTacticalStatus.uiFlags) mFlags{};
};
}

TEST_F(DeductPointsTest, StopsAtZero)
{
	EXPECT_EQ(Left(20, 8), 12);
	EXPECT_EQ(Left(3, 8), 0);
}

TEST_F(DeductPointsTest, ForcedStepsLeaveNoDebt)
{
	// The walk over the map edge goes on after the last point.
	EXPECT_EQ(Left(0, 4), 0);
	EXPECT_EQ(Left(0, 4, true), 0);
}

TEST_F(DeductPointsTest, KeepsTheDebtOfSuppression)
{
	EXPECT_EQ(Left(-10, 4), -10);
}

TEST_F(DeductPointsTest, WoundsDeepenTheDebtWithinItsLimit)
{
	EXPECT_EQ(Left(-10, 4, true), -14);
	EXPECT_EQ(Left(-98, 20, true), -MAX_AP_DEBT);
}

TEST_F(DeductPointsTest, CostsNothingInRealTime)
{
	gTacticalStatus.uiFlags &= ~INCOMBAT;
	EXPECT_EQ(Left(20, 8), 20);
}

TEST_F(DeductPointsTest, DebtRefusesOnlyInCombat)
{
	SOLDIERTYPE soldier{};
	soldier.bActionPoints = -23;
	EXPECT_FALSE(EnoughPoints(&soldier, 0, 0, FALSE));

	// The fight is over, he must be able to walk.
	gTacticalStatus.uiFlags &= ~INCOMBAT;
	EXPECT_TRUE(EnoughPoints(&soldier, 4, 0, FALSE));

	soldier.bCollapsed = TRUE;
	EXPECT_FALSE(EnoughPoints(&soldier, 4, 0, FALSE));
}

TEST_F(DeductPointsTest, CollapsedMercDoesNotPayForWhatIsTakenFromHim)
{
	SOLDIERTYPE soldier{};
	soldier.bLife = OKLIFE - 1;
	soldier.bActionPoints = 20;
	soldier.bCollapsed = TRUE;

	for (bool const combat : { true, false })
	{
		if (!combat) gTacticalStatus.uiFlags &= ~INCOMBAT;
		Equipment::InvParty const party = InventoryPartyOf(&soldier);
		EXPECT_FALSE(party.conscious);
		EXPECT_TRUE(party.canPay);
	}
}

TEST_F(DeductPointsTest, StandingMercPaysForPassing)
{
	SOLDIERTYPE soldier{};
	soldier.bLife = OKLIFE;
	soldier.bActionPoints = 1;
	EXPECT_TRUE(InventoryPartyOf(&soldier).conscious);
	EXPECT_FALSE(InventoryPartyOf(&soldier).canPay);
}
