//! Sample interpolation.

/// 4-point, 3rd-order Hermite interpolation of `data` at fractional
/// position `pos`. Out-of-range neighbours read as zero.
#[inline]
pub fn hermite(data: &[f32], pos: f64) -> f32 {
    let i = pos.floor() as isize;
    let t = (pos - i as f64) as f32;
    let at = |k: isize| -> f32 {
        if k >= 0 && (k as usize) < data.len() {
            data[k as usize]
        } else {
            0.0
        }
    };
    let (xm1, x0, x1, x2) = (at(i - 1), at(i), at(i + 1), at(i + 2));
    let c0 = x0;
    let c1 = 0.5 * (x1 - xm1);
    let c2 = xm1 - 2.5 * x0 + 2.0 * x1 - 0.5 * x2;
    let c3 = 0.5 * (x2 - xm1) + 1.5 * (x0 - x1);
    ((c3 * t + c2) * t + c1) * t + c0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn exact_at_integer_positions() {
        let d = [0.0, 0.5, -0.25, 1.0, 0.0];
        for (i, v) in d.iter().enumerate() {
            assert!((hermite(&d, i as f64) - v).abs() < 1e-6);
        }
    }

    #[test]
    fn reproduces_linear_ramp() {
        let d: Vec<f32> = (0..10).map(|i| i as f32).collect();
        assert!((hermite(&d, 4.25) - 4.25).abs() < 1e-5);
    }
}
