//! Real-time safe DSP building blocks. Nothing in this module allocates
//! after construction.

pub mod adsr;
pub mod align;
pub mod delay;
pub mod filter;
pub mod interp;
pub mod oversample;
pub mod smooth;
pub mod stretch;
pub mod svf;

/// Linear gain → decibels (−∞ guarded at −120 dB).
#[inline]
pub fn gain_to_db(g: f32) -> f32 {
    if g <= 1e-6 {
        -120.0
    } else {
        20.0 * g.log10()
    }
}

#[inline]
pub fn db_to_gain(db: f32) -> f32 {
    10f32.powf(db / 20.0)
}

/// Balance pan law: centre = unity on both sides, hard left/right = 0 on
/// the opposite side. `pan` in −1..1.
#[inline]
pub fn pan_gains(pan: f32) -> (f32, f32) {
    let p = pan.clamp(-1.0, 1.0);
    ((1.0 - p).min(1.0), (1.0 + p).min(1.0))
}

/// Channel/insert volume knob (0..1) → linear gain. 0.8 is unity, 1.0 is
/// about +3.9 dB.
#[inline]
pub fn volume_to_gain(v: f32) -> f32 {
    let x = v.max(0.0) / 0.8;
    x * x
}

/// Flushes denormals and non-finite values to zero.
#[inline]
pub fn sanitize(x: f32) -> f32 {
    if x.is_finite() && x.abs() > 1e-20 {
        x
    } else {
        0.0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn volume_curve_unity_at_08() {
        assert!((volume_to_gain(0.8) - 1.0).abs() < 1e-6);
        assert_eq!(volume_to_gain(0.0), 0.0);
    }

    #[test]
    fn pan_centre_is_unity() {
        assert_eq!(pan_gains(0.0), (1.0, 1.0));
        assert_eq!(pan_gains(-1.0), (1.0, 0.0));
        assert_eq!(pan_gains(1.0), (0.0, 1.0));
    }

    #[test]
    fn db_roundtrip() {
        for db in [-60.0f32, -6.0, 0.0, 6.0] {
            assert!((gain_to_db(db_to_gain(db)) - db).abs() < 1e-3);
        }
    }
}
