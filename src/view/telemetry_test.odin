package view

import testing "core:testing"
import viewtelemetry "telemetry"
import telemetrymodel "telemetry/model"

// Keep startup at zero and publish independent peaks only at the exact boundary.
@(test)
particle_counts_publish_completed_interval_peaks :: proc(t: ^testing.T) {
    intervals: telemetrymodel.Particle_Count_Intervals
    period := telemetrymodel.PARTICLE_COUNT_INTERVAL_NS
    start: u64 = 123
    viewtelemetry.collect_particle_counts(&intervals, start, {
        dust = 9,
        trail = 1,
        ui_dust = 3,
    })
    viewtelemetry.collect_particle_counts(&intervals, start + period - 1, {
        dust = 4,
        trail = 8,
        ui_dust = 6,
    })
    testing.expect_value(t, intervals.published, {})
    viewtelemetry.collect_particle_counts(&intervals, start + period, {
        dust = 100,
        trail = 200,
        ui_dust = 400,
    })
    testing.expect_value(t, intervals.published, {
        dust = 9,
        trail = 8,
        ui_dust = 6,
    })
    testing.expect_value(t, intervals.collecting, {
        dust = 100,
        trail = 200,
        ui_dust = 400,
    })
    viewtelemetry.collect_particle_counts(&intervals, start + period + 1, {})
    testing.expect_value(t, intervals.published, {
        dust = 9,
        trail = 8,
        ui_dust = 6,
    })
    viewtelemetry.collect_particle_counts(&intervals, start + 2 * period, {})
    testing.expect_value(t, intervals.published, {
        dust = 100,
        trail = 200,
        ui_dust = 400,
    })
    viewtelemetry.collect_particle_counts(&intervals, start + 3 * period, {})
    testing.expect_value(t, intervals.published, {})
}

// Late display frames preserve fixed boundaries rather than restarting the timer.
@(test)
particle_counts_preserve_interval_cadence :: proc(t: ^testing.T) {
    intervals: telemetrymodel.Particle_Count_Intervals
    period := telemetrymodel.PARTICLE_COUNT_INTERVAL_NS
    viewtelemetry.collect_particle_counts(&intervals, 0, {
        dust = 10,
        trail = 20,
        ui_dust = 40,
    })
    viewtelemetry.collect_particle_counts(&intervals, period + period / 4, {
        dust = 4,
        trail = 3,
        ui_dust = 1,
    })
    testing.expect_value(t, intervals.started_at, period)
    testing.expect_value(t, intervals.published, {
        dust = 10,
        trail = 20,
        ui_dust = 40,
    })
    viewtelemetry.collect_particle_counts(&intervals, 2 * period - 1, {})
    testing.expect_value(t, intervals.published, {
        dust = 10,
        trail = 20,
        ui_dust = 40,
    })
    viewtelemetry.collect_particle_counts(&intervals, 2 * period, {})
    testing.expect_value(t, intervals.published, {
        dust = 4,
        trail = 3,
        ui_dust = 1,
    })
}

// A display stall cannot carry stale observations into unsampled completed intervals.
@(test)
particle_counts_expire_unsampled_intervals :: proc(t: ^testing.T) {
    intervals: telemetrymodel.Particle_Count_Intervals
    period := telemetrymodel.PARTICLE_COUNT_INTERVAL_NS
    viewtelemetry.collect_particle_counts(&intervals, 0, {
        dust = 100,
        trail = 200,
        ui_dust = 400,
    })
    viewtelemetry.collect_particle_counts(&intervals, 3 * period + period / 2, {
        dust = 1,
        trail = 2,
        ui_dust = 4,
    })
    testing.expect_value(t, intervals.published, {})
    testing.expect_value(t, intervals.started_at, 3 * period)
    viewtelemetry.collect_particle_counts(&intervals, 4 * period, {})
    testing.expect_value(t, intervals.published, {
        dust = 1,
        trail = 2,
        ui_dust = 4,
    })
}
