#include "gtest/gtest.h"

#include "DefaultContentManagerUT.h"
#include "Items.h"
#include "Overhead.h"
#include "Points.h"
#include "Soldier_Control.h"

namespace
{
// Which magazine the reload order picks from the pockets of a mercenary.
class ReloadTest : public DefaultContentManagerUT::BaseTest
{
  protected:
	void SetUp() override
	{
		BaseTest::SetUp();
		mFlags = gTacticalStatus.uiFlags;
		gTacticalStatus.uiFlags |= INCOMBAT;
		// Without the sound and the message, which need the running game.
		mSoldier.bTeam = CIV_TEAM;
		mSoldier.bVisible = -1;
	}

	void TearDown() override
	{
		gTacticalStatus.uiFlags = mFlags;
		BaseTest::TearDown();
	}

	static UINT16 Item(char const* const name) { return GCM->getItemByName(name)->getItemIndex(); }

	void Gun(UINT16 const gun, UINT16 const loaded, UINT8 const rounds, INT8 const hand = HANDPOS)
	{
		OBJECTTYPE& o = mSoldier.inv[hand];
		CreateItem(gun, 100, &o);
		o.usGunAmmoItem = loaded;
		o.ubGunAmmoType = nonNull(GCM->getItem(loaded)->asAmmo())->ammoType->index;
		o.ubGunShotsLeft = rounds;
	}

	void Magazines(INT8 const slot, UINT16 const item, std::initializer_list<UINT8> const rounds)
	{
		OBJECTTYPE& o = mSoldier.inv[slot];
		CreateItem(item, 100, &o);
		o.ubNumberOfObjects = static_cast<UINT8>(rounds.size());
		std::copy(rounds.begin(), rounds.end(), o.ubShotsLeft);
	}

	INT8 Pick() const { return FindAmmoToReload(&mSoldier, HANDPOS, NO_SLOT); }

	SOLDIERTYPE mSoldier{};

  private:
	decltype(gTacticalStatus.uiFlags) mFlags{};
};
}

TEST_F(ReloadTest, TakesTheFullestMagazineOfTheLoadedAmmo)
{
	Gun(GLOCK_17, CLIP9_15, 2);
	Magazines(POCK1POS, CLIP9_15, { 4 });
	Magazines(POCK2POS, CLIP9_15, { 15 });
	Magazines(POCK3POS, CLIP9_15, { 9 });
	EXPECT_EQ(Pick(), POCK2POS);
}

TEST_F(ReloadTest, LooksThroughAWholeStack)
{
	Gun(GLOCK_17, CLIP9_15, 2);
	Magazines(POCK1POS, CLIP9_15, { 9 });
	Magazines(POCK2POS, CLIP9_15, { 1, 15 });
	EXPECT_EQ(Pick(), POCK2POS);

	mSoldier.bActionPoints = 25;
	EXPECT_TRUE(AutoReload(&mSoldier));
	EXPECT_EQ(mSoldier.inv[HANDPOS].ubGunShotsLeft, 15);
}

TEST_F(ReloadTest, LeavesTheGunAloneWhenNoMagazineHoldsMore)
{
	Gun(GLOCK_17, CLIP9_15, 6);
	Magazines(POCK1POS, CLIP9_15, { 3 });
	Magazines(POCK2POS, Item("CLIP9_15_AP"), { 6 });
	EXPECT_EQ(Pick(), NO_SLOT);
	EXPECT_EQ(GetAPsToAutoReload(&mSoldier), 0);

	mSoldier.bActionPoints = 25;
	EXPECT_FALSE(AutoReload(&mSoldier));
	EXPECT_EQ(mSoldier.inv[HANDPOS].ubGunShotsLeft, 6);
	EXPECT_EQ(mSoldier.bActionPoints, 25);
}

TEST_F(ReloadTest, TopsUpFromAPoorerMagazineOutsideCombat)
{
	gTacticalStatus.uiFlags &= ~INCOMBAT;
	Gun(GLOCK_17, CLIP9_15, 6);
	Magazines(POCK1POS, CLIP9_15, { 3 });
	EXPECT_EQ(Pick(), POCK1POS);

	EXPECT_TRUE(AutoReload(&mSoldier));
	EXPECT_EQ(mSoldier.inv[HANDPOS].ubGunShotsLeft, 9);
}

TEST_F(ReloadTest, StaysWithTheLoadedAmmoWhileItHelps)
{
	Gun(GLOCK_17, Item("CLIP9_15_AP"), 1);
	Magazines(POCK1POS, CLIP9_15, { 15 });
	Magazines(POCK2POS, Item("CLIP9_15_AP"), { 5 });
	EXPECT_EQ(Pick(), POCK2POS);

	mSoldier.inv[HANDPOS].ubGunShotsLeft = 5;
	EXPECT_EQ(Pick(), POCK1POS);
}

TEST_F(ReloadTest, AnEmptyGunTakesWhateverThereIs)
{
	Gun(GLOCK_17, CLIP9_15, 0);
	Magazines(POCK1POS, CLIP9_30, { 2 });
	EXPECT_EQ(Pick(), POCK1POS);
}

TEST_F(ReloadTest, ReloadsTheSecondGunWhenTheFirstIsFull)
{
	Gun(GLOCK_17, CLIP9_15, 15);
	Gun(Item("BERETTA_92F"), CLIP9_15, 0, SECONDHANDPOS);
	Magazines(POCK1POS, CLIP9_15, { 12 });
	mSoldier.bActionPoints = 25;
	EXPECT_GT(GetAPsToAutoReload(&mSoldier), 0);
	EXPECT_TRUE(AutoReload(&mSoldier));
	EXPECT_EQ(mSoldier.inv[HANDPOS].ubGunShotsLeft, 15);
	EXPECT_EQ(mSoldier.inv[SECONDHANDPOS].ubGunShotsLeft, 12);
}

TEST_F(ReloadTest, ASwapTakesAnotherAmmoForAFullGun)
{
	UINT16 const ap = Item("CLIP9_15_AP");
	Gun(GLOCK_17, CLIP9_15, 15);
	Magazines(POCK1POS, CLIP9_15, { 15 });
	EXPECT_EQ(FindAmmoToReload(&mSoldier, HANDPOS, NO_SLOT, ReloadAim::Swap), NO_SLOT);

	Magazines(POCK2POS, ap, { 9 });
	EXPECT_EQ(FindAmmoToReload(&mSoldier, HANDPOS, NO_SLOT, ReloadAim::Swap), NO_SLOT);

	Magazines(POCK3POS, ap, { 15 });
	EXPECT_EQ(Pick(), NO_SLOT);
	EXPECT_EQ(FindAmmoToReload(&mSoldier, HANDPOS, NO_SLOT, ReloadAim::Swap), POCK3POS);

	mSoldier.bActionPoints = 25;
	EXPECT_FALSE(AutoReload(&mSoldier));
	EXPECT_TRUE(AutoReload(&mSoldier, ReloadAim::Swap));
	EXPECT_EQ(mSoldier.inv[HANDPOS].usGunAmmoItem, ap);
	EXPECT_EQ(mSoldier.inv[HANDPOS].ubGunShotsLeft, 15);
}
