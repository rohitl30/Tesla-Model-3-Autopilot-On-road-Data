use tesla_autopilot;

/* A4.1: How often does measured acceleration sit outside the recorded ACC envelope while ACC is on?
Techniques: Chained CTEs, INNER JOIN, CASE, conditional aggregation
Purpose: Compare commanded controller bounds with observed vehicle motion.
Logic: Keep ACC code 4 and valid ordered limits, classify each acceleration with a 0.2 m/s^2 margin, then summarize all three categories per drive.
Interpretation: The 0.2 margin is an analysis parameter. Logging delay, grades and driver input can affect observed acceleration; this is not proof of controller failure.
Dashboard idea: Stacked bar chart of below/within/above-envelope sample shares by drive.
*/
WITH paired AS (
        SELECT ts.drive_id, b.rcm_longitudinal_accel_m_s_2 AS accel,
               ap.das_accel_min_m_s_2 AS lower_limit, ap.das_accel_max_m_s_2 AS upper_limit
        FROM telemetry_sample ts
        INNER JOIN autopilot_telemetry ap ON ap.sample_id = ts.sample_id
        INNER JOIN brake_dynamics_telemetry b ON b.sample_id = ts.sample_id
        WHERE ap.das_acc_state_code = 4 AND b.rcm_longitudinal_accel_m_s_2 IS NOT NULL
          AND ap.das_accel_min_m_s_2 IS NOT NULL AND ap.das_accel_max_m_s_2 IS NOT NULL
          AND ap.das_accel_min_m_s_2 <= ap.das_accel_max_m_s_2
    ), classified AS (
        SELECT *, CASE WHEN accel < lower_limit - 0.2 THEN 'Below'
                       WHEN accel > upper_limit + 0.2 THEN 'Above'
                       ELSE 'Within margin' END AS category
        FROM paired
    )
    SELECT drive_id, COUNT(*) AS comparable_samples,
           SUM(CASE WHEN category = 'Below' THEN 1 ELSE 0 END) AS below_samples,
           SUM(CASE WHEN category = 'Above' THEN 1 ELSE 0 END) AS above_samples,
           SUM(CASE WHEN category = 'Within margin' THEN 1 ELSE 0 END) AS within_samples,
           ROUND(100.0 * SUM(CASE WHEN category <> 'Within margin' THEN 1 ELSE 0 END)
                 / COUNT(*), 2) AS outside_percent
    FROM classified GROUP BY drive_id ORDER BY outside_percent DESC, drive_id;


/* A4.2: Where are the largest observed changes in acceleration per second within each drive?
Techniques: CTEs, LAG, numerical differentiation, ROW_NUMBER
Purpose: Find brief motion changes that average acceleration can conceal.
Logic: Calculate acceleration difference divided by elapsed seconds for valid neighbouring samples, rank absolute jerk, and return the three largest per drive.
Interpretation: Differentiation amplifies measurement noise; inspect the local trace before interpreting a top-ranked value as physical discomfort.
*/
WITH previous_values AS (
        SELECT ts.drive_id, ts.sample_id, ts.time_epoch,
               b.rcm_longitudinal_accel_m_s_2 AS accel,
               LAG(b.rcm_longitudinal_accel_m_s_2) OVER w AS prev_accel,
               LAG(ts.time_epoch) OVER w AS prev_time
        FROM telemetry_sample ts
        LEFT JOIN brake_dynamics_telemetry b ON b.sample_id = ts.sample_id
        WINDOW w AS (PARTITION BY ts.drive_id ORDER BY ts.sample_id)
    ), jerk_values AS (
        SELECT *, (accel - prev_accel) / NULLIF(time_epoch - prev_time, 0) AS jerk
        FROM previous_values
        WHERE accel IS NOT NULL AND prev_accel IS NOT NULL
          AND time_epoch - prev_time > 0 AND time_epoch - prev_time <= 0.5
    ), ranked AS (
        SELECT *, ROW_NUMBER() OVER (
            PARTITION BY drive_id ORDER BY ABS(jerk) DESC, sample_id
        ) AS jerk_rank
        FROM jerk_values
    )
    SELECT drive_id, sample_id, time_epoch, ROUND(jerk, 3) AS jerk_m_s3, jerk_rank
    FROM ranked WHERE jerk_rank <= 3 ORDER BY drive_id, jerk_rank;


/* A4.3: Which drives have worse reported GPS accuracy than the equal-drive benchmark?
Techniques: CTEs, CROSS JOIN to a one-row benchmark, aggregate comparison
Purpose: Choose drives requiring more care in map-based analyses.
Logic: Compute mean reported accuracy during movement for each drive, average those drive means equally, and CROSS JOIN that single benchmark to every drive.
Interpretation: A larger reported accuracy radius means lower reported precision; the benchmark is descriptive, not a pass/fail standard.
Dashboard idea: Bar chart of mean reported GPS accuracy by drive with a benchmark reference line.
*/
WITH per_drive AS (
        SELECT ts.drive_id, COUNT(*) AS moving_samples, AVG(v.gps_accuracy_m) AS mean_accuracy_m
        FROM telemetry_sample ts
        INNER JOIN vehicle_telemetry v ON v.sample_id = ts.sample_id
        WHERE v.veh_speed_kph > 5 AND v.gps_accuracy_m > 0
        GROUP BY ts.drive_id
    ), benchmark AS (
        SELECT AVG(mean_accuracy_m) AS benchmark_m FROM per_drive
    )
    SELECT p.drive_id, p.moving_samples, ROUND(p.mean_accuracy_m, 3) AS mean_accuracy_m,
           ROUND(b.benchmark_m, 3) AS equal_drive_benchmark_m,
           ROUND(p.mean_accuracy_m - b.benchmark_m, 3) AS difference_m,
           CASE WHEN p.mean_accuracy_m > b.benchmark_m THEN 'Above benchmark'
                ELSE 'At or below benchmark' END AS comparison
    FROM per_drive p CROSS JOIN benchmark b
    ORDER BY p.mean_accuracy_m DESC, p.drive_id;


/* A4.4: How many sustained stopped spells occur in each drive?
Techniques: CTEs, LAG, cumulative SUM, gaps-and-islands, LEFT JOIN
Purpose: Describe stop-and-go operation as spells rather than millions of speed readings.
Logic: Classify nonnegative speed at or below 1 kph as stopped; break groups on state changes, missing speeds or timestamp gaps. Count observed stopped spans of at least two seconds.
Interpretation: The 1-kph and two-second rules are operational definitions. A stop at a file boundary may be truncated; this does not identify the cause of a stop.
*/
WITH states AS (
        SELECT ts.drive_id, ts.sample_id, ts.time_epoch,
               CASE WHEN v.veh_speed_kph >= 0 AND v.veh_speed_kph <= 1 THEN 1
                    WHEN v.veh_speed_kph > 1 THEN 0 ELSE NULL END AS stopped
        FROM telemetry_sample ts
        LEFT JOIN vehicle_telemetry v ON v.sample_id = ts.sample_id
    ), previous_values AS (
        SELECT *, LAG(stopped) OVER w AS prev_stopped, LAG(time_epoch) OVER w AS prev_time
        FROM states WINDOW w AS (PARTITION BY drive_id ORDER BY sample_id)
    ), marked AS (
        SELECT *, CASE WHEN stopped IS NULL OR prev_stopped IS NULL
                           OR stopped <> prev_stopped OR time_epoch IS NULL OR prev_time IS NULL
                           OR time_epoch - prev_time <= 0 OR time_epoch - prev_time > 0.5
                      THEN 1 ELSE 0 END AS new_group
        FROM previous_values
    ), grouped AS (
        SELECT *, SUM(new_group) OVER (
            PARTITION BY drive_id ORDER BY sample_id
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS spell_id FROM marked
    ), spells AS (
        SELECT drive_id, spell_id, MAX(time_epoch) - MIN(time_epoch) AS observed_seconds
        FROM grouped WHERE stopped = 1 AND time_epoch IS NOT NULL
        GROUP BY drive_id, spell_id
        HAVING MAX(time_epoch) - MIN(time_epoch) >= 2
    ), totals AS (
        SELECT drive_id, COUNT(*) AS stopped_spells, AVG(observed_seconds) AS mean_seconds,
               MAX(observed_seconds) AS longest_seconds FROM spells GROUP BY drive_id
    )
    SELECT d.drive_id, d.route, COALESCE(t.stopped_spells, 0) AS stopped_spells,
           ROUND(t.mean_seconds, 2) AS mean_observed_seconds,
           ROUND(t.longest_seconds, 2) AS longest_observed_seconds
    FROM drive d LEFT JOIN totals t ON t.drive_id = d.drive_id
    ORDER BY stopped_spells DESC, d.drive_id;


/* A4.5: Which approximate GPS cells were observed in every recorded drive on a route?
Techniques: SELECT DISTINCT, CTEs, double NOT EXISTS (relational division)
Purpose: Identify shared spatial coverage when comparing repeated-route drives.
Logic: Build distinct route/drive/grid-cell visits from GPS readings with reported accuracy at most 10 metres. Keep a candidate cell only if no drive on that route lacks a visit.
Interpretation: Grid cells are 0.001 degrees, not exact road segments or equal-area squares. Missing/poor GPS can remove a cell even if a vehicle physically visited it.
*/
WITH route_drives AS (
        SELECT DISTINCT route, drive_id FROM drive WHERE route IS NOT NULL
    ), visits AS (
        SELECT DISTINCT d.route, ts.drive_id,
               FLOOR(v.gps_latitude_deg * 1000) AS lat_cell,
               FLOOR(v.gps_longitude_deg * 1000) AS lon_cell
        FROM drive d
        INNER JOIN telemetry_sample ts ON ts.drive_id = d.drive_id
        INNER JOIN vehicle_telemetry v ON v.sample_id = ts.sample_id
        WHERE d.route IS NOT NULL AND v.gps_accuracy_m > 0 AND v.gps_accuracy_m <= 10
          AND v.gps_latitude_deg BETWEEN -90 AND 90 AND v.gps_longitude_deg BETWEEN -180 AND 180
    ), candidates AS (
        SELECT DISTINCT route, lat_cell, lon_cell FROM visits
    )
    SELECT c.route, c.lat_cell / 1000.0 AS cell_latitude_low,
           c.lon_cell / 1000.0 AS cell_longitude_low,
           (SELECT COUNT(*) FROM route_drives rd WHERE rd.route = c.route) AS route_drive_count
    FROM candidates c
    WHERE (SELECT COUNT(*) FROM route_drives rd WHERE rd.route = c.route) >= 2
      AND NOT EXISTS (
          SELECT 1 FROM route_drives rd
          WHERE rd.route = c.route AND NOT EXISTS (
              SELECT 1 FROM visits v
              WHERE v.route = c.route AND v.drive_id = rd.drive_id
                AND v.lat_cell = c.lat_cell AND v.lon_cell = c.lon_cell
          )
      )
    ORDER BY c.route, c.lat_cell, c.lon_cell;


/* A4.EXTRA: How does the displayed range decrease compare with the recorded trip distance?
Techniques: FIRST_VALUE, LAST_VALUE with explicit full frame, SELECT DISTINCT, LEFT JOIN
Purpose: Explore variation in the vehicle range estimate over recorded trips.
Logic: Get the first and last valid displayed range using a full-drive window, reduce repeated endpoint rows with DISTINCT, and compare the range drop with the summary distance.
Interpretation: Displayed range is an estimate, not measured energy consumption. The valid-reading interval may not cover the entire drive distance; use the reported span to check coverage.
*/
WITH endpoints AS (
        SELECT ts.drive_id,
               FIRST_VALUE(v.ui_range_mi) OVER w AS first_range_mi,
               LAST_VALUE(v.ui_range_mi) OVER w AS last_range_mi,
               FIRST_VALUE(ts.time_epoch) OVER w AS first_time,
               LAST_VALUE(ts.time_epoch) OVER w AS last_time
        FROM telemetry_sample ts
        INNER JOIN vehicle_telemetry v ON v.sample_id = ts.sample_id
        WHERE v.ui_range_mi >= 0 AND ts.time_epoch IS NOT NULL
        WINDOW w AS (PARTITION BY ts.drive_id ORDER BY ts.sample_id
                     ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING)
    ), one_per_drive AS (
        SELECT DISTINCT drive_id, first_range_mi, last_range_mi, first_time, last_time
        FROM endpoints
    )
    SELECT d.drive_id, d.distance_miles, p.first_range_mi, p.last_range_mi,
           ROUND(p.first_range_mi - p.last_range_mi, 2) AS displayed_range_drop_mi,
           ROUND((p.first_range_mi - p.last_range_mi) / NULLIF(d.distance_miles, 0), 3)
               AS range_drop_per_recorded_mile,
           ROUND((p.last_time - p.first_time) / 60.0, 2) AS valid_range_span_minutes
    FROM drive d LEFT JOIN one_per_drive p ON p.drive_id = d.drive_id
    ORDER BY range_drop_per_recorded_mile DESC, d.drive_id;


