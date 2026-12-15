#pragma once

#include <RmlUi/Core.h>

#include <cmath>

namespace nui
{

/** Screen-space zoom for transitional presents. Geometry and its scissor move
 * together; layout and input coordinates are unchanged. */
struct UiPaintZoom
{
	float scale = 1.f;
	Rml::Vector2f center{};

	Rml::Vector2f Apply(Rml::Vector2f p) const { return scale == 1.f ? p : center + (p - center) * scale; }

	Rml::Rectanglei Apply(Rml::Rectanglei r) const
	{
		if (scale == 1.f) return r;
		auto const min = Apply(Rml::Vector2f(float(r.Left()), float(r.Top())));
		auto const max = Apply(Rml::Vector2f(float(r.Right()), float(r.Bottom())));
		return Rml::Rectanglei::FromCorners({ int(std::floor(min.x)), int(std::floor(min.y)) },
											{ int(std::ceil(max.x)), int(std::ceil(max.y)) });
	}
};

}
