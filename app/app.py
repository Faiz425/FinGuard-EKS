#!/usr/bin/env python3
"""
FinGuard - Personal Finance Tracking Application
A simple Flask app demonstrating Kubernetes deployment with monitoring.
"""
import os
import random
from datetime import datetime, timedelta
from flask import Flask, jsonify, render_template_string, request
from prometheus_client import Counter, Histogram, Gauge, generate_latest, CONTENT_TYPE_LATEST

app = Flask(__name__)

# Prometheus metrics
REQUEST_COUNT = Counter('http_requests_total', 'Total HTTP requests', ['method', 'endpoint', 'status'])
REQUEST_LATENCY = Histogram('http_request_duration_seconds', 'HTTP request latency', ['method', 'endpoint'])
ACTIVE_TRANSACTIONS = Gauge('finguard_active_transactions', 'Number of active transactions')
ACCOUNT_BALANCE = Gauge('finguard_account_balance', 'Current account balance')

# Sample data
SAMPLE_TRANSACTIONS = [
    {"id": 1, "description": "Salary", "amount": 3500.00, "category": "Income", "date": "2024-01-15"},
    {"id": 2, "description": "Rent", "amount": -1200.00, "category": "Housing", "date": "2024-01-16"},
    {"id": 3, "description": "Groceries", "amount": -85.50, "category": "Food", "date": "2024-01-17"},
    {"id": 4, "description": "Transport", "amount": -45.00, "category": "Transport", "date": "2024-01-18"},
    {"id": 5, "description": "Freelance", "amount": 500.00, "category": "Income", "date": "2024-01-19"},
]

HTML_TEMPLATE = """
<!DOCTYPE html>
<html>
<head>
    <title>FinGuard - Personal Finance Tracker</title>
    <style>
        body { font-family: Arial, sans-serif; max-width: 800px; margin: 40px auto; padding: 20px; background: #f5f5f5; }
        .card { background: white; padding: 20px; border-radius: 8px; box-shadow: 0 2px 4px rgba(0,0,0,0.1); margin-bottom: 20px; }
        h1 { color: #2c3e50; }
        .balance { font-size: 2em; font-weight: bold; color: #27ae60; }
        .balance.negative { color: #e74c3c; }
        table { width: 100%; border-collapse: collapse; }
        th, td { padding: 12px; text-align: left; border-bottom: 1px solid #eee; }
        th { background: #3498db; color: white; }
        .income { color: #27ae60; }
        .expense { color: #e74c3c; }
        .badge { padding: 4px 8px; border-radius: 4px; font-size: 0.85em; }
        .badge-income { background: #e8f8f5; color: #27ae60; }
        .badge-expense { background: #fadbd8; color: #e74c3c; }
        .metric { display: inline-block; margin-right: 20px; padding: 10px; background: #ecf0f1; border-radius: 4px; }
    </style>
</head>
<body>
    <div class="card">
        <h1>🏦 FinGuard</h1>
        <p>Personal Finance Tracking Application running on Kubernetes</p>
    </div>

    <div class="card">
        <h2>Account Summary</h2>
        <div class="metric">Balance: <span class="balance {{ 'negative' if balance < 0 else '' }}">${{ "%.2f"|format(balance) }}</span></div>
        <div class="metric">Transactions: {{ transactions|length }}</div>
        <div class="metric">Income: <span class="income">${{ "%.2f"|format(income) }}</span></div>
        <div class="metric">Expenses: <span class="expense">${{ "%.2f"|format(expenses) }}</span></div>
    </div>

    <div class="card">
        <h2>Recent Transactions</h2>
        <table>
            <thead>
                <tr><th>Date</th><th>Description</th><th>Category</th><th>Amount</th></tr>
            </thead>
            <tbody>
                {% for t in transactions %}
                <tr>
                    <td>{{ t.date }}</td>
                    <td>{{ t.description }}</td>
                    <td><span class="badge {{ 'badge-income' if t.amount > 0 else 'badge-expense' }}">{{ t.category }}</span></td>
                    <td class="{{ 'income' if t.amount > 0 else 'expense' }}">{{ '+' if t.amount > 0 else '' }}${{ "%.2f"|format(t.amount) }}</td>
                </tr>
                {% endfor %}
            </tbody>
        </table>
    </div>

    <div class="card">
        <h2>Kubernetes Info</h2>
        <p><strong>Pod:</strong> {{ pod_name }}</p>
        <p><strong>Namespace:</strong> {{ namespace }}</p>
        <p><strong>Node:</strong> {{ node_name }}</p>
    </div>
</body>
</html>
"""

def calculate_balance(transactions):
    return sum(t["amount"] for t in transactions)

def calculate_income(transactions):
    return sum(t["amount"] for t in transactions if t["amount"] > 0)

def calculate_expenses(transactions):
    return sum(t["amount"] for t in transactions if t["amount"] < 0)

@app.before_request
def before_request():
    request.start_time = datetime.now()

@app.after_request
def after_request(response):
    latency = (datetime.now() - request.start_time).total_seconds()
    REQUEST_LATENCY.labels(method=request.method, endpoint=request.endpoint or request.path).observe(latency)
    REQUEST_COUNT.labels(method=request.method, endpoint=request.endpoint or request.path, status=response.status_code).inc()
    return response

@app.route("/")
def index():
    balance = calculate_balance(SAMPLE_TRANSACTIONS)
    income = calculate_income(SAMPLE_TRANSACTIONS)
    expenses = calculate_expenses(SAMPLE_TRANSACTIONS)

    ACCOUNT_BALANCE.set(balance)
    ACTIVE_TRANSACTIONS.set(len(SAMPLE_TRANSACTIONS))

    return render_template_string(HTML_TEMPLATE,
        transactions=SAMPLE_TRANSACTIONS,
        balance=balance,
        income=income,
        expenses=expenses,
        pod_name=os.environ.get("POD_NAME", "unknown"),
        namespace=os.environ.get("POD_NAMESPACE", "default"),
        node_name=os.environ.get("NODE_NAME", "unknown")
    )

@app.route("/health")
def health():
    return jsonify({"status": "healthy", "service": "finguard"}), 200

@app.route("/ready")
def ready():
    return jsonify({"status": "ready", "service": "finguard"}), 200

@app.route("/api/transactions")
def api_transactions():
    return jsonify(SAMPLE_TRANSACTIONS)

@app.route("/api/balance")
def api_balance():
    balance = calculate_balance(SAMPLE_TRANSACTIONS)
    return jsonify({"balance": balance})

@app.route("/metrics")
def metrics():
    return generate_latest(), 200, {'Content-Type': CONTENT_TYPE_LATEST}

if __name__ == "__main__":
    port = int(os.environ.get("PORT", 8080))
    app.run(host="0.0.0.0", port=port)