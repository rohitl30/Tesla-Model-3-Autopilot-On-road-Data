# Tesla Model 3 Autopilot On-Road Data

## DATA 201 Final Group Project

This project analyzes real-world Tesla Model 3 Autopilot on-road telemetry from the U.S. Department of Energy LiveWire dataset. The work combines data integration, relational database design, MySQL querying, and an interactive Flask + Plotly dashboard.

The analysis is descriptive. The results show patterns in the recorded drives, but they do not establish vehicle safety ratings, software defects, or causal relationships.

## Project scope

The project studies four areas of vehicle and Autopilot behavior:

1. **Lane & Autosteer** - restriction spells, lane-view range, speed bands, and branch-distance context.
2. **Battery & Torque** - state-of-charge change and front/rear inverter torque tracking.
3. **Radar & LiDAR** - radar-source coverage and nearby same-lane LiDAR observations.
4. **Motion & ACC** - acceleration relative to recorded ACC limits and high jerk observations.

## Dataset and database

The source package contains 60 recorded drives and approximately 1.32 million telemetry samples. The normalized MySQL database contains 15 logical tables covering drive identity, telemetry timing, vehicle motion, powertrain, battery, braking, Autopilot, road context, traffic, environment, radar, LiDAR, and reference metadata.

| Measure | Project value |
| --- | ---: |
| Recorded drives | 60 |
| Telemetry samples | 1,315,753 |
| Radar observations | 2,995,321 |
| LiDAR observations | 3,709,250 |
| Documented signals | 142 |
| Relational tables | 15 |

The database uses primary keys, foreign keys, lookup tables, and normalized subject areas to keep the source data traceable and SQL-ready.

## SQL analysis

The repository includes:

- `MID_Queries_Basic.sql` - 10 foundational queries covering dataset summaries, Autopilot states, speed, road class, weather, missing values, and emergency braking.
- `MID_ADVANCE_QUERIES.sql` - 11 midterm analysis queries covering road class, weather, speed control, following distance, traffic, braking, lane changes, and drive-level comparisons.
- `DATA201_Advanced_Queries.sql` - the final advanced portfolio, grouped across the four team sections. It uses CTEs, recursive CTEs, window functions, `LAG`, `ROW_NUMBER`, correlated subqueries, `EXISTS`, `LEFT JOIN`, `UNION ALL`, conditional aggregation, numerical differentiation, views, and an indexing experiment.
- `Tesla_Dashboard_final.zip` - the final Flask dashboard package with `queries.json`, the SQL portfolio, database connection code, and the front-end visualization files.

The final dashboard presents two SQL-backed visualizations per section, for eight interactive visuals in total.

## Dashboard

The final dashboard is called **DriveLab**. It connects to MySQL and runs the SQL in `queries.json` through Flask API routes. Plotly renders the result sets in the browser.

### Dashboard sections

| Section | Visuals | Main question |
| --- | --- | --- |
| Lane & Autosteer | Restriction spells; lane perception by speed | How do restriction periods and lane-view range vary across drives and speeds? |
| Battery & Torque | Battery charge across a drive; torque command tracking | How does battery state change, and how closely do torque readings follow commands? |
| Radar & LiDAR | Radar observation coverage; nearby LiDAR observations | When do sensor sources report observations, and which drives show close same-lane objects? |
| Motion & ACC | Acceleration within ACC limits; peak changes in acceleration | How often does measured acceleration fall outside the recorded envelope, and where are the largest changes? |

The dashboard also provides:

- MySQL connection status and query timestamps
- Drive, ranking, speed-band, and section filters
- Reload controls and CSV export for each query
- Expandable SQL and method panels
- Result-row summaries and short interpretation text

## Selected findings

The final SQL and dashboard materials report the following descriptive findings:

- The longest observed Autosteer restriction spell occurs in `test02` at about 1,563.9 seconds.
- At 60+ kph, mean lane-view range is 43.65 m without restriction and 36.67 m with restriction.
- `test11` shows the largest reported endpoint state-of-charge drop at 16.5 percentage points.
- Rear torque tracking error in the 00-30 kph band has a mean absolute error of about 4.63 Nm.
- Tesla and external radar both report usable observations for 694,565 samples, or about 72.1% of eligible samples.
- `test51` has 8,283 qualifying LiDAR samples with nearby same-lane objects ahead and behind.
- `test16` has the highest reported share outside the ACC envelope at 17.77% of comparable samples.
- `test45` contains the largest reported absolute jerk value at about 88.27 m/s³.

These values describe the recorded sample and should be interpreted with the query definitions, denominators, and measurement limitations shown in the presentation and SQL comments.

## Repository structure

```text
Tesla-Model-3-Autopilot-On-road-Data/
├── README.md
├── Initial ER.png
├── Initial EER.png
├── final_schema.png
├── Raw_data/
│   ├── Tesla-model3/
│   ├── tesla-model3.signaldescription.csv
│   └── tesla-model3.test00.csv ... tesla-model3.test07.csv
├── MID_Queries_Basic.sql
├── MID_ADVANCE_QUERIES.sql
├── DATA201_Advanced_Queries.sql
├── Queries_Ayush_gajbhiye.sql
├── SQL_QUERIES_ADHYA/
├── SQL_Queries_Sri_Renganathan_Sridhar/
├── Rohit_sql/
├── Ayush_Gajbhiye_SQL/
└── Dashboard_Sri_Renganathan/
    └── Tesla_Dashboard_final/
        ├── app.py
        ├── queries.json
        ├── requirements.txt
        ├── sql/
        ├── static/
        └── templates/
```

## Run the final dashboard locally

### Prerequisites

- Python 3.10 or newer
- MySQL 8.0 or newer
- A MySQL database named `tesla_autopilot` loaded with the project tables
- The view in `sql/setup_view.sql` created before running the related dashboard query

### Windows PowerShell

```powershell
cd Dashboard_Sri_Renganathan\Tesla_Dashboard_final
py -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r requirements.txt
Copy-Item .env.example .env
```

Edit `.env` with the local MySQL credentials:

```text
DB_HOST=127.0.0.1
DB_PORT=3306
DB_USER=root
DB_PASSWORD=your_mysql_password
DB_NAME=tesla_autopilot
```

Then run:

```powershell
python app.py
```

Open `http://127.0.0.1:5000` in a browser.

### macOS or Linux

```bash
cd Dashboard_Sri_Renganathan/Tesla_Dashboard_final
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
cp .env.example .env
python app.py
```

The virtual environment keeps the dashboard packages installed for this project. After it is created, activate it and run the dashboard again without reinstalling the requirements each time. Reinstall only when `requirements.txt` changes or the environment is deleted.

## Source and acknowledgements

Dataset: U.S. Department of Energy LiveWire, Tesla Model 3 Autopilot on-road data, `ld-cav-functionality/tesla-model3`.

Course: DATA 201 - Database Technologies for Data Analytics, San Jose State University.

Team: Rohit Luniya, Ayush Shailesh Gajbhiye, Adhya Sunilkumar Borisa, and Sri Renganathan Sridhar.
