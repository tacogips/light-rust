use std::fmt;

#[derive(Debug, Clone, PartialEq)]
pub enum Shape {
    Circle { radius: f64 },
    Rect { width: f64, height: f64 },
}

pub trait Describe {
    fn describe(&self) -> String;
    fn sides(&self) -> u32;
}

impl Shape {
    pub fn area(&self) -> f64 {
        match self {
            Shape::Circle { radius } => std::f64::consts::PI * radius * radius,
            Shape::Rect { width, height } => width * height,
        }
    }

    pub fn scale(&self, factor: f64) -> Shape {
        match self {
            Shape::Circle { radius } => Shape::Circle {
                radius: radius * factor,
            },
            Shape::Rect { width, height } => Shape::Rect {
                width: width * factor,
                height: height * factor,
            },
        }
    }
}

impl Describe for Shape {
    fn describe(&self) -> String {
        format!("{self} with area {:.2}", self.area())
    }

    fn sides(&self) -> u32 {
        match self {
            Shape::Circle { .. } => 0,
            Shape::Rect { .. } => 4,
        }
    }
}

impl fmt::Display for Shape {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Shape::Circle { radius } => write!(f, "circle r={radius}"),
            Shape::Rect { width, height } => write!(f, "rect {width}x{height}"),
        }
    }
}

pub struct Canvas {
    shapes: Vec<Shape>,
    label: String,
}

impl Canvas {
    pub fn new(label: &str) -> Self {
        Canvas {
            shapes: Vec::new(),
            label: label.to_string(),
        }
    }

    pub fn add(&mut self, shape: Shape) {
        self.shapes.push(shape);
    }

    pub fn label(&self) -> &str {
        &self.label
    }

    pub fn total_area(&self) -> f64 {
        self.shapes.iter().map(Shape::area).sum()
    }

    pub fn largest(&self) -> Option<&Shape> {
        self.shapes
            .iter()
            .max_by(|a, b| a.area().total_cmp(&b.area()))
    }

    pub fn into_shapes(self) -> Vec<Shape> {
        self.shapes
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn total_area_adds_shapes() {
        let mut canvas = Canvas::new("t");
        canvas.add(Shape::Rect {
            width: 3.0,
            height: 4.0,
        });
        assert_eq!(canvas.total_area(), 12.0);
    }
}
