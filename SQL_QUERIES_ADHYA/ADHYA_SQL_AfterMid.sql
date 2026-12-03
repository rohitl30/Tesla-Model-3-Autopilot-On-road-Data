USE tesla_autopilot;

/* A1.1: How long do uninterrupted autosteer-restriction spells last?
Techniques: Chained CTEs, LAG, cumulative SUM OVER, gaps-and-islands
Purpose: Describe persistence of restrictions; a sample count alone cannot distinguish many short spells from a few long ones.
Logic: Order each drive by source sample ID. Start a new group on a flag change, missing flag, or timestamp gap. Summarize groups with flag 1.
Interpretation: Span is last minus first observed time, not exact event duration. Boundary spells can be truncated. The 0.5-second break rule and 10-second summary threshold are analysis choices.
Dashboard idea: Bar chart of longest restriction spell by drive.
*/
WITH previous_values AS (
        SELECT ts.drive_id, ts.sample_id, ts.time_epoch,
               ap.ui_autosteer_restricted AS restricted,
               LAG(ap.ui_autosteer_restricted) OVER w AS prev_restricted,
               LAG(ts.time_epoch) OVER w AS prev_time
        FROM telemetry_sample ts
        LEFT JOIN autopilot_telemetry ap ON ap.sample_id = ts.sample_id
        WINDOW w AS (PARTITION BY ts.drive_id ORDER BY ts.sample_id)
    ), marked AS (
        SELECT *, CASE
            WHEN restricted IS NULL OR prev_restricted IS NULL
              OR restricted <> prev_restricted
              OR time_epoch IS NULL OR prev_time IS NULL
              OR time_epoch - prev_time <= 0 OR time_epoch - prev_time > 0.5
            THEN 1 ELSE 0 END AS new_group
        FROM previous_values
    ), grouped AS (
        SELECT *, SUM(new_group) OVER (
            PARTITION BY drive_id ORDER BY sample_id
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS spell_id
        FROM marked
    ), spells AS (
        SELECT drive_id, spell_id, COUNT(*) AS samples,
               MAX(time_epoch) - MIN(time_epoch) AS observed_span_seconds
        FROM grouped
        WHERE restricted = 1 AND time_epoch IS NOT NULL
        GROUP BY drive_id, spell_id
    )
    SELECT drive_id, COUNT(*) AS restriction_spells,
           ROUND(AVG(observed_span_seconds), 2) AS mean_span_seconds,
           ROUND(MAX(observed_span_seconds), 2) AS longest_span_seconds,
           SUM(CASE WHEN observed_span_seconds >= 10 THEN 1 ELSE 0 END)
               AS spells_at_least_10_seconds
    FROM spells
    GROUP BY drive_id
    ORDER BY longest_span_seconds DESC, drive_id;


/* A1.2: Does steering demand differ across lane-curvature quartiles within drives?
Techniques: INNER JOIN, CTEs, NTILE, two-stage aggregation
Purpose: Relate the lane model to steering response instead of repeating engagement percentages.
Logic: Use moving samples with valid lane widths, divide each drive into four groups by absolute lane-curvature parameter C2, then average steering magnitude in each group.
Interpretation: Each drive receives equal weight in the final means. NTILE balances row counts and may split ties; quartiles are relative within each drive, not shared physical curvature limits.
Dashboard idea: Column chart of steering magnitude by curvature quartile.
*/
WITH ranked AS (
        SELECT ts.drive_id,
               ABS(rc.das_virtual_lane_c2_m_1) AS abs_c2,
               ABS(b.veh_steering_angle_deg) AS abs_steering,
               NTILE(4) OVER (
                   PARTITION BY ts.drive_id
                   ORDER BY ABS(rc.das_virtual_lane_c2_m_1), ts.sample_id
               ) AS curvature_quartile
        FROM telemetry_sample ts
        INNER JOIN road_context rc ON rc.sample_id = ts.sample_id
        INNER JOIN brake_dynamics_telemetry b ON b.sample_id = ts.sample_id
        INNER JOIN vehicle_telemetry v ON v.sample_id = ts.sample_id
        WHERE rc.das_virtual_lane_c2_m_1 IS NOT NULL
          AND rc.das_virtual_lane_width_m > 0 AND rc.das_virtual_lane_width_m <> 2
          AND b.veh_steering_angle_deg IS NOT NULL AND v.veh_speed_kph > 5
    ), per_drive AS (
        SELECT drive_id, curvature_quartile, COUNT(*) AS samples,
               AVG(abs_c2) AS mean_abs_c2, AVG(abs_steering) AS mean_abs_steering
        FROM ranked
        GROUP BY drive_id, curvature_quartile
    )
    SELECT curvature_quartile, COUNT(*) AS drives, SUM(samples) AS samples,
           ROUND(AVG(mean_abs_c2), 6) AS mean_drive_abs_c2,
           ROUND(AVG(mean_abs_steering), 2) AS mean_drive_abs_steering_deg
    FROM per_drive
    GROUP BY curvature_quartile
    ORDER BY curvature_quartile;


/* A1.3: Which recorded lane-change abort reasons are followed by driver braking within two seconds?
Techniques: CTEs, LAG, correlated EXISTS, INNER JOIN
Purpose: Explore driver response after an abort state rather than count lane-change labels by road class.
Logic: Identify entries into recorded abort codes 18, 19 and 20. Keep entries with two seconds of recording remaining. EXISTS checks for driver-brake code 2 in the following two seconds.
Interpretation: This measures braking present after an entry, not necessarily a new brake application or a response caused by the abort. A missing reading cannot prove absence of braking.
*/
WITH states AS (
        SELECT ts.drive_id, ts.sample_id, ts.time_epoch,
               ap.das_auto_lane_change_state_code AS state_code,
               ap.das_auto_lane_change_state_label AS state_label,
               LAG(ap.das_auto_lane_change_state_code) OVER w AS prev_code,
               LAG(ts.time_epoch) OVER w AS prev_time,
               MAX(ts.time_epoch) OVER (PARTITION BY ts.drive_id) AS drive_end
        FROM telemetry_sample ts
        INNER JOIN autopilot_telemetry ap ON ap.sample_id = ts.sample_id
        WINDOW w AS (PARTITION BY ts.drive_id ORDER BY ts.sample_id)
    ), events AS (
        SELECT * FROM states
        WHERE state_code IN (18, 19, 20) AND prev_code IS NOT NULL
          AND state_code <> prev_code
          AND time_epoch - prev_time > 0 AND time_epoch - prev_time <= 0.5
          AND drive_end >= time_epoch + 2
    ), responses AS (
        SELECT e.*, CASE WHEN EXISTS (
            SELECT 1 FROM telemetry_sample t
            INNER JOIN brake_dynamics_telemetry b ON b.sample_id = t.sample_id
            WHERE t.drive_id = e.drive_id
              AND t.time_epoch > e.time_epoch AND t.time_epoch <= e.time_epoch + 2
              AND b.esp_driver_brake_apply_code = 2
        ) THEN 1 ELSE 0 END AS brake_observed
        FROM events e
    )
    SELECT state_code, state_label, COUNT(*) AS abort_entries,
           COUNT(DISTINCT drive_id) AS drives,
           SUM(brake_observed) AS entries_with_braking,
           ROUND(100.0 * AVG(brake_observed), 2) AS percent_with_braking
    FROM responses
    GROUP BY state_code, state_label
    ORDER BY abort_entries DESC;


/* A1.4: How do lane-view range and lateral acceleration differ by restriction flag at similar speeds?
Techniques: CREATE OR REPLACE VIEW, INNER JOINs, CASE, two-stage aggregation
Purpose: Compare lane-perception and motion measurements while accounting partly for speed differences.
Logic: The view stores per-drive summaries for restriction flag and speed band. The final query averages those drive summaries with equal weight.
Interpretation: Speed grouping is not full experimental matching. The view range is a recorded model signal, not verified sensor visibility.
*/
CREATE OR REPLACE VIEW v_final_lane_response AS
    SELECT ts.drive_id, ap.ui_autosteer_restricted AS restricted,
           CASE WHEN v.veh_speed_kph < 30 THEN '05-30 kph'
                WHEN v.veh_speed_kph < 60 THEN '30-60 kph'
                ELSE '60+ kph' END AS speed_band,
           COUNT(*) AS samples,
           AVG(rc.das_virtual_lane_view_range_m) AS mean_view_range_m,
           AVG(ABS(b.rcm_lateral_accel_m_s_2)) AS mean_abs_lateral_accel
    FROM telemetry_sample ts
    INNER JOIN autopilot_telemetry ap ON ap.sample_id = ts.sample_id
    INNER JOIN road_context rc ON rc.sample_id = ts.sample_id
    INNER JOIN vehicle_telemetry v ON v.sample_id = ts.sample_id
    INNER JOIN brake_dynamics_telemetry b ON b.sample_id = ts.sample_id
    WHERE ap.ui_autosteer_restricted IN (0, 1) AND v.veh_speed_kph >= 5
      AND rc.das_virtual_lane_view_range_m > 0
      AND b.rcm_lateral_accel_m_s_2 IS NOT NULL
    GROUP BY ts.drive_id, ap.ui_autosteer_restricted, speed_band;

    SELECT restricted, speed_band, COUNT(*) AS drives, SUM(samples) AS samples,
           ROUND(AVG(mean_view_range_m), 2) AS equal_drive_mean_view_range_m,
           ROUND(AVG(mean_abs_lateral_accel), 3) AS equal_drive_mean_lateral_accel
    FROM v_final_lane_response
    GROUP BY restricted, speed_band
    ORDER BY speed_band, restricted;


/* A1.5: How much does the lane-width estimate vary between repeated drives on the same route and gap setting?
Techniques: CTE, self-join, non-equality join condition
Purpose: Assess repeatability of lane estimates in a more comparable route/setting group.
Logic: Calculate each drive mean, self-join summaries with matching route and planned gap setting, and keep each unordered drive pair once.
Interpretation: These are trip-level averages; identical route labels do not guarantee identical lane use or conditions.
*/
WITH widths AS (
        SELECT d.drive_id, d.route, d.gap_setting,
               COUNT(*) AS samples, AVG(rc.das_virtual_lane_width_m) AS mean_width
        FROM drive d
        INNER JOIN telemetry_sample ts ON ts.drive_id = d.drive_id
        INNER JOIN road_context rc ON rc.sample_id = ts.sample_id
        WHERE rc.das_virtual_lane_width_m > 0 AND rc.das_virtual_lane_width_m <> 2
          AND d.route IS NOT NULL AND d.gap_setting IS NOT NULL
        GROUP BY d.drive_id, d.route, d.gap_setting
    )
    SELECT a.route, a.gap_setting, a.drive_id AS drive_a, b.drive_id AS drive_b,
           a.samples AS samples_a, b.samples AS samples_b,
           ROUND(a.mean_width, 3) AS mean_width_a_m,
           ROUND(b.mean_width, 3) AS mean_width_b_m,
           ROUND(ABS(a.mean_width - b.mean_width), 3) AS absolute_difference_m
    FROM widths a
    INNER JOIN widths b ON b.route = a.route AND b.gap_setting = a.gap_setting
                       AND a.drive_id < b.drive_id
    ORDER BY absolute_difference_m DESC, drive_a, drive_b;


/* A1.6: How does recorded autosteer restriction vary with distance to the next highway branch?
Techniques: Recursive CTE, RIGHT JOIN, non-equi join, conditional aggregation
Purpose: Explore branch proximity and keep distance bins visible even when no samples fall in them.
Logic: Generate six 50-metre bins. Filter branch distances to the documented 0-300 range, excluding 310 (unavailable). RIGHT JOIN preserves every bin.
Interpretation: Bins are [low, high), except the last includes 300. The source caps distance at 300, so that value does not imply an exact distance. NULL percentage means no observations.
*/
WITH RECURSIVE bins AS (
        SELECT 0 AS low_m
        UNION ALL SELECT low_m + 50 FROM bins WHERE low_m < 250
    ), readings AS (
        SELECT rc.sample_id, rc.ui_next_branch_dist_m AS branch_m,
               ap.ui_autosteer_restricted AS restricted
        FROM road_context rc
        INNER JOIN autopilot_telemetry ap ON ap.sample_id = rc.sample_id
        WHERE rc.ui_next_branch_dist_m BETWEEN 0 AND 300
          AND ap.ui_autosteer_restricted IN (0, 1)
    )
    SELECT bins.low_m, bins.low_m + 50 AS high_m,
           COUNT(r.sample_id) AS valid_samples,
           COALESCE(SUM(r.restricted), 0) AS restricted_samples,
           ROUND(100.0 * SUM(r.restricted) / NULLIF(COUNT(r.sample_id), 0), 2)
               AS restricted_percent
    FROM readings r
    RIGHT JOIN bins ON r.branch_m >= bins.low_m
                  AND (r.branch_m < bins.low_m + 50
                       OR (bins.low_m = 250 AND r.branch_m = 300))
    GROUP BY bins.low_m
    ORDER BY bins.low_m;
