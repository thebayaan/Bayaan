//! Bayaan starburst logo (UI_DESIGN_SPEC §1.7) and its placement math.

/// SVG viewBox width of the starburst path.
pub const STARBURST_VIEWBOX_W: f32 = 1023.0;
/// SVG viewBox height of the starburst path.
pub const STARBURST_VIEWBOX_H: f32 = 872.0;

/// Raw SVG path `d` for the Bayaan starburst logo (viewBox `0 0 1023 872`).
pub const STARBURST_PATH_DATA: &str = "M1023 480.093H671.123L996.615 346.416L972.669 288.1L641.861 423.97L892.693 169.029L847.815 124.853L604.737 371.902L739.646 52.616L681.644 28.0892L543.008 356.172V0H479.992V351.951L346.343 26.3902L288.039 50.314L423.88 381.219L168.993 130.307L124.827 175.222L371.823 418.352L52.6049 283.414L28.0833 341.428L356.096 480.093H0V543.123H436.346L381.139 599.247L238.064 748.133L282.943 792.309L418.263 651.314L418.291 651.287L479.992 588.531V667.044V872H543.008V586.778L599.12 641.997L747.975 785.101L792.141 740.213L651.177 604.864L651.149 604.837L588.407 543.123H666.903H1023V480.093Z";

/// Where to draw the starburst: `canvas.translate(x, y); canvas.scale(scale, scale)` then draw
/// the path parsed from [`STARBURST_PATH_DATA`]. `width`/`height` are the on-canvas size.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct StarburstPlacement {
    pub x: f32,
    pub y: f32,
    pub scale: f32,
    pub width: f32,
    pub height: f32,
}

/// The path data as an owned string for hosts that cannot read Rust consts.
pub fn starburst_path_data() -> String {
    STARBURST_PATH_DATA.to_owned()
}

/// Placement of a starburst fitted by width into a square `icon_size` box whose top-left is
/// `(box_x, box_y)`; the (wider than tall) logo is vertically centered like the RN card.
pub fn starburst_in_box(box_x: f32, box_y: f32, icon_size: f32) -> StarburstPlacement {
    let size = if icon_size.is_finite() && icon_size > 0.0 {
        icon_size
    } else {
        0.0
    };
    let scale = size / STARBURST_VIEWBOX_W;
    let height = STARBURST_VIEWBOX_H * scale;
    StarburstPlacement {
        x: box_x,
        y: box_y + (size - height) / 2.0,
        scale,
        width: size,
        height,
    }
}

/// Placement of a starburst of the given on-canvas `width`, centered on `(cx, cy)`.
pub fn starburst_centered(cx: f32, cy: f32, width: f32) -> StarburstPlacement {
    let width = if width.is_finite() && width > 0.0 {
        width
    } else {
        0.0
    };
    let scale = width / STARBURST_VIEWBOX_W;
    let height = STARBURST_VIEWBOX_H * scale;
    StarburstPlacement {
        x: cx - width / 2.0,
        y: cy - height / 2.0,
        scale,
        width,
        height,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn path_is_well_formed() {
        assert!(STARBURST_PATH_DATA.starts_with("M1023 480.093H"));
        assert!(STARBURST_PATH_DATA.ends_with('Z'));
        assert_eq!(STARBURST_PATH_DATA.matches('M').count(), 1);
        assert_eq!(STARBURST_PATH_DATA.matches('Z').count(), 1);
    }

    #[test]
    fn icon_box_is_vertically_centered() {
        let p = starburst_in_box(10.0, 20.0, 28.0);
        assert!((p.scale - 28.0 / 1023.0).abs() < 1e-6);
        assert!((p.height - 872.0 * p.scale).abs() < 1e-4);
        assert!((p.y - (20.0 + (28.0 - p.height) / 2.0)).abs() < 1e-4);
        assert_eq!(p.x, 10.0);
    }

    #[test]
    fn centered_placement() {
        let p = starburst_centered(540.0, 500.0, 600.0);
        assert!((p.x + p.width / 2.0 - 540.0).abs() < 1e-3);
        assert!((p.y + p.height / 2.0 - 500.0).abs() < 1e-3);
    }

    #[test]
    fn bad_sizes_collapse_to_zero() {
        assert_eq!(starburst_in_box(0.0, 0.0, f32::NAN).scale, 0.0);
        assert_eq!(starburst_centered(0.0, 0.0, -4.0).width, 0.0);
    }
}
