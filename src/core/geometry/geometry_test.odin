package geometry

import "core:math/linalg"
import "core:testing"

// Verify Euclid vectors retain native arithmetic and linalg compatibility.
@(test)
geometry_vectors_support_math :: proc(t: ^testing.T) {
    first: Vector3 = {1, 2, 3}
    second: Vector3 = {4, 6, 8}
    testing.expect_value(t, first + second, {5, 8, 11})
    testing.expect_value(t, (second - first) * 0.5, {1.5, 2, 2.5})
    testing.expect_value(t, linalg.dot(first, second), f32(40))
    testing.expect_value(t,
        linalg.cross(Vector3{1, 0, 0}, Vector3{0, 1, 0}), {0, 0, 1})
}

// Verify rectangle edge and visible-overlap semantics.
@(test)
geometry_rectangles_preserve_boundaries :: proc(t: ^testing.T) {
    rectangle: Rectangle = {
        x = 10,
        y = 20,
        width = 30,
        height = 40,
    }
    testing.expect(t, rectangle_contains(rectangle, {10, 20}))
    testing.expect(t, rectangle_contains(rectangle, {40, 60}))
    testing.expect(t, !rectangle_contains(rectangle, {40.01, 60}))
    testing.expect(t, rectangles_intersect(rectangle, {
        x = 39,
        y = 59,
        width = 2,
        height = 2,
    }))
    testing.expect(t, !rectangles_intersect(rectangle, {
        x = 40,
        y = 20,
        width = 1,
        height = 1,
    }))
    testing.expect(t, !rectangles_intersect(rectangle, {
        x = 10,
        y = 20,
        width = 0,
        height = 1,
    }))
}
