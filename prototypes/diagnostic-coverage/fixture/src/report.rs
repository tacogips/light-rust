use crate::shapes::{Canvas, Describe, Shape};

pub fn summarize(canvas: &Canvas) -> String {
    let total = canvas.total_area();
    let largest = canvas
        .largest()
        .map(|shape| shape.describe())
        .unwrap_or_else(|| "none".to_string());
    format!("{}: total {total:.2}, largest {largest}", canvas.label())
}

pub fn doubled(shape: &Shape) -> Shape {
    shape.scale(2.0)
}

pub fn diagonal_squared(shape: &Shape) -> f64 {
    square_sum!(shape.area(), 1.0)
}

pub fn sorted_areas(canvas: Canvas) -> Vec<f64> {
    let mut areas: Vec<f64> = canvas.into_shapes().iter().map(Shape::area).collect();
    areas.sort_by(f64::total_cmp);
    areas
}
