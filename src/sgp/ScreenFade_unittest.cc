#include "ScreenFade.h"

#include <gtest/gtest.h>

using namespace std::chrono_literals;
using sgp::GameClock;
using sgp::ScreenFade;

namespace
{
GameClock::time_point const T0{ 5s };
}

TEST(ScreenFade, nothingUntilStarted)
{
	ScreenFade f;
	f.OnPresent(T0);
	EXPECT_FALSE(f.Active());
	EXPECT_EQ(f.Level(T0), 0.0f);
}

TEST(ScreenFade, onlyGetsBrighter)
{
	ScreenFade f;
	f.Start(150ms);
	float last = 1.0f;
	int frames = 0;
	for (auto now = T0; f.Active(); now += 16ms, ++frames)
	{
		ASSERT_LT(frames, 20);
		f.OnPresent(now);
		float const level = f.Level(now);
		if (frames == 0)
			EXPECT_EQ(level, 1.0f);
		else
			EXPECT_LT(level, last);
		last = level;
	}
	EXPECT_EQ(last, 0.0f);
	EXPECT_EQ(frames, 11);
}

TEST(ScreenFade, slowFirstFrameIsStillBlack)
{
	ScreenFade f;
	f.Start(150ms);
	EXPECT_EQ(f.Level(T0), 1.0f);
	f.OnPresent(T0 + 3s); // the load took this long
	EXPECT_EQ(f.Level(T0 + 3s), 1.0f);
	EXPECT_NEAR(f.Level(T0 + 3s + 15ms), 0.9f, 0.001f);
}

TEST(ScreenFade, slowFrameDoesNotSkipIt)
{
	ScreenFade f;
	f.Start(150ms);
	f.OnPresent(T0);
	float const step = 34.0f / 150.0f;
	EXPECT_NEAR(f.Level(T0 + 110ms), 1.0f - step, 0.001f);
	f.OnPresent(T0 + 110ms);
	EXPECT_NEAR(f.Level(T0 + 110ms), 1.0f - step, 0.001f);
	EXPECT_NEAR(f.Level(T0 + 125ms), 0.9f - step, 0.001f);
}

TEST(ScreenFade, lookingDoesNotMoveIt)
{
	ScreenFade f;
	f.Start(150ms);
	EXPECT_EQ(f.Level(T0 + 1s), 1.0f);
	f.OnPresent(T0 + 2s);
	EXPECT_EQ(f.Level(T0 + 2s), 1.0f);
	float const level = f.Level(T0 + 2s + 30ms);
	EXPECT_EQ(f.Level(T0 + 2s + 30ms), level);
	EXPECT_TRUE(f.Active());
}

TEST(ScreenFade, restartIsBlackAgain)
{
	ScreenFade f;
	f.Start(150ms);
	f.OnPresent(T0);
	f.OnPresent(T0 + 100ms);
	f.Start(150ms);
	EXPECT_EQ(f.Level(T0 + 100ms), 1.0f);
}
