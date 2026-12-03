use tesla_autopilot;
/* A2.1: How much does recorded battery state of charge change from the first to last valid sample of each drive?
Techniques: CTEs, ROW_NUMBER in two directions, conditional aggregation, LEFT JOIN
Purpose: Measure within-trip battery change rather than the distribution of battery levels.
Logic: Find the first and last valid SOC observations per drive. LEFT JOIN the summaries to every drive, retaining drives with no usable readings.
Interpretation: SOC change is in percentage points, not kWh. Negative drop means the reported SOC increased.
Dashboard idea: Bar chart of SOC drop by drive, with observed trip duration in the tooltip.
*/
WITH ordered_soc AS (
        SELECT ts.drive_id, ts.time_epoch, b.bms_soc_avg_per AS soc,
               ROW_NUMBER() OVER (PARTITION BY ts.drive_id ORDER BY ts.sample_id) AS first_row,
               ROW_NUMBER() OVER (PARTITION BY ts.drive_id ORDER BY ts.sample_id DESC) AS last_row
        FROM telemetry_sample ts
        INNER JOIN battery_telemetry b ON b.sample_id = ts.sample_id
        WHERE b.bms_soc_avg_per BETWEEN 0 AND 100 AND ts.time_epoch IS NOT NULL
    ), endpoints AS (
        SELECT drive_id, COUNT(*) AS valid_samples,
               MAX(CASE WHEN first_row = 1 THEN soc END) AS first_soc,
               MAX(CASE WHEN last_row = 1 THEN soc END) AS last_soc,
               MAX(CASE WHEN last_row = 1 THEN time_epoch END)
                 - MAX(CASE WHEN first_row = 1 THEN time_epoch END) AS span_seconds
        FROM ordered_soc GROUP BY drive_id
    )
    SELECT d.drive_id, d.route, COALESCE(e.valid_samples, 0) AS valid_samples,
           e.first_soc, e.last_soc,
           ROUND(e.first_soc - e.last_soc, 2) AS soc_drop_percentage_points,
           ROUND(e.span_seconds / 60.0, 2) AS observed_minutes
    FROM drive d LEFT JOIN endpoints e ON e.drive_id = d.drive_id
    ORDER BY soc_drop_percentage_points DESC, d.drive_id;


/* A2.2: How large is the reported max-minus-min SOC spread in each drive?
Techniques: CTEs, CUME_DIST, empirical percentile, conditional aggregation
Purpose: Summarize variation in the battery SOC estimates without allowing a single maximum to dominate the result.
Logic: Calculate the spread for valid min/max pairs, calculate the cumulative distribution within a drive, and select the smallest spread whose cumulative share reaches 95 percent.
Interpretation: This is the spread of reported SOC estimates. It does not by itself diagnose battery health.
Dashboard idea: Grouped bar chart of mean and 95th-percentile SOC spread by drive.
*/
WITH spreads AS (
        SELECT ts.drive_id,
               b.bms_soc_max_per - b.bms_soc_min_per AS spread_pp
        FROM telemetry_sample ts
        INNER JOIN battery_telemetry b ON b.sample_id = ts.sample_id
        WHERE b.bms_soc_min_per BETWEEN 0 AND 100
          AND b.bms_soc_max_per BETWEEN 0 AND 100
          AND b.bms_soc_max_per >= b.bms_soc_min_per
    ), distribution AS (
        SELECT *, CUME_DIST() OVER (
            PARTITION BY drive_id ORDER BY spread_pp
        ) AS cumulative_share
        FROM spreads
    )
    SELECT drive_id, COUNT(*) AS valid_samples,
           ROUND(AVG(spread_pp), 3) AS mean_spread_pp,
           ROUND(MIN(CASE WHEN cumulative_share >= 0.95 THEN spread_pp END), 3)
               AS percentile_95_spread_pp,
           ROUND(MAX(spread_pp), 3) AS maximum_spread_pp
    FROM distribution GROUP BY drive_id
    ORDER BY percentile_95_spread_pp DESC, drive_id;


/* A2.3: How closely do front and rear inverter torques track their commands across speed bands?
Techniques: UNION ALL, CTEs, INNER JOIN, aggregate error measures
Purpose: Compare command tracking in the two powertrain channels.
Logic: Convert front and rear command/actual pairs into one long table, join speeds, and calculate signed error, mean absolute error and root mean square error.
Interpretation: Reported readings may include transient behaviour and logging delay. Errors do not independently establish a mechanical fault.
*/
WITH torques AS (
        SELECT sample_id, 'Front' AS axle,
               dif_torque_command_nm AS command_nm, dif_torque_actual_nm AS actual_nm
        FROM powertrain_telemetry
        UNION ALL
        SELECT sample_id, 'Rear', dir_torque_command_nm, dir_torque_actual_nm
        FROM powertrain_telemetry
    ), errors AS (
        SELECT t.axle,
               CASE WHEN v.veh_speed_kph < 30 THEN '00-30 kph'
                    WHEN v.veh_speed_kph < 60 THEN '30-60 kph' ELSE '60+ kph' END AS speed_band,
               t.actual_nm - t.command_nm AS error_nm
        FROM torques t INNER JOIN vehicle_telemetry v ON v.sample_id = t.sample_id
        WHERE t.command_nm IS NOT NULL AND t.actual_nm IS NOT NULL AND v.veh_speed_kph >= 0
    )
    SELECT axle, speed_band, COUNT(*) AS paired_samples,
           ROUND(AVG(error_nm), 2) AS signed_mean_error_nm,
           ROUND(AVG(ABS(error_nm)), 2) AS mean_absolute_error_nm,
           ROUND(SQRT(AVG(error_nm * error_nm)), 2) AS rmse_nm
    FROM errors GROUP BY axle, speed_band
    ORDER BY axle, speed_band;


/* A2.4: Which drive/SOC groups have a lower mean pack voltage than other drives in the same SOC band?
Techniques: CTE, correlated scalar subqueries, EXISTS
Purpose: Compare pack voltage at broadly similar charge levels rather than compare unlike SOC conditions.
Logic: Compute each drive mean within a 10-percentage-point SOC band, then compare it with the equally weighted mean of other drives in that band.
Interpretation: Current draw, temperature and battery history are not controlled here. Below-peer voltage is a comparison, not a fault classification.
*/
WITH drive_voltage AS (
        SELECT ts.drive_id, FLOOR(b.bms_soc_avg_per / 10) * 10 AS soc_band_low,
               COUNT(*) AS samples, AVG(b.bms_pack_voltage_v) AS mean_voltage
        FROM telemetry_sample ts
        INNER JOIN battery_telemetry b ON b.sample_id = ts.sample_id
        WHERE b.bms_soc_avg_per >= 0 AND b.bms_soc_avg_per < 100
          AND b.bms_pack_voltage_v > 0
        GROUP BY ts.drive_id, soc_band_low
    )
    SELECT v.drive_id, v.soc_band_low, v.samples,
           ROUND(v.mean_voltage, 2) AS mean_voltage_v,
           ROUND((SELECT AVG(p.mean_voltage) FROM drive_voltage p
                  WHERE p.soc_band_low = v.soc_band_low AND p.drive_id <> v.drive_id), 2)
               AS other_drives_mean_voltage_v
    FROM drive_voltage v
    WHERE EXISTS (SELECT 1 FROM drive_voltage p
                  WHERE p.soc_band_low = v.soc_band_low AND p.drive_id <> v.drive_id)
      AND v.mean_voltage < (SELECT AVG(p.mean_voltage) FROM drive_voltage p
                            WHERE p.soc_band_low = v.soc_band_low AND p.drive_id <> v.drive_id)
    ORDER BY v.soc_band_low, v.mean_voltage, v.drive_id;


/* A2.5: How does accumulated discharge-counter increase build up through each drive?
Techniques: CTEs, LAG, minute aggregation, running SUM OVER
Purpose: Locate portions of a drive where the discharge counter increases most.
Logic: Subtract consecutive cumulative discharge readings, retain nonnegative steps with gaps no greater than 0.5 seconds, group by elapsed minute and accumulate accepted increments.
Interpretation: A first sample has no preceding increment and is counted as excluded. Negative counter steps are excluded, not treated as energy recovery. Inspect unusually large positive steps before interpreting energy totals.
*/
WITH steps AS (
        SELECT ts.drive_id, ts.sample_id, ts.time_epoch,
               MIN(ts.time_epoch) OVER (PARTITION BY ts.drive_id) AS start_time,
               b.bms_total_discharge_kwh_k_wh
                 - LAG(b.bms_total_discharge_kwh_k_wh) OVER w AS delta_kwh,
               ts.time_epoch - LAG(ts.time_epoch) OVER w AS dt
        FROM telemetry_sample ts
        LEFT JOIN battery_telemetry b ON b.sample_id = ts.sample_id
        WINDOW w AS (PARTITION BY ts.drive_id ORDER BY ts.sample_id)
    ), minutes AS (
        SELECT drive_id, FLOOR((time_epoch - start_time) / 60) AS minute_number,
               SUM(CASE WHEN dt > 0 AND dt <= 0.5 AND delta_kwh >= 0
                        THEN delta_kwh ELSE 0 END) AS accepted_kwh,
               SUM(CASE WHEN dt > 0 AND dt <= 0.5 AND delta_kwh >= 0
                        THEN 0 ELSE 1 END) AS excluded_steps,
               MAX(CASE WHEN dt > 0 AND dt <= 0.5 AND delta_kwh >= 0 THEN delta_kwh END)
                   AS largest_accepted_step_kwh
        FROM steps WHERE time_epoch IS NOT NULL
        GROUP BY drive_id, minute_number
    )
    SELECT drive_id, minute_number, ROUND(accepted_kwh, 4) AS minute_discharge_kwh,
           ROUND(SUM(accepted_kwh) OVER (
               PARTITION BY drive_id ORDER BY minute_number
               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
           ), 4) AS cumulative_accepted_discharge_kwh,
           excluded_steps, largest_accepted_step_kwh
    FROM minutes ORDER BY drive_id, minute_number;


/* A2.EXTRA: Does a SOC index help retrieve low-charge voltage/current readings?
Techniques: EXPLAIN ANALYZE, B-tree index experiment, range filter
Purpose: Measure whether a dashboard-style SOC range filter benefits from an index.
Logic: Run the same query plan before and after adding the optional index. Compare rows examined, access path and measured time; repeat runs under comparable conditions.
Interpretation: The CREATE INDEX is commented out for rerun safety. Enable it between the two plans for the actual experiment. Do not claim a speedup without measuring it; adding an index may not improve this query.
*/
SHOW INDEX FROM battery_telemetry;

    EXPLAIN ANALYZE
    SELECT sample_id, bms_soc_avg_per, bms_pack_voltage_v, bms_pack_current_a
    FROM battery_telemetry
    WHERE bms_soc_avg_per >= 20 AND bms_soc_avg_per < 25;

    -- Run this once only if no equivalent leading-column index already exists:
    -- CREATE INDEX idx_final_battery_soc ON battery_telemetry (bms_soc_avg_per);

    EXPLAIN ANALYZE
    SELECT sample_id, bms_soc_avg_per, bms_pack_voltage_v, bms_pack_current_a
    FROM battery_telemetry
    WHERE bms_soc_avg_per >= 20 AND bms_soc_avg_per < 25;

