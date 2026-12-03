# Tesla Model 3 Autopilot On-Road Telemetry Analysis

**Course:** DATA 201 — Database Technologies for Data Intelligence Applications (Fall 2026)  
**Institution:** San José State University (Department of Applied Data Science)  
**Instructor:** Dr. Guannan Liu  
**Team (Group 10):** Rohit Luniya (`@rohitl30`) · Ayush Gajbhiye (`@Eirch-47`) · Adhya Borisa (`@AdhyaBorisa`) · Sri Renganathan Sridhar (`@SriRenganathan-S`)

---

## Problem Statement & Project Goal

**Problem Statement:**  
Tesla Model 3 driving records contain information about driving assistance, surrounding objects, vehicle motion, and battery operation. Looking at these signals separately makes it difficult to understand how the vehicle behaves across different drives and conditions. Our project connects and analyzes these records to identify patterns in Autopilot operation, compare sensor observations, and examine changes in vehicle control and battery use.

**Project Goal:**  
Use SQL and an interactive dashboard to examine how Tesla Model 3 driving-assistance behavior, sensor observations, vehicle motion, and battery operation vary across recorded drives and driving conditions.

> **Scope Note:** All SQL findings are observational and describe recorded telemetry patterns; they do not establish vehicle safety or causal effects.

---

## Dataset

- **Source:** [U.S. Department of Energy — LiveWire Tesla Model 3 Autopilot On-Road Data](https://www.google.com/search?q=https%3A%2F%2Flivewire.energy.gov%2Fds%2Fld-cav-functionality%2Ftesla-model3)
- **Scale:** 60 real-world drives · 1,315,753 telemetry samples · 142 documented signals (~145 integrated columns)
- **Raw Data Policy:** Full raw CSV files exceed GitHub's file size limit and are not stored in this repository. Download them directly from the DOE LiveWire link above before running the loading scripts.

---

## Database Schema (3NF MySQL)

The `tesla_autopilot` database normalizes the raw flat telemetry into **15 relational tables** and **2 analytical views** (see `erd/final_schema.jpg`):

- **Core Identity & Time:** `drive` (60 rows), `telemetry_sample` (1,315,753 rows)
- **Vehicle & Powertrain:** `vehicle_telemetry`, `powertrain_telemetry`, `brake_dynamics_telemetry`, `battery_telemetry`
- **Autopilot & Driving Context:** `autopilot_telemetry`, `road_context`, `traffic_telemetry`, `environment_telemetry`
- **External Sensor Observations:** `radar_observation` (2,995,321 rows), `lidar_observation` (3,709,250 rows)
- **Reference Metadata:** `signal_definition`, `signal_value_code`, `column_mapping`
- **Analytical Views:** `v_final_lane_response`, `v_final_sensor_distance_pairs`

---

## Repository Structure

```text
Tesla-Model-3-Autopilot-On-road-Data/
├── README.md                           # Project documentation and setup instructions
├── .gitignore                          # Excludes local env files, caches, and large CSVs
├── sql/
│   ├── schema.sql                      # 15-table 3NF DDL with PK/FK constraints
│   ├── load.sql                        # Data loading script and integrity/orphan checks
│   ├── indexes.sql                     # Support indexes + EXPLAIN ANALYZE benchmark
│   ├── DATA201_Basic_Queries.sql       # 8 final basic SQL queries (2 per member)
│   └── DATA201_Advanced_Queries.sql    # 24 final advanced SQL queries + 2 views
├── dashboard/                          # Live Flask + Plotly + PyMySQL web application
│   ├── app.py
│   ├── db.py
│   ├── requirements.txt
│   └── templates/
├── erd/
│   ├── final_schema.jpg                # MySQL Workbench Reverse Engineer diagram
│   └── Relational_Schema_Final.md      # Table, PK/FK, and normalization documentation
├── docs/                               # Final presentation slides and result snapshots
└── midterm/                            # Archived midterm queries, diagrams, and demo
```

---

## SQL Query Portfolio

- **Basic Queries (`sql/DATA201_Basic_Queries.sql`):** 8 queries (2 per member) covering filtering, joins, and aggregations.
- **Advanced Queries (`sql/DATA201_Advanced_Queries.sql`):** 24 queries (6 per member) organized into four domains:
  1. **Lane Perception & Driver Response (`A1.1–A1.5`, `A1.EXTRA`):** Autosteer-restriction spells (gaps-and-islands), curvature-quartile steering demand, lane-change abort braking (`EXISTS`), speed-band lane view (`CREATE VIEW`), repeated-route lane-width comparison (self-join), and branch-distance bins (recursive CTE + `RIGHT JOIN`).
  2. **Battery & Powertrain (`A2.1–A2.5`, `A2.EXTRA`):** Within-trip SOC drop, 95th-percentile SOC spread (`CUME_DIST`), front vs. rear inverter torque error (`UNION ALL`), peer-band pack voltage comparison (correlated subquery), minute-by-minute cumulative discharge, and SOC range index experiment (`EXPLAIN ANALYZE`).
  3. **Sensor Observations (`A3.1–A3.5`, `A3.EXTRA`):** Nearest forward LiDAR lane (`ROW_NUMBER`), external radar vs. LiDAR distance disagreement (`CREATE VIEW`), Tesla vs. external radar availability (full outer join emulation), forward slot spacing (self-join), simultaneous front/rear proximity (`EXISTS`), and top-3 widest lateral scenes.
  4. **Motion, Control Limits & GPS (`A4.1–A4.5`, `A4.EXTRA`):** ACC envelope adherence, top-3 longitudinal jerk (`LAG` + `ROW_NUMBER`), GPS accuracy vs. equal-drive benchmark (`CROSS JOIN`), sustained stopped spells (gaps-and-islands), shared route GPS cells (relational division via double `NOT EXISTS`), and displayed range drop (`FIRST_VALUE`/`LAST_VALUE`).

---

## Setup & How to Run

### Prerequisites
- **MySQL 8.0.18+** (required for window functions, CTEs, and `EXPLAIN ANALYZE`)
- **Python 3.10+**

### 1. Create and Populate the MySQL Database
1. Download the raw drive CSVs from [DOE LiveWire](https://www.google.com/search?q=https%3A%2F%2Flivewire.energy.gov%2Fds%2Fld-cav-functionality%2Ftesla-model3).
2. Open MySQL Workbench (or CLI) and run the schema and load scripts in order:
   ```sql
   SOURCE sql/schema.sql;
   SOURCE sql/load.sql;
   ```
3. Verify row counts and zero orphan foreign keys using the validation block at the end of `sql/load.sql`.

### 2. Run the SQL Portfolio & Indexing Experiment
Execute the query files in MySQL Workbench (run query blocks one at a time; run each `CREATE OR REPLACE VIEW` before its following `SELECT`):
1. `sql/DATA201_Basic_Queries.sql`
2. `sql/DATA201_Advanced_Queries.sql`
3. `sql/indexes.sql` (compares `EXPLAIN ANALYZE` plans before and after adding the B-tree index on `battery_telemetry.bms_soc_avg_per`)

### 3. Run the Interactive Flask / Plotly Dashboard
```bash
cd dashboard
python -m venv venv
source venv/bin/activate        # On Windows: venv\Scripts\activate
pip install -r requirements.txt
```

Set your local MySQL connection credentials (via environment variables or `dashboard/db.py`), then start the app:
```bash
python app.py
```
Open `http://127.0.0.1:5000/` in your browser to explore all 8 SQL-backed interactive visualizations (2 per member).
