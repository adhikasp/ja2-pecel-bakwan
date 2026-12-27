#include "gtest/gtest.h"

#include "Timer_Control.h"

namespace
{

int gCalls;

void SetsItselfAgain()
{
	// Without the limit a broken timer would overflow the stack here instead of failing the test.
	if (++gCalls < 10)
	{
		SetCustomizableTimerCallbackAndDelay(2s, SetsItselfAgain, false);
	}
}

void JustCounts()
{
	++gCalls;
}

class CustomizableTimerTest : public testing::Test
{
  protected:
	void SetUp() override
	{
		gCalls = 0;
		gpCustomizableTimerCallback = nullptr;
	}

	void TearDown() override { gpCustomizableTimerCallback = nullptr; }
};

} // namespace

// The "someone else is in this sector" notice sets itself again while a dialogue is open. When a
// second battle was won before it got through, setting it called the pending one, which called
// itself until the stack was full.
TEST_F(CustomizableTimerTest, APendingCallbackThatSetsItselfAgainRunsOnce)
{
	SetCustomizableTimerCallbackAndDelay(3s, SetsItselfAgain, false);
	EXPECT_EQ(gCalls, 0);

	SetCustomizableTimerCallbackAndDelay(3s, SetsItselfAgain, false);
	EXPECT_EQ(gCalls, 1);
	EXPECT_EQ(gpCustomizableTimerCallback, &SetsItselfAgain);
}

TEST_F(CustomizableTimerTest, ThePendingCallbackRunsBeforeANewOneTakesItsPlace)
{
	SetCustomizableTimerCallbackAndDelay(3s, JustCounts, false);
	SetCustomizableTimerCallbackAndDelay(3s, SetsItselfAgain, false);
	EXPECT_EQ(gCalls, 1);
	EXPECT_EQ(gpCustomizableTimerCallback, &SetsItselfAgain);
}

TEST_F(CustomizableTimerTest, ReplaceDropsThePendingCallback)
{
	SetCustomizableTimerCallbackAndDelay(3s, JustCounts, false);
	SetCustomizableTimerCallbackAndDelay(3s, SetsItselfAgain, true);
	EXPECT_EQ(gCalls, 0);
	EXPECT_EQ(gpCustomizableTimerCallback, &SetsItselfAgain);
}
