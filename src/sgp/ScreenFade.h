#pragma once

/** @file
 * How dark the finished picture is while it fades in from black.
 *
 * Pure function of time, so a fade cannot flicker: the level starts at 1 (black) on the first frame that is
 * presented, however long that frame took to make, and only ever falls until it is 0. What is under it is the
 * live game: no screen waits for the fade, so the controls work from its first frame.
 */

#include "Clock.h"

#include <algorithm>
#include <chrono>

namespace sgp
{

class ScreenFade
{
  public:
	/** Black from now on; the time starts with the next presented frame. */
	void Start(std::chrono::milliseconds const duration)
	{
		m_duration = duration;
		m_active = duration.count() > 0;
		m_presented = false;
	}

	/** A frame is presented at @a now. */
	void OnPresent(GameClock::time_point const now)
	{
		if (!m_active) return;
		if (!m_presented)
		{
			m_presented = true;
			m_start = now;
		}
		else if (now - m_start >= m_duration)
		{
			m_active = false;
		}
	}

	/** 1 = black, 0 = nothing. Looking does not move the fade along. */
	float Level(GameClock::time_point const now) const
	{
		if (!m_active) return 0.0f;
		if (!m_presented) return 1.0f;
		std::chrono::duration<float> const elapsed = now - m_start;
		return std::clamp(1.0f - elapsed / std::chrono::duration<float>(m_duration), 0.0f, 1.0f);
	}

	bool Active() const { return m_active; }

  private:
	std::chrono::milliseconds m_duration{ 0 };
	GameClock::time_point m_start{};
	bool m_active = false;
	bool m_presented = false;
};

}
