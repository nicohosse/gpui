//! Liquid glass: a translucent surface that lenses, blurs, tints and lights
//! whatever was painted beneath it.
//!
//! Glass is painted with [`Window::paint_glass`](crate::Window::paint_glass)
//! or with the [`glass`](crate::Styled::glass) style. Each renderer captures
//! what was drawn before the glass, blurs it with a Gaussian of the style's
//! radius, and runs one fragment shader over the result. That shader models
//! the glass as a slab whose rim curves down like a squircle, so it
//!
//! - refracts the backdrop through the curved rim, with a little chromatic
//!   dispersion, while the flat middle shows the blurred backdrop undisturbed,
//! - tints like colored glass, with the tint's lightness following the
//!   brightness of what is beneath it,
//! - lights the rim with a Fresnel highlight from a movable light, darkens the
//!   rim facing away from it, and can glow where it is touched,
//! - drops a soft shadow that deepens over busy content and fades over plain
//!   light backgrounds, and
//! - melts shapes of one group into each other when they come close.
//!
//! The shader is the same on every platform, so glass looks the same on each.

use crate::{Bounds, Corners, Hsla, Pixels, Point, ScaledPixels, point, px};
use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

/// The most shapes one glass group can hold.
pub const MAX_GLASS_SHAPES: usize = 4;

/// How a glass surface treats what is beneath it.
///
/// Lengths are in logical pixels and scale with the window. The defaults are
/// a neutral starting point; applications usually derive every value from
/// their design tokens.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize, JsonSchema)]
pub struct GlassStyle {
    /// The glass's color. Its alpha is how strongly it tints the backdrop.
    pub tint: Hsla,
    /// How far the tint's lightness follows the backdrop's, from 0 (a flat
    /// tint) to 1 (the tint takes the backdrop's lightness).
    pub tone_range: f32,
    /// The standard deviation of the Gaussian blur applied to the backdrop.
    pub blur: Pixels,
    /// How far the blur adapts to what lies beneath, from 0 (the full blur
    /// everywhere) to 1 (the full blur only over busy content, so the glass
    /// stays clear over plain content and blurs only where detail would
    /// show through its text).
    pub blur_adaptivity: f32,
    /// How saturated the backdrop is beneath the tint. 1 leaves it unchanged.
    pub saturation: f32,
    /// How wide the curved rim is. Refraction and the rim light happen there.
    pub bevel: Pixels,
    /// How far the rim displaces the backdrop at its steepest point. Positive
    /// values pull in what lies just outside the glass, as thick glass does.
    pub refraction: Pixels,
    /// How far the color channels separate under refraction, as a fraction
    /// of the displacement.
    pub dispersion: f32,
    /// The corner exponent: 2 draws circular corners, larger values draw the
    /// continuous corners of a superellipse.
    pub corner_exponent: f32,
    /// How close shapes of one group must come before they melt together.
    pub merge: Pixels,
    /// The highlight color on the rim. Its alpha is the highlight's strength.
    pub rim: Hsla,
    /// The width of the bright line along the edge.
    pub rim_width: Pixels,
    /// Where the light comes from, in degrees clockwise from the top of the
    /// window: 315 is the top left.
    pub light_angle: f32,
    /// How bright the Fresnel highlight across the rim is.
    pub specular: f32,
    /// How much the rim facing away from the light darkens.
    pub shade: f32,
    /// The drop shadow's color. Its alpha is the shadow's strength.
    pub shadow: Hsla,
    /// The standard deviation of the drop shadow.
    pub shadow_blur: Pixels,
    /// How far the drop shadow falls from the glass.
    pub shadow_offset: Point<Pixels>,
    /// How much the tint and shadow adapt to the backdrop, from 0 to 1.
    pub adaptivity: f32,
    /// A glow where the glass is touched, if any.
    pub glow: Option<GlassGlow>,
    /// How far the glass has materialized, from 0 (invisible) to 1. Glass
    /// appears by gaining its lensing, blur and light, not by fading in.
    pub materialize: f32,
    /// How far the refraction lags behind the glass, as when the glass
    /// moves over content: the backdrop the rim bends is drawn from this
    /// much further along, scaled by how much the rim bends. It applies
    /// around the touch that moves the glass, through the reach of its
    /// glow, so other glass of the same group keeps its refraction still.
    /// Zero when nothing moves.
    pub parallax: Point<Pixels>,
    /// Text the glass must keep legible, if any: where the backdrop would
    /// leave that text below its contrast, the tint thickens just enough to
    /// restore it, so glass can stay clear over plain content and still
    /// hold its text over bright or busy content.
    pub legibility: Option<GlassLegibility>,
    /// The least tint strength over a flat backdrop, from 0 to 1. Glass
    /// shows by bending what lies beneath it, so over a plain ground it
    /// would vanish; there its tint thickens to at least this, and over
    /// detail it keeps the tint's own alpha. 0 leaves the tint as it is.
    pub flat_tint: f32,
    /// How much brighter the rim is over a flat backdrop, as a share of its
    /// strength: 0.5 is half again as bright. Over detail the rim keeps its
    /// own strength. 0 leaves it as it is.
    pub flat_rim: f32,
}

/// Text that glass keeps legible over any backdrop.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize, JsonSchema)]
pub struct GlassLegibility {
    /// The text's color.
    pub text: Hsla,
    /// The contrast ratio the text keeps against the glass beneath it, such
    /// as 4.5 for body text under WCAG 2.
    pub contrast: f32,
}

impl GlassLegibility {
    /// The bound the glass shader holds the luminance beneath the text to,
    /// in linear light: positive for light text, which the glass keeps at
    /// most that bright, and negative for dark text, which it keeps at least
    /// that bright. 0 holds nothing.
    pub fn luminance_bound(&self) -> f32 {
        let text = relative_luminance(self.text);
        let contrast = self.contrast.max(1.);
        let darkest = (text + 0.05) / contrast - 0.05;
        let brightest = contrast * (text + 0.05) - 0.05;

        // Text keeps its contrast on the side of the glass it can reach:
        // light text over glass darker than it, dark text over lighter.
        if darkest > 0. {
            darkest.max(f32::EPSILON)
        } else if brightest < 1. {
            -brightest.max(f32::EPSILON)
        } else {
            0.
        }
    }
}

/// The relative luminance of `color` as WCAG 2 defines it, in linear light.
fn relative_luminance(color: Hsla) -> f32 {
    let rgba = crate::Rgba::from(color);
    let linear = |channel: f32| {
        if channel <= 0.04045 {
            channel / 12.92
        } else {
            ((channel + 0.055) / 1.055).powf(2.4)
        }
    };

    0.2126 * linear(rgba.r) + 0.7152 * linear(rgba.g) + 0.0722 * linear(rgba.b)
}

impl Default for GlassStyle {
    fn default() -> Self {
        Self {
            tint: Hsla {
                h: 0.,
                s: 0.,
                l: 1.,
                a: 0.2,
            },
            tone_range: 0.2,
            blur: px(12.),
            blur_adaptivity: 0.,
            saturation: 1.6,
            bevel: px(14.),
            refraction: px(10.),
            dispersion: 0.15,
            corner_exponent: 2.,
            merge: px(16.),
            rim: Hsla {
                h: 0.,
                s: 0.,
                l: 1.,
                a: 0.6,
            },
            rim_width: px(1.),
            light_angle: 315.,
            specular: 0.5,
            shade: 0.15,
            shadow: Hsla {
                h: 0.,
                s: 0.,
                l: 0.,
                a: 0.25,
            },
            shadow_blur: px(16.),
            shadow_offset: point(px(0.), px(6.)),
            adaptivity: 1.,
            glow: None,
            materialize: 1.,
            parallax: Point::default(),
            legibility: None,
            flat_tint: 0.,
            flat_rim: 0.,
        }
    }
}

impl GlassStyle {
    /// How far beyond its shapes the glass draws, for its shadow.
    pub fn overhang(&self) -> Pixels {
        if self.shadow.a <= 0. {
            return px(1.);
        }
        let offset = self.shadow_offset.x.abs().max(self.shadow_offset.y.abs());
        self.shadow_blur * 3. + offset + px(1.)
    }

    /// How far beyond its shapes the glass reads the backdrop.
    pub fn reach(&self) -> Pixels {
        self.blur * 3. + self.refraction.abs() * (1. + self.dispersion.abs()) + px(2.)
    }
}

/// A glow on glass, where it is touched.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize, JsonSchema)]
pub struct GlassGlow {
    /// The centre of the glow.
    pub center: Point<Pixels>,
    /// How far the glow spreads.
    pub radius: Pixels,
    /// The glow's color. Its alpha is the glow's strength.
    pub color: Hsla,
}

/// One shape of a glass group, in device pixels.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct GlassShape {
    /// The shape's bounds.
    pub bounds: Bounds<ScaledPixels>,
    /// The radii of the shape's corners.
    pub corner_radii: Corners<ScaledPixels>,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn legible_text_bounds_the_glass_on_the_side_it_can_reach() {
        let bound = |text, contrast| GlassLegibility { text, contrast }.luminance_bound();

        // White text needs the glass at most this bright, black text at
        // least this bright, and text no glass can serve holds nothing.
        assert!((bound(crate::white(), 4.5) - (1.05 / 4.5 - 0.05)).abs() < 1e-4);
        assert!((bound(crate::black(), 4.5) + (4.5 * 0.05 - 0.05)).abs() < 1e-4);
        assert_eq!(bound(crate::hsla(0., 0., 0.5, 1.), 21.), 0.);
    }

    #[test]
    fn reach_covers_blur_and_refraction() {
        let style = GlassStyle::default();
        assert!(style.reach() > style.blur * 3.);
        assert!(style.reach() > style.refraction);
    }
}
