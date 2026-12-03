# Run the Tesla dashboard

This is one Flask app with four member pages and eight Plotly charts. It reads your existing MySQL database. No CSV demo data is used by the app.

## 1. Extract the ZIP

Right-click the downloaded ZIP and choose Extract All. Open the Tesla_Dashboard folder. You should see app.py, requirements.txt, queries.json, templates, static and sql.

## 2. Prepare MySQL

Start your MySQL server and open Workbench. Use the same connection where your project queries ran successfully. The database name in the original files is tesla_autopilot.

Open sql/setup_view.sql in Workbench and run it. This creates or replaces v_final_lane_response, which chart A1.4 needs. It does not change the imported data. If your database has a different name, change the USE line first. MySQL 8 is required for these CTEs and window functions.

## 3. Open Command Prompt in the folder

In Windows File Explorer, open Tesla_Dashboard. Click the address bar, type cmd, then press Enter. Run the following commands one at a time:

```bat
py -m venv .venv
.venv\Scripts\activate
python -m pip install -r requirements.txt
copy .env.example .env
notepad .env
```

If py is not recognized, install Python 3.11 or newer and reopen Command Prompt. If python is already available, you can use python instead of py in the first command.

## 4. Enter your connection settings

In .env, enter the host, port, username and password from your Workbench connection. Keep the quotes around the password. DB_NAME must match your imported database. Save and close Notepad.

The password is your MySQL password, not your laptop password. Do not upload .env to GitHub; .gitignore excludes it. Each teammate creates their own .env.

## 5. Prepare the chart library

```bat
python setup_assets.py
```

This saves Plotly locally. After installing packages, the dashboard does not need internet access to draw charts.

## 6. Start the app

```bat
python app.py
```

Keep this terminal open. Visit http://127.0.0.1:5000 in your browser. The header should show the database connection and MySQL version.

The first load of each page can take a few minutes. These queries scan large tables. Load all four pages before your presentation. Results stay cached for one hour or until you stop the app. Use Reload from MySQL to rerun a chart query. Queries are loaded one at a time to avoid putting all eight on the database together.

## 7. Check all eight charts

| Page | Query | Chart |
|---|---|---|
| Member 1 | A1.1 | Longest observed Autosteer restriction span by drive |
| Member 1 | A1.4 | Lane-view range by speed band and restriction status |
| Member 2 | A2.1 | SOC change from first to last valid reading |
| Member 2 | A2.3 | Torque command tracking by axle and speed |
| Member 3 | A3.3 | Tesla/external radar observation availability |
| Member 3 | A3.5 | Samples with nearby observations ahead and behind |
| Member 4 | A4.1 | Below/within/above recorded ACC acceleration bounds |
| Member 4 | A4.2 | Three largest absolute jerk readings per drive |

Try each page's filters. The drive selector and maximum-drives control apply to drive-level charts. Route is available where the SQL returns it. The torque chart has speed and error-measure controls. The radar availability chart has three fixed categories, so it uses hover, legend/plot tools, export and reload rather than a drive filter that its SQL cannot support.

Filters select rows from the returned SQL summary. They do not recalculate the original observations. For example, selecting one speed band shows that band from the existing SQL output. Full CSV download includes the unfiltered SQL result; the displayed-result table follows the screen filters.

## 8. Prepare the demo

Each member presents their page and two charts. Open “How this query works and SQL” to explain the logic. Open “Displayed result rows” and compare a few values with Workbench. Use Plotly's camera button to save a chart image and take a browser screenshot showing the page and URL for your evidence.

The six advanced queries selected for detailed presentation and these eight chart queries are separate selections from the same portfolio. Keep the complete SQL set in GitHub. This folder includes the full advanced portfolio; add your basic-query file too.

Do not call distance disagreement sensor error or jerk proof of discomfort. Counts in A3.5 are samples, not independent events, and longer drives may have more qualifying samples. A1.1 measures observed spans, not exact event duration. SOC change is percentage points, not energy in kWh. The notes below each chart explain these limits.

## Next time you run it

Open Command Prompt in the same folder:

```bat
.venv\Scripts\activate
python app.py
```

Stop the app with Ctrl+C in the terminal. If port 5000 is occupied, change port=5000 to port=5001 at the bottom of app.py and use http://127.0.0.1:5001.

## If something fails

- Cannot connect: check MySQL is running and the .env host, port, password and database name.
- Missing view: run sql/setup_view.sql in the correct database.
- Query error: read the terminal message and run that chart's SQL from queries.json in Workbench. Share the actual error if you need help.
- Blank charts with Plotly undefined: run python setup_assets.py and refresh the browser.
- Slow query: let the first load finish. Workbench's 30-second read timeout does not control this Python connection. If the server closes the connection, inspect the server log and retry one query at a time.
- Missing module: activate .venv and run python -m pip install -r requirements.txt again.

## Validation note

The chart definitions use your existing SQL and imported table names. Automated checks cover Flask routes, SQL selection and chart output shapes with saved query results. The packaged app still needs its first live connection check against your own MySQL installation; no claim is made that your local server was accessed here.
