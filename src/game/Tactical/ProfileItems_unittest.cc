#include "gtest/gtest.h"

#include "DefaultContentManagerUT.h"
#include "Items.h"
#include "Overhead.h"
#include "Soldier_Control.h"
#include "Soldier_Profile.h"

namespace
{
// What a person owns by profile: gifts, and the gear the campaign hands out.
class ProfileItemsTest : public DefaultContentManagerUT::BaseTest
{
  protected:
	void SetUp() override
	{
		BaseTest::SetUp();
		mProfile = gMercProfiles[FATIMA];
		gMercProfiles[FATIMA] = MERCPROFILESTRUCT{};
	}

	void TearDown() override
	{
		if (mSoldier != nullptr) *mSoldier = SOLDIERTYPE{};
		gMercProfiles[FATIMA] = mProfile;
		BaseTest::TearDown();
	}

	SOLDIERTYPE& PutInSector(INT8 const team)
	{
		mSoldier = &Menptr[0];
		*mSoldier = SOLDIERTYPE{};
		mSoldier->bActive = TRUE;
		mSoldier->ubProfile = FATIMA;
		mSoldier->bTeam = team;
		return *mSoldier;
	}

	static BOOLEAN Give(UINT16 const item)
	{
		OBJECTTYPE gift{};
		CreateItem(item, 100, &gift);
		return PlaceObjectInSoldierProfile(FATIMA, &gift);
	}

  private:
	MERCPROFILESTRUCT mProfile{};
	SOLDIERTYPE* mSoldier{};
};
}

TEST_F(ProfileItemsTest, ACivilianWithoutGearKeepsAGift)
{
	SOLDIERTYPE const& fatima = PutInSector(CIV_TEAM);
	EXPECT_TRUE(Give(LETTER));
	EXPECT_NE(FindObjectInSoldierProfile(gMercProfiles[FATIMA], LETTER), NO_SLOT);
	EXPECT_NE(FindObj(&fatima, LETTER), NO_SLOT);
}

TEST_F(ProfileItemsTest, SomebodyOutsideTheSectorKeepsAnItem)
{
	EXPECT_TRUE(Give(HAND_GRENADE));
	EXPECT_NE(FindObjectInSoldierProfile(gMercProfiles[FATIMA], HAND_GRENADE), NO_SLOT);
}

TEST_F(ProfileItemsTest, OurOwnMercNeedsAPocketForIt)
{
	SOLDIERTYPE& merc = PutInSector(OUR_TEAM);
	EXPECT_FALSE(Give(LETTER));
	CreateItem(LBE_VEST, 100, &merc.inv[LBE_VESTPOS]);
	EXPECT_TRUE(Give(LETTER));
	EXPECT_NE(FindObj(&merc, LETTER), NO_SLOT);
}
