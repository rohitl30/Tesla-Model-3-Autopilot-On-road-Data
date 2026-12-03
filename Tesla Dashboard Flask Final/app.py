import csv
import io
import json
import os
import threading
import time
from pathlib import Path

import mysql.connector
from dotenv import load_dotenv
from flask import Flask, jsonify, render_template, request, Response

load_dotenv()
app = Flask(__name__)
queries = json.loads((Path(__file__).parent / 'queries.json').read_text())
cache = {}
lock = threading.Lock()


def read_rows(sql):
    conn = mysql.connector.connect(
        host=os.getenv('DB_HOST', '127.0.0.1'),
        port=int(os.getenv('DB_PORT', '3306')),
        user=os.getenv('DB_USER', 'root'),
        password=os.getenv('DB_PASSWORD', ''),
        database=os.getenv('DB_NAME', 'tesla_autopilot'),
        connection_timeout=15,
    )
    try:
        cur = conn.cursor(dictionary=True)
        try:
            cur.execute(sql)
            return cur.fetchall()
        finally:
            cur.close()
    finally:
        conn.close()


def get_rows(key):
    # Keep the big queries from running again on every filter change.
    with lock:
        if key not in cache or time.time() - cache[key]['time'] > 3600:
            rows = read_rows(queries[key]['sql'])
            cache[key] = {'rows': rows, 'time': time.time()}
        return cache[key]


@app.get('/')
def home():
    return render_template('index.html', queries=queries)


@app.get('/api/status')
def status():
    try:
        rows = read_rows('SELECT VERSION() AS version, DATABASE() AS db')
        return jsonify(rows[0])
    except mysql.connector.Error:
        return jsonify(error='Cannot connect. Check MySQL is running and check your .env settings.'), 503


@app.get('/api/chart/<key>')
def chart(key):
    if key not in queries:
        return jsonify(error='Unknown chart'), 404
    try:
        result = get_rows(key)
        return jsonify(rows=result['rows'], loaded=result['time'])
    except mysql.connector.Error as error:
        app.logger.error('Query %s failed: %s', key, error)
        message = 'Query failed. Check the terminal for details. Run sql/setup_view.sql if the view is missing.'
        return jsonify(error=message), 500


@app.post('/api/refresh/<key>')
def refresh(key):
    if key not in queries:
        return jsonify(error='Unknown chart'), 404
    with lock:
        cache.pop(key, None)
    return jsonify(ok=True)


@app.get('/api/export/<key>')
def export(key):
    if key not in queries:
        return jsonify(error='Unknown chart'), 404
    try:
        rows = get_rows(key)['rows']
    except mysql.connector.Error:
        return jsonify(error='Could not load the result'), 500
    output = io.StringIO()
    if rows:
        writer = csv.DictWriter(output, fieldnames=rows[0].keys())
        writer.writeheader()
        writer.writerows(rows)
    return Response(output.getvalue(), mimetype='text/csv', headers={
        'Content-Disposition': f'attachment; filename={key}_results.csv'})


if __name__ == '__main__':
    app.run(host='127.0.0.1', port=5000, debug=False, threaded=True)
