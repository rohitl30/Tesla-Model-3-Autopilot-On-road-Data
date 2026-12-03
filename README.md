Tesla Model 3 Autopilot On-Road Telemetry Analysis & DriveLab Dashboard

Course: DATA 201 – Database Technologies for Data Analytics (San José State University)

Instructor: Guannan Liu

Team (Group 10): Rohit Luniya · Ayush Shailesh Gajbhiye · Adhya Sunilkumar Borisa · Sri Renganathan Sridhar

📌 Project Overview

This repository houses an end-to-end relational database engineering, SQL analytics, and interactive web visualization pipeline built on real-world Tesla Model 3 Autopilot on-road telemetry sourced from the U.S. Department of Energy (LiveWire).

Moving beyond flat-file exploration, we integrated 60 real-world test drives comprising 1,315,753 high-frequency telemetry samples, 2,995,321 radar detections, and 3,709,250 LiDAR observations across 142 documented signals into a normalized 15-table Third Normal Form (3NF) MySQL database. The repository includes our ER/EER conceptual models, DDL/validation scripts, a 34-query SQL portfolio (10 basic + 24 advanced queries), and DriveLab, a live Flask + Plotly web application querying MySQL in real time.

Analytical Disclaimer: All telemetry findings in this repository are strictly observational and descriptive of the recorded test drives. They do not establish vehicle safety ratings or causal hardware/software effects.

📊 Dataset & Database Architecture

Scale at a Glance

Metric

Value

Notes

Recorded Drives (drive)

60

Real-world routes with planned ACC gap settings

Telemetry Samples (telemetry_sample)

1,315,753

Zero duplicate sample IDs; zero dropped source rows

Radar Observations (radar_observation)

2,995,321

Disjoint/total specialization (tesla_rad & external rad)

LiDAR Observations (lidar_observation)

3,709,250

Multi-lane forward & rear object tracking slots

Documented Signals (signal_definition)

142

Mapped across ~145 integrated source columns

Relational Tables & Views

15 Tables + 2 Views

Enforced with 15 Primary Keys & 12 Foreign Keys

3NF Relational Schema Breakdown

Core Identity & Timeline: drive, telemetry_sample

Vehicle, Motion & Powertrain: vehicle_telemetry, powertrain_telemetry, brake_dynamics_telemetry, battery_telemetry

Autopilot & Driving Context: autopilot_telemetry, road_context, traffic_telemetry, environment_telemetry

External Perception Sensors: radar_observation, lidar_observation

Metadata & Lookup Reference Tables: column_mapping, signal_definition, signal_value_code

Analytical SQL Views:

v_final_lane_response — Per-drive lane-view range and lateral acceleration aggregated by speed band and Autosteer restriction status.

v_final_sensor_distance_pairs — Sample-aligned external radar vs. LiDAR slot-1 same-lane longitudinal distance comparisons.

🖥️ DriveLab Interactive Dashboard (Tesla_Dashboard/)

We replaced our midterm static prototype with DriveLab, a full-stack Flask + Plotly analytics application connected directly to the live tesla_autopilot MySQL instance.

Key Application Features

Live MySQL Execution: Real-time query execution with live connection health monitoring, row count badges, and query timestamps.

4 Member Modules (8 Interactive SQL Visuals):

Member 01 — Lane & Autosteer (A1.1 & A1.4): Gaps-and-islands Autosteer restriction spell durations (test02 peak spell: 1,563.9 s) and drive-weighted lane-view range across speed bands (43.65 m unrestricted at 60+ kph).

Member 02 — Battery & Torque (A2.1 & A2.3): Endpoint-to-endpoint BMS State-of-Charge (SOC) drop per drive (test11 drop: 16.5 pp) and front vs. rear inverter torque tracking error across speed bands (Rear 00–30 kph MAE: 4.63 Nm).

Member 03 — Radar & LiDAR (A3.3 & A3.5): Full-outer-join emulation comparing Tesla vs. external radar coverage (72.1% overlap across 963,750 eligible samples) and longitudinal 15 m front-and-rear LiDAR bounding analysis (test51: 8,283 qualifying samples).

Member 04 — Motion & ACC (A4.1 & A4.2): Measured longitudinal acceleration compliance within commanded ACC min/max envelopes (test16: 17.77% outside envelope) and top-3 longitudinal jerk spikes per drive via numerical differentiation (test45 peak: 88.27 m/s³).

Interactive Controls & Transparency: Dynamic drive, route, speed-band, and rank filters, Presentation Mode (Present), and expandable SQL & Method drawers displaying exact underlying SQL queries and result tables.

🗂️ Repository Structure

Tesla-Model-3-Autopilot-On-road-Data/
├── README.md                                  # Project documentation & setup guide
├── diagrams/
│   ├── Initial ER.png                         # Conceptual Entity-Relationship diagram
│   └── Initial EER.png                        # Enhanced ER diagram with disjoint/total specialization
├── sql/
│   ├── MID_Queries_Basic.sql                  # 10 foundational exploratory queries (B1–B10)
│   ├── MID_ADVANCE_QUERIES.sql                # Midterm multi-table & subquery analysis (A1–A11)
│   └── FINAL_PORTFOLIO_QUERIES.sql            # 24 advanced queries (A1.1–A4.EXTRA), views & index tests
├── Tesla_Dashboard/                           # Live DriveLab Flask + Plotly web application
│   ├── app.py                                 # Flask backend, MySQL connector & API routes
│   ├── templates/                             # HTML frontend & interactive dashboard layout
│   ├── static/                                # Custom CSS, Tesla hero assets & JS visual logic
│   ├── requirements.txt                       # Python dependencies (Flask, mysql-connector-python, etc.)
│   └── .env.example                           # Environment variable template for MySQL credentials
└── docs/
    ├── Tesla_Model_3_Autopilot_Midterm.pptx   # Midterm presentation deck
    ├── Tesla_Model_3_Autopilot_Final.pptx     # Final presentation deck
    └── Team_Work_Distribution_Report.pdf      # 4-member equal contribution & audit breakdown


🚀 Quickstart: Running DriveLab Locally

1. Prerequisites

MySQL Server 8.0.18+ (required for window functions, recursive CTEs, and EXPLAIN ANALYZE)

Python 3.10+

Loaded tesla_autopilot database schema and CSV telemetry tables

2. Database Views & Optional Index Setup

Execute the view definitions in sql/FINAL_PORTFOLIO_QUERIES.sql so the dashboard can query them directly:

USE tesla_autopilot;
-- Run CREATE OR REPLACE VIEW v_final_lane_response ...
-- Run CREATE OR REPLACE VIEW v_final_sensor_distance_pairs ...


3. Configure & Launch the Flask App

# Navigate to the dashboard directory
cd Tesla_Dashboard

# Create and activate a virtual environment
python -m venv .venv
source .venv/bin/activate        # On Windows: .venv\Scripts\activate

# Install required packages
pip install -r requirements.txt

# Configure database credentials
cp .env.example .env
# Edit .env with your MYSQL_HOST, MYSQL_PORT, MYSQL_USER, MYSQL_PASSWORD, and MYSQL_DATABASE=tesla_autopilot

# Run the application
python app.py


Open http://127.0.0.1:5000 in your browser to explore the live DriveLab dashboard.

👥 Equal Team Contribution Summary (25% Each)

Team Member

GitHub Handle

Core Engineering & Schema Role

Advanced SQL Portfolio

DriveLab Dashboard Module

Final PPT Slides

Rohit Luniya

@rohitl30

Repo architecture, raw 60-drive ETL integration & drive/telemetry_sample pipeline

Member 1 (A1.1–A1.5, A1.EXTRA) + B1–B3

Member 01: Lane & Autosteer (A1.1, A1.4)

Slides 1–2, 5–6 (Intro, Scope, Queries 1–2)

Ayush Shailesh Gajbhiye

@Eirch-47

3NF normalization, PK/FK constraints & battery/powertrain schema

Member 2 (A2.1–A2.5, A2.EXTRA) + B4–B6

Member 02: Battery & Torque (A2.1, A2.3)

Slides 3, 10 (Schema updates & Query 6 Index)

Adhya Sunilkumar Borisa

@AdhyaBorisa

Conceptual ER/EER modeling, specialization design & radar/lidar tables

Member 3 (A3.1–A3.5, A3.EXTRA) + B7–B8

Member 03: Radar & LiDAR (A3.3, A3.5)

Slides 4, 7–8 (Relational Schema & Queries 3–4)

Sri Renganathan Sridhar

@SriRenganathan-S

Full-stack DriveLab Flask/Plotly architecture, MySQL connector & vehicle/brake tables

Member 4 (A4.1–A4.5, A4.EXTRA) + B9–B10

Member 04: Motion & ACC (A4.1, A4.2)

Slides 9, 11 (Query 5 Jerk & Live Demo)

📚 Data Citation & Acknowledgments

Dataset: U.S. Department of Energy (DOE) LiveWire — Tesla Model 3 Autopilot On-Road Data (ld-cav-functionality/tesla-model3).

Academic Context: Developed for DATA 201 (Database Technologies for Data Analytics) at San José State University.
