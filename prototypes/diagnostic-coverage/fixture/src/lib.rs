//! Control crate for the diagnostic coverage probe. Keep it dependency-free.

/// Adds the squares of two expressions. Used to test errors inside expansions.
macro_rules! square_sum {
    ($a:expr, $b:expr) => {{
        let a: f64 = $a;
        let b: f64 = $b;
        a * a + b * b
    }};
}

pub mod report;
pub mod shapes;
