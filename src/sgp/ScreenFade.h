#pragma once

/** @file
 * How dark the finished picture is while it fades in from black.
 *
 * It cannot flicker: the level starts at 1 (black) on the first frame that is presented, however long that frame
 * took to make, and only ever falls until it is 0. One slow frame moves it by MAX_STEP at most: the first frame of
 * a loaded sector can take 100 ms, and the fade would otherwise be nearly over when it shows. What is under it is
 * the live game: no screen waits for the fade, so the controls work from its first frame.
 */

#include "Clock.h"

#include <algorithm>
#include <chrono>

namespace sgp
{

class ScreenFade
{
  public:
	/** The most one frame can move the fade along: two frames at 60 Hz. */
	static constexpr std::chrono::milliseconds MAX_STEP{ 34 };

	/** Black from now on; the time starts with the next presented frame. */
	void Start(std::chrono::milliseconds const duration)
	{
		m_duration = duration;
		m_active = duration.count() > 0;
		m_presented = false;
		m_elapsed = {};
	}

	/** A frame is presented at @a now. */
	void OnPresent(GameClock::time_point const now)
	{
		if (!m_active) return;
		m_elapsed = ElapsedAt(now);
		m_presented = true;
		m_last = now;
		if (m_elapsed >= m_duration) m_active = false;
	}

	/** 1 = black, 0 = nothing. Looking does not move the fade along. */
	float Level(GameClock::time_point const now) const
	{
		if (!m_active) return 0.0f;
		std::chrono::duration<float> const elapsed = ElapsedAt(now);
		return std::clamp(1.0f - elapsed / std::chrono::duration<float>(m_duration), 0.0f, 1.0f);
	}

	bool Active() const { return m_active; }

  private:
	GameClock::duration ElapsedAt(GameClock::time_point const now) const
	{
		if (!m_presented) return {};
		return m_elapsed + std::min<GameClock::duration>(now - m_last, MAX_STEP);
	}

	std::chrono::milliseconds m_duration{ 0 };
	GameClock::duration m_elapsed{};
	GameClock::time_point m_last{};
	bool m_active = false;
	bool m_presented = false;
};

}
