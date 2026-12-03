
use tesla_autopilot;
/* A3.1: Which lane contains the nearest recorded forward LiDAR object at each sample?
Techniques: CTEs, ROW_NUMBER, INNER JOIN, COUNT DISTINCT
Purpose: Characterize where the closest observed object ahead appears across lanes.
Logic: Rank usable forward observations within each sample by longitudinal distance, select the first row, and summarize its lane position.
Interpretation: Nearest means smallest positive longitudinal distance, not full 3D distance. Ties select the smaller observation ID.
Dashboard idea: Bar chart of the nearest-forward-object lane distribution.
*/
WITH ranked AS (
        SELECT l.sample_id, l.sensor_position, l.distance_x_m,
               ROW_NUMBER() OVER (
                   PARTITION BY l.sample_id ORDER BY l.distance_x_m, l.lidar_observation_id
               ) AS nearest_rank
        FROM lidar_observation l
        WHERE l.lidar_object_id > 0 AND l.distance_x_m > 0
    )
    SELECT r.sensor_position, COUNT(*) AS nearest_samples,
           COUNT(DISTINCT ts.drive_id) AS drives,
           ROUND(AVG(r.distance_x_m), 2) AS mean_nearest_forward_distance_m
    FROM ranked r INNER JOIN telemetry_sample ts ON ts.sample_id = r.sample_id
    WHERE r.nearest_rank = 1
    GROUP BY r.sensor_position
    ORDER BY nearest_samples DESC;


/* A3.2: How different are the external radar and LiDAR nearest same-lane distance readings?
Techniques: View with CTEs, preaggregation before INNER JOIN, error summary
Purpose: Examine cross-sensor distance disagreement without multiplying observations through a many-to-many join.
Logic: Reduce each source to one same-lane slot-1 distance per sample, match by sample ID, and summarize signed/absolute differences by drive.
Interpretation: The sources may select different targets and have timing differences. This is disagreement between recorded slots, not ground-truth sensor error.
Dashboard idea: Bar chart of mean absolute radar/LiDAR distance difference by drive.
*/
CREATE OR REPLACE VIEW v_final_sensor_distance_pairs AS
    WITH radar AS (
        SELECT sample_id, MIN(distance_x_m) AS radar_distance_m
        FROM radar_observation
        WHERE sensor_family = 'rad' AND sensor_position = 'same' AND slot = '1'
          AND track_id > 0 AND distance_x_m > 0
        GROUP BY sample_id
    ), lidar AS (
        SELECT sample_id, MIN(distance_x_m) AS lidar_distance_m
        FROM lidar_observation
        WHERE sensor_position = 'same' AND slot = '1'
          AND lidar_object_id > 0 AND distance_x_m > 0
        GROUP BY sample_id
    )
    SELECT r.sample_id, r.radar_distance_m, l.lidar_distance_m,
           r.radar_distance_m - l.lidar_distance_m AS difference_m
    FROM radar r INNER JOIN lidar l ON l.sample_id = r.sample_id;

    SELECT ts.drive_id, COUNT(*) AS paired_samples,
           ROUND(AVG(p.difference_m), 2) AS signed_mean_difference_m,
           ROUND(AVG(ABS(p.difference_m)), 2) AS mean_absolute_difference_m,
           ROUND(MAX(ABS(p.difference_m)), 2) AS maximum_absolute_difference_m
    FROM v_final_sensor_distance_pairs p
    INNER JOIN telemetry_sample ts ON ts.sample_id = p.sample_id
    GROUP BY ts.drive_id ORDER BY mean_absolute_difference_m DESC, ts.drive_id;


/* A3.3: When does only one radar system report a usable nearest same-lane observation?
Techniques: CTEs, LEFT JOIN, UNION ALL, anti-join; FULL OUTER JOIN emulation
Purpose: Compare availability of Tesla radar and the external radar while retaining records unique to either source.
Logic: Build unique sample sets per radar source. Use a LEFT JOIN plus unmatched rows from the other side to emulate a full outer join in MySQL.
Interpretation: The denominator contains samples with at least one usable source. Samples where neither source qualifies are outside this query. Unavailable observations do not automatically mean sensor failure.
*/
WITH tesla AS (
        SELECT DISTINCT sample_id FROM radar_observation
        WHERE sensor_family = 'tesla_rad' AND sensor_position = 'same' AND slot = '1'
          AND track_id > 0 AND long_distance_m > 0
    ), external_radar AS (
        SELECT DISTINCT sample_id FROM radar_observation
        WHERE sensor_family = 'rad' AND sensor_position = 'same' AND slot = '1'
          AND track_id > 0 AND distance_x_m > 0
    ), combined AS (
        SELECT t.sample_id,
               CASE WHEN e.sample_id IS NULL THEN 'Tesla only' ELSE 'Both' END AS availability
        FROM tesla t LEFT JOIN external_radar e ON e.sample_id = t.sample_id
        UNION ALL
        SELECT e.sample_id, 'External only'
        FROM external_radar e LEFT JOIN tesla t ON t.sample_id = e.sample_id
        WHERE t.sample_id IS NULL
    )
    SELECT c.availability, COUNT(*) AS samples,
           COUNT(DISTINCT ts.drive_id) AS drives
    FROM combined c INNER JOIN telemetry_sample ts ON ts.sample_id = c.sample_id
    GROUP BY c.availability ORDER BY samples DESC;


/* A3.4: What spacing is observed between the first and second forward same-lane LiDAR slots?
Techniques: CTE, self-join, conditional aggregation
Purpose: Examine the geometry of two vehicles ahead and identify cases where recorded slot ordering is reversed.
Logic: Aggregate each sample/slot once, self-join slots 1 and 2, and calculate second minus first longitudinal distance.
Interpretation: Slot ordering and longitudinal separation are reported observations, not verified physical vehicle lengths or bumper gaps.
*/
WITH slots AS (
        SELECT sample_id, slot, MIN(distance_x_m) AS x_m
        FROM lidar_observation
        WHERE sensor_position = 'same' AND slot IN ('1', '2')
          AND lidar_object_id > 0 AND distance_x_m > 0
        GROUP BY sample_id, slot
    ), pairs AS (
        SELECT a.sample_id, b.x_m - a.x_m AS spacing_m
        FROM slots a INNER JOIN slots b ON b.sample_id = a.sample_id
        WHERE a.slot = '1' AND b.slot = '2'
    )
    SELECT ts.drive_id, COUNT(*) AS paired_samples,
           ROUND(AVG(CASE WHEN p.spacing_m >= 0 THEN p.spacing_m END), 2)
               AS mean_nonnegative_spacing_m,
           SUM(CASE WHEN p.spacing_m < 0 THEN 1 ELSE 0 END) AS reversed_slot_samples
    FROM pairs p INNER JOIN telemetry_sample ts ON ts.sample_id = p.sample_id
    GROUP BY ts.drive_id ORDER BY paired_samples DESC, ts.drive_id;


/* A3.5: Which drives contain simultaneous nearby LiDAR observations ahead and behind in the same lane?
Techniques: CTE, SELECT DISTINCT, correlated EXISTS, LEFT JOIN
Purpose: Identify moments when the recorded vehicle is surrounded longitudinally in its own lane.
Logic: Select samples with a forward slot within 15 metres; EXISTS requires a rear slot within 15 metres in that same sample. LEFT JOIN retains drives with zero qualifying samples.
Interpretation: 15 metres is an exploratory distance filter, not a safety threshold. These are samples, not independent events.
*/
WITH surrounded AS (
        SELECT DISTINCT front.sample_id
        FROM lidar_observation front
        WHERE front.sensor_position = 'same' AND front.slot = '1'
          AND front.lidar_object_id > 0
          AND front.distance_x_m > 0 AND front.distance_x_m <= 15
          AND EXISTS (
              SELECT 1 FROM lidar_observation rear
              WHERE rear.sample_id = front.sample_id
                AND rear.sensor_position = 'same' AND rear.slot = '-1'
                AND rear.lidar_object_id > 0
                AND rear.distance_x_m < 0 AND rear.distance_x_m >= -15
          )
    ), counts AS (
        SELECT ts.drive_id, COUNT(*) AS qualifying_samples
        FROM surrounded s INNER JOIN telemetry_sample ts ON ts.sample_id = s.sample_id
        GROUP BY ts.drive_id
    )
    SELECT d.drive_id, d.route, COALESCE(c.qualifying_samples, 0) AS qualifying_samples
    FROM drive d LEFT JOIN counts c ON c.drive_id = d.drive_id
    ORDER BY qualifying_samples DESC, d.drive_id;


/* A3.EXTRA: Which three samples in each drive have the widest lateral spread of forward LiDAR observations?
Techniques: CTEs, COUNT DISTINCT, ROW_NUMBER for top-N per group
Purpose: Find representative scenes with a broad observed spread of surrounding objects for dashboard inspection.
Logic: Calculate max-minus-min lateral coordinate where at least two distinct forward object IDs exist. Rank scenes within each drive and keep three.
Interpretation: The lateral span is the spread of observed targets, not the road width. Adjacent samples can represent the same scene.
*/
WITH scenes AS (
        SELECT sample_id, COUNT(DISTINCT lidar_object_id) AS distinct_objects,
               MAX(distance_y_m) - MIN(distance_y_m) AS lateral_span_m
        FROM lidar_observation
        WHERE lidar_object_id > 0 AND distance_x_m > 0 AND distance_y_m IS NOT NULL
        GROUP BY sample_id HAVING COUNT(DISTINCT lidar_object_id) >= 2
    ), ranked AS (
        SELECT ts.drive_id, ts.sample_id, ts.time_epoch, s.distinct_objects, s.lateral_span_m,
               ROW_NUMBER() OVER (
                   PARTITION BY ts.drive_id ORDER BY s.lateral_span_m DESC, ts.sample_id
               ) AS scene_rank
        FROM scenes s INNER JOIN telemetry_sample ts ON ts.sample_id = s.sample_id
    )
    SELECT * FROM ranked WHERE scene_rank <= 3
    ORDER BY drive_id, scene_rank;
