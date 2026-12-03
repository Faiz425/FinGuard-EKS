#!/usr/bin/env python3
"""FinGuard synthetic banking security console.

The existing container copies only this module, including the local web assets.
"""
import argparse
import hashlib
import hmac
import json
import os
import random
import re
import secrets
import sqlite3
import tempfile
import time
from collections import Counter as Counts
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from functools import lru_cache
from getpass import getpass
from pathlib import Path
from statistics import mean, median
from urllib.parse import urlsplit

from flask import Flask, Response, abort, g, jsonify, request
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Gauge, Histogram, generate_latest
from werkzeug.security import check_password_hash, generate_password_hash

app = Flask(__name__)
app.config.update(
    MAX_CONTENT_LENGTH=4096,
    DATABASE=os.environ.get("FINGUARD_DB", str(Path(tempfile.gettempdir()) / "finguard-console" / "workspace.sqlite3")),
)

# Preserve the existing public fixture and Prometheus series.
SAMPLE_TRANSACTIONS = [
    {"id": 1, "description": "Salary", "amount": 3500.00, "category": "Income", "date": "2024-01-15"},
    {"id": 2, "description": "Rent", "amount": -1200.00, "category": "Housing", "date": "2024-01-16"},
    {"id": 3, "description": "Groceries", "amount": -85.50, "category": "Food", "date": "2024-01-17"},
    {"id": 4, "description": "Transport", "amount": -45.00, "category": "Transport", "date": "2024-01-18"},
    {"id": 5, "description": "Freelance", "amount": 500.00, "category": "Income", "date": "2024-01-19"},
]
SAMPLE_BALANCE = sum(transaction["amount"] for transaction in SAMPLE_TRANSACTIONS)
REQUEST_COUNT = Counter("http_requests_total", "Total HTTP requests", ["method", "endpoint", "status"])
REQUEST_LATENCY = Histogram("http_request_duration_seconds", "HTTP request latency", ["method", "endpoint"])
ACTIVE_TRANSACTIONS = Gauge("finguard_active_transactions", "Number of active transactions")
ACCOUNT_BALANCE = Gauge("finguard_account_balance", "Current account balance")
ACTIVE_TRANSACTIONS.set(len(SAMPLE_TRANSACTIONS))
ACCOUNT_BALANCE.set(SAMPLE_BALANCE)

ROLE_ANALYST = "Security Analyst"
ROLE_ADMIN = "Security Administrator"
DECISIONS = ("Approve", "Flag", "Hold for review", "Reject")
TRANSITIONS = {
    "New": ("Investigating", "Contained", "False Positive"),
    "Investigating": ("Contained", "Resolved", "False Positive"),
    "Contained": ("Investigating", "Resolved", "False Positive"),
    "Resolved": ("Investigating",),
    "False Positive": ("Investigating",),
}
CLOSED = {"Resolved", "False Positive"}
SEVERITIES = ("Critical", "High", "Medium", "Low")
ASSIGNEES = ("Unassigned", "Maya Patel", "Theo Morgan", "Nina Okafor")  # Synthetic roster
SESSION_SECONDS = 8 * 60 * 60
USER_LIMIT = 48
RUN_LIMIT = 32
WORKSPACE_LIMIT = 384 * 1024
COOKIE = "finguard_session"
USERNAME = re.compile(r"[a-z][a-z0-9._-]{2,31}")
RESERVED_USERNAMES = {"admin", "administrator", "operator"}
CATEGORIES = ("Retail", "Utilities", "Travel", "Business", "Transfers")
SERVICES = {
    "Payment Gateway": {"target": 30, "provider": "Harbour Clearing"},
    "Identity Service": {"target": 45, "provider": "Bank-operated"},
    "Banking API": {"target": 60, "provider": "Bank-operated"},
    "Treasury Portal": {"target": 120, "provider": "Meridian Connect"},
}
SCENARIOS = {
    "account-takeover": ("Account takeover", "Failed authentication, unfamiliar login and a large overseas payment on the same account."),
    "suspicious-transfer": ("Suspicious bank transfer", "A repeat transfer and an unusually large payment to a flagged beneficiary."),
    "app-fraud": ("Potential APP fraud", "A new payee, unusual transfer amount and a synthetic customer-pressure indicator."),
    "authentication-attack": ("Authentication attack", "A cluster of failed logins across several synthetic accounts."),
    "ransomware": ("Ransomware indicators", "Bulk renames and a canary alert on a synthetic payment host."),
    "third-party-outage": ("Third-party outage", "Failed dependency health checks and a payment service interruption."),
    "insider-activity": ("Suspicious insider activity", "A bulk export and privileged access outside an approved change window."),
}


def now_utc():
    return datetime.now(timezone.utc)


def timestamp(at=None):
    return (at or now_utc()).isoformat(timespec="seconds")


def band(score):
    if score >= 80:
        return "Critical"
    if score >= 65:
        return "High"
    return "Medium" if score >= 45 else "Low"


def transaction(identifier, at, account, payee, pence, category, country="GB", **signals):
    return {
        "id": f"TX-{identifier}", "time": timestamp(at), "account": account, "payee": payee,
        "pence": pence, "category": category, "country": country, "signals": signals,
    }


def event(identifier, at, kind, account, system, **signals):
    return {
        "id": f"EV-{identifier}", "time": timestamp(at), "kind": kind, "account": account,
        "system": system, "signals": signals, "address": f"192.0.2.{identifier % 200 + 1}",
    }


def score_transaction(payment, previous, telemetry):
    """Use preceding records only. Prices and thresholds are integer pence."""
    at = datetime.fromisoformat(payment["time"])
    account = payment["account"]
    pence = payment["pence"]
    signals = payment["signals"]
    history = [item for item in previous if item["account"] == account and
               timedelta(0) <= at - datetime.fromisoformat(item["time"]) <= timedelta(days=14)]
    baseline = int(median(item["pence"] for item in history)) if history else 15_000
    reasons = []

    def reason(label, points, evidence):
        reasons.append({"label": label, "points": points, "evidence": evidence})

    if pence >= max(150_000, 4 * baseline):
        reason("Unusually large payment", 25, "Amount reached both £1,500 and four times the account median.")
    if any(item["payee"] == payment["payee"] and item["pence"] == pence and
           at - datetime.fromisoformat(item["time"]) <= timedelta(minutes=20) for item in history):
        reason("Possible duplicate", 35, "Same account, beneficiary and amount occurred in the previous 20 minutes.")
    recent_count = sum(at - datetime.fromisoformat(item["time"]) <= timedelta(minutes=15) for item in history)
    if recent_count >= 3:
        reason("Payment velocity", 20, f"{recent_count} previous payments in 15 minutes on this account.")
    if signals.get("watchlisted"):
        reason("Synthetic beneficiary watchlist", 35, "Beneficiary matched an entry in the demonstration watchlist.")
    if payment["country"] != "GB" and all(item["country"] != payment["country"] for item in history):
        reason("Unfamiliar geography", 20, f"{payment['country']} is outside the account's established payment corridor.")
    if signals.get("new_payee") and signals.get("pressure") and pence >= 50_000:
        reason("Potential APP fraud", 40, "New beneficiary, reported urgency and a transfer above the demo threshold.")

    identity = [item for item in telemetry if item["account"] == account and
                timedelta(0) <= at - datetime.fromisoformat(item["time"]) <= timedelta(minutes=45)]
    linked = []
    for login in identity:
        if login["kind"] != "unfamiliar_login" or not login["signals"].get("new_device"):
            continue
        failures = [item for item in identity if item["kind"] == "credential_failures"
                    and item["signals"].get("failures", 0) >= 5 and item["time"] < login["time"]]
        if failures and (pence >= max(60_000, 3 * baseline) or signals.get("new_payee")):
            linked = [failures[-1]["id"], login["id"]]
            reason("Potential account takeover", 50, f"{linked[0]} preceded unfamiliar login {linked[1]} and this payment.")
            break

    # Median absolute deviation is a descriptive statistic, kept separate from the rules.
    outlier = None
    if len(history) >= 5:
        deviation = max(5_000, median(abs(item["pence"] - baseline) for item in history))
        robust_z = round(0.6745 * (pence - baseline) / deviation, 1)
        if robust_z >= 4 and pence > 3 * baseline:
            outlier = robust_z
            reason("Unusual spending pattern", 15, f"Amount is {robust_z:g} robust deviations above the account median.")

    score = min(100, 5 + sum(item["points"] for item in reasons))
    return dict(payment, score=score, severity=band(score), reasons=reasons, related_events=linked,
                anomaly=outlier, decision="Unreviewed", median_pence=baseline, prior_count=len(history))


THREAT_RULES = {
    "ransomware": ("Ransomware indicators", "Critical", lambda s: s["renames"] >= 100 and s["canary"],
        "Bulk file changes and a triggered canary", "Inspect the endpoint timeline. Simulate host isolation and validate backup recovery."),
    "credential_failures": ("Credential attack", "High", lambda s: s["failures"] >= 10 or s["targets"] >= 5,
        "Repeated failed logins breached the account or cross-account threshold", "Review authentication history and validate account ownership."),
    "unfamiliar_login": ("Suspicious session", "Medium", lambda s: s["new_device"] and not s["trusted_location"],
        "A successful login used a new device from an unfamiliar location", "Verify the customer session and review preceding failures."),
    "ddos": ("DDoS indicators", "High", lambda s: s["requests_per_min"] >= 10_000 and s["error_percent"] >= 10,
        "Request volume and service errors rose together", "Validate the service impact and review capacity and mitigation controls."),
    "insider": ("Insider activity", "High", lambda s: s["exports"] >= 500 and s["outside_window"],
        "Large export completed outside approved operating hours", "Review the export owner, approval and scope. Preserve synthetic evidence."),
    "data_transfer": ("Potential data breach", "Critical", lambda s: s["megabytes"] >= 100 and s["dlp_hit"],
        "Bulk outbound transfer matched a synthetic data-loss alert", "Validate the destination and investigate which data was in scope."),
    "privilege": ("Suspicious privileged access", "High", lambda s: s["elevation"] and not s["approved"],
        "Privileged elevation lacked a change approval", "Confirm the change ticket and review the actor's activity."),
    "api": ("Abnormal API activity", "Medium", lambda s: s["invalid_signatures"] >= 50 and s["error_percent"] >= 15,
        "Invalid request signatures coincided with a spike in API errors", "Review gateway logs, client identity and integration changes."),
    "outage": ("Third-party outage", "High", lambda s: s["failed_checks"] >= 3 and s["down_minutes"] >= 5,
        "Repeated dependency health checks failed with measurable downtime", "Review the dependency, exercise failover and measure the recovery window."),
    "artifact": ("Supply chain risk", "High", lambda s: not s["signed"] and s["unexpected_source"],
        "An unsigned artefact came from an unexpected source", "Quarantine the artefact in the simulation and review provenance."),
}


def analyse_event(item):
    title, severity, predicate, description, response = THREAT_RULES[item["kind"]]
    triggered = predicate(item["signals"])
    return dict(item, title=title, severity=severity if triggered else "Low",
                detected=triggered, explanation=description if triggered else "Below the demo detection threshold.",
                remediation=response if triggered else "Continue monitoring the synthetic feed.")


def next_id(items, start):
    return int(items[-1]["id"].split("-")[1]) + 1 if items else start


def new_incident(identifier, at, title, severity, system, category, reason, evidence, remediation, **details):
    return {
        "id": f"INC-{identifier}", "time": at, "title": title, "severity": severity, "system": system,
        "category": category, "reason": reason, "evidence": evidence, "remediation": remediation,
        "status": "New", "assignee": "Unassigned", "notes": [], "closed_at": None,
        "timeline": [{"time": at, "actor": "Detection engine", "action": "Opened", "detail": reason}],
        **details,
    }


def record_signals(workspace, payments, events):
    analysed = [analyse_event(item) for item in events]
    workspace["events"].extend(analysed)
    linked_events = set()
    created = []

    def queue(at, title, severity, system, category, reason, evidence, remediation, **details):
        identifier = next_id(workspace["incidents"], 1041)
        incident = new_incident(identifier, at, title, severity, system, category, reason, evidence, remediation, **details)
        workspace["incidents"].append(incident)
        created.append(incident["id"])
        return incident["id"]

    for raw in payments:
        scored = score_transaction(raw, workspace["transactions"], workspace["events"])
        if scored["score"] >= 65:
            app_fraud = any(reason["label"] == "Potential APP fraud" for reason in scored["reasons"])
            linked = scored["related_events"]
            linked_events.update(linked)
            title = "Account takeover and payment" if linked else ("Potential APP fraud" if app_fraud else "Suspicious bank transfer")
            scored["incident"] = queue(
                scored["time"], title, scored["severity"], "Payment Gateway", "Correlated" if linked else "Fraud",
                "Payment risk triggered the review threshold. " + " ".join(reason["label"] + "." for reason in scored["reasons"]),
                [scored["id"], *linked], "Verify beneficiary and customer intent. Use a simulated hold while reviewing the evidence.",
                transaction=scored["id"], account=scored["account"],
            )
        workspace["transactions"].append(scored)

    for item in analysed:
        if item["detected"] and item["id"] not in linked_events:
            queue(item["time"], item["title"], item["severity"], item["system"], "Cyber",
                  item["explanation"], [item["id"]], item["remediation"], account=item["account"],
                  downtime=item["signals"].get("down_minutes", 0))
    return created


def generate_scenario(slug, at, tx_id, event_id):
    """Generate observations in memory. No traffic, host or account actions."""
    account = f"AC-{100 + tx_id % 12}"
    payments, events = [], []

    def payment(minutes, payee, pence, category="Transfers", country="GB", **signals):
        payments.append(transaction(tx_id + len(payments), at + timedelta(minutes=minutes),
                                    account, payee, pence, category, country, **signals))

    def observation(minutes, kind, system, **signals):
        events.append(event(event_id + len(events), at + timedelta(minutes=minutes), kind, account, system, **signals))

    if slug == "account-takeover":
        observation(-18, "credential_failures", "Identity Service", failures=13, targets=1)
        observation(-9, "unfamiliar_login", "Identity Service", new_device=True, trusted_location=False)
        payment(0, "Baltic Demo Holdings", 865_000, country="PL", new_payee=True, watchlisted=True)
    elif slug == "suspicious-transfer":
        payment(-7, "Orchard Demo Accounts", 245_000, watchlisted=True)
        payment(0, "Orchard Demo Accounts", 245_000, watchlisted=True)
    elif slug == "app-fraud":
        payment(0, "Cedar Demo Escrow", 426_000, new_payee=True, pressure=True)
    elif slug == "authentication-attack":
        observation(0, "credential_failures", "Identity Service", failures=58, targets=11)
    elif slug == "ransomware":
        observation(0, "ransomware", "Payment Gateway", renames=263, canary=True)
    elif slug == "third-party-outage":
        observation(0, "outage", "Payment Gateway", failed_checks=7, down_minutes=38, provider="Harbour Clearing")
    elif slug == "insider-activity":
        observation(-4, "privilege", "Treasury Portal", elevation=True, approved=False)
        observation(0, "insider", "Treasury Portal", exports=1210, outside_window=True)
    return payments, events


SEED_EXTENDED_EVENTS = (
    ("ddos", "Banking API", {"requests_per_min": 16400, "error_percent": 23}),
    ("data_transfer", "Treasury Portal", {"megabytes": 180, "dlp_hit": True}),
    ("api", "Banking API", {"invalid_signatures": 97, "error_percent": 24}),
    ("artifact", "Payment Gateway", {"signed": False, "unexpected_source": True}),
    ("credential_failures", "Identity Service", {"failures": 2, "targets": 1}),
    ("unfamiliar_login", "Identity Service", {"new_device": False, "trusted_location": True}),
)


@lru_cache(maxsize=2)
def seed_workspace(day):
    start = datetime.fromisoformat(day).replace(tzinfo=timezone.utc)
    rng = random.Random(882)
    data = {"transactions": [], "events": [], "incidents": [], "audit": [], "runs": []}
    tx_id, event_id = 4101, 701
    appointments = list(SCENARIOS)
    payees = ("Harbour Retail", "Willow Utilities", "Juniper Travel", "Alder Wholesale", "Oak Transfers")
    for offset in range(13, -1, -1):
        anchor = start - timedelta(days=offset) + timedelta(hours=8 if offset else 0)
        payments = []
        for index in range(15):
            category = CATEGORIES[index % len(CATEGORIES)]
            account = f"AC-{100 + rng.randrange(12)}"
            payments.append(transaction(tx_id, anchor + timedelta(minutes=(index - 15) * 4),
                                        account, payees[index % len(payees)], rng.randrange(3500, 87000), category))
            tx_id += 1
        if offset % 2 == 0:
            payments.append(transaction(tx_id, anchor, "AC-107", "North Quay Demo", 145_000 + offset * 20_000,
                                        "Business", "IE", watchlisted=True))
            tx_id += 1
        record_signals(data, payments, [])
        if offset in (13, 11, 9, 7, 4, 2, 0):
            payments, events = generate_scenario(appointments.pop(0), anchor, tx_id, event_id)
            record_signals(data, payments, events)
            tx_id += len(payments)
            event_id += len(events)
        if offset in (12, 10, 8, 6, 5, 3):
            kind, system, signals = SEED_EXTENDED_EVENTS[(12, 10, 8, 6, 5, 3).index(offset)]
            record_signals(data, [], [event(event_id, anchor, kind, "AC-104", system, **signals)])
            event_id += 1

    for index, incident in enumerate(data["incidents"]):
        if index % 4 != 0:
            continue
        closed = datetime.fromisoformat(incident["time"]) + timedelta(minutes=24 + index * 2)
        if closed >= start:
            continue
        incident.update(status="Resolved", assignee="Maya Patel", closed_at=timestamp(closed))
        incident["timeline"].append({"time": timestamp(closed), "actor": "Maya Patel",
                                     "action": "Resolved", "detail": "Synthetic evidence reviewed and response exercise closed."})
        for payment in data["transactions"]:
            if payment["id"] == incident.get("transaction"):
                payment["decision"] = "Reject"
    return json.dumps(data, separators=(",", ":"))


def new_workspace():
    return json.loads(seed_workspace(now_utc().date().isoformat()))


def workspace_summary(workspace, days):
    today = now_utc().date()
    dates = [(today - timedelta(days=days - 1 - index)).isoformat() for index in range(days)]
    date_set = set(dates)
    payments = [p for p in workspace["transactions"] if p["time"][:10] in date_set]
    events = [e for e in workspace["events"] if e["time"][:10] in date_set]
    incidents = [i for i in workspace["incidents"] if i["time"][:10] in date_set]
    active = [i for i in incidents if i["status"] not in CLOSED]
    suspicious = [p for p in payments if p["score"] >= 45]
    recovered = [(datetime.fromisoformat(i["closed_at"]) - datetime.fromisoformat(i["time"])).total_seconds() / 60
                 for i in incidents if i["closed_at"] and i["status"] == "Resolved"]
    payment_trend = Counts(p["time"][:10] for p in suspicious)
    event_trend = Counts(e["time"][:10] for e in events if e["detected"])
    case_trend = Counts(i["time"][:10] for i in incidents)
    severity = Counts(p["severity"] for p in payments)
    services = []
    for name, service in SERVICES.items():
        relevant = [i for i in incidents if i["system"] == name and i["status"] != "False Positive"]
        downtime = sum(i.get("downtime", 0) for i in relevant)
        services.append(dict(service, name=name, downtime=downtime, cases=len(relevant),
                             availability=round(100 * max(0, 1 - downtime / (days * 1440)), 2)))
    return {
        "total": len(payments), "suspicious": len(suspicious),
        "prevented": sum(p["pence"] for p in suspicious if p["decision"] == "Reject"),
        "active": len(active), "critical": sum(i["severity"] == "Critical" for i in active),
        "resolved": sum(i["status"] == "Resolved" for i in incidents),
        "compromised": len({p["account"] for p in suspicious if p["related_events"]}),
        "auth": sum(e["kind"] in {"credential_failures", "unfamiliar_login", "privilege"} and e["detected"] for e in events),
        "exposure": sum(p["pence"] for p in suspicious if p["decision"] not in {"Approve", "Reject"}),
        "risk": {key: severity[key] for key in SEVERITIES},
        "trend": [{"date": day, "fraud": payment_trend[day], "threats": event_trend[day], "incidents": case_trend[day]} for day in dates],
        "recovery": round(mean(recovered), 1) if recovered else None,
        "downtime": sum(s["downtime"] for s in services),
        "assigned": sum(i["assignee"] != "Unassigned" for i in active),
        "services": services,
    }


SCHEMA = """
CREATE TABLE IF NOT EXISTS users (
    username TEXT PRIMARY KEY, password TEXT NOT NULL, role TEXT NOT NULL,
    active INTEGER NOT NULL DEFAULT 1, created TEXT NOT NULL, workspace TEXT
);
CREATE TABLE IF NOT EXISTS sessions (
    digest TEXT PRIMARY KEY, username TEXT NOT NULL REFERENCES users(username),
    csrf TEXT NOT NULL, expires INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS sessions_by_user ON sessions(username);
CREATE TABLE IF NOT EXISTS limits (
    bucket TEXT PRIMARY KEY, hits INTEGER NOT NULL, expires INTEGER NOT NULL
);
"""


def init_database():
    path = Path(app.config["DATABASE"])
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with db() as conn:
        conn.executescript(SCHEMA)


@contextmanager
def db(write=False):
    conn = sqlite3.connect(app.config["DATABASE"], timeout=5)
    conn.row_factory = sqlite3.Row
    try:
        if write:
            conn.execute("BEGIN IMMEDIATE")
        yield conn
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def current_session():
    if "identity" not in g:
        raw = request.cookies.get(COOKIE, "")
        g.identity = None
        g.session_digest = None
        if re.fullmatch(r"[A-Za-z0-9_-]{43}", raw):
            g.session_digest = hashlib.sha256(raw.encode()).hexdigest()
            with db() as conn:
                g.identity = conn.execute(
                    "SELECT u.username, u.role, s.csrf, s.expires FROM users u JOIN sessions s "
                    "ON s.username=u.username WHERE s.digest=? AND s.expires>? AND u.active=1",
                    (g.session_digest, int(time.time())),
                ).fetchone()
    return g.identity


def require_session(admin=False, write=False):
    identity = current_session()
    if not identity:
        abort(401, "Sign in to your private demo workspace.")
    if admin and identity["role"] != ROLE_ADMIN:
        abort(403, "Security Administrator permissions are required.")
    if write:
        token = request.headers.get("X-FinGuard-CSRF", "")
        if not re.fullmatch(r"[A-Za-z0-9_-]{43}", token) or not hmac.compare_digest(token, identity["csrf"]):
            abort(403, "Your request token expired. Refresh and try again.")
    return identity


def body(*keys):
    if not request.is_json or request.headers.get("X-FinGuard-Request") != "1":
        abort(415, "Send a FinGuard JSON request.")
    if request.headers.get("Sec-Fetch-Site") == "cross-site":
        abort(403, "Cross-site requests are unavailable.")
    origin = request.headers.get("Origin")
    if origin:
        try:
            parsed = urlsplit(origin)
        except ValueError:
            abort(403, "The request must originate from this FinGuard console.")
        if parsed.scheme not in {"https", "http"} or parsed.netloc.lower() != request.host.lower():
            abort(403, "The request must originate from this FinGuard console.")
    data = request.get_json(silent=True)
    if not isinstance(data, dict) or data.keys() - set(keys):
        abort(400, "The request has invalid fields.")
    return data


def limited(conn, bucket, limit, seconds):
    at = int(time.time())
    conn.execute("DELETE FROM limits WHERE expires<=?", (at,))
    row = conn.execute(
        "INSERT INTO limits VALUES (?,1,?) ON CONFLICT(bucket) DO UPDATE SET hits=hits+1 RETURNING hits",
        (bucket, at + seconds),
    ).fetchone()
    return row["hits"] > limit


def audit(workspace, actor, action, detail, entity="Workspace"):
    workspace["audit"].append({"time": timestamp(), "actor": actor, "action": action, "detail": detail, "entity": entity})
    del workspace["audit"][:-160]


def read_workspace(conn, username):
    row = conn.execute("SELECT workspace FROM users WHERE username=?", (username,)).fetchone()
    if not row:
        abort(401, "This workspace is no longer available.")
    return json.loads(row["workspace"]) if row["workspace"] else new_workspace()


def write_workspace(conn, username, workspace):
    encoded = json.dumps(workspace, separators=(",", ":"))
    if len(encoded) > WORKSPACE_LIMIT:
        abort(409, "Your demo workspace is full. Reset it before adding more data.")
    conn.execute("UPDATE users SET workspace=? WHERE username=?", (encoded, username))


def cookie_secure():
    return request.is_secure or urlsplit(request.host_url).hostname not in {"localhost", "127.0.0.1", "::1"}


def start_session(conn, username, role):
    at = int(time.time())
    raw, csrf = secrets.token_urlsafe(32), secrets.token_urlsafe(32)
    conn.execute("DELETE FROM sessions WHERE expires<=?", (at,))
    if g.get("session_digest"):
        conn.execute("DELETE FROM sessions WHERE digest=?", (g.session_digest,))
    conn.execute("DELETE FROM sessions WHERE digest IN (SELECT digest FROM sessions WHERE username=? "
                 "ORDER BY expires DESC LIMIT -1 OFFSET 4)", (username,))
    conn.execute("INSERT INTO sessions VALUES (?,?,?,?)",
                 (hashlib.sha256(raw.encode()).hexdigest(), username, csrf, at + SESSION_SECONDS))
    response = jsonify(user={"username": username, "role": role}, csrf=csrf, expires=at + SESSION_SECONDS)
    response.set_cookie(COOKIE, raw, max_age=SESSION_SECONDS, httponly=True, secure=cookie_secure(), samesite="Strict")
    return response


def provision_user(username, password, role):
    if not USERNAME.fullmatch(username) or role not in {ROLE_ADMIN, ROLE_ANALYST} or not 12 <= len(password) <= 128:
        raise ValueError("Use a 3–32 character username and a passphrase of 12–128 characters.")
    hashed = generate_password_hash(password)
    with db(write=True) as conn:
        if conn.execute("SELECT count(*) FROM users").fetchone()[0] >= USER_LIMIT:
            raise ValueError("This serving instance has reached its demo workspace capacity.")
        conn.execute("INSERT INTO users (username,password,role,created) VALUES(?,?,?,?)",
                     (username, hashed, role, timestamp()))


@app.before_request
def begin_request():
    g.started = time.perf_counter()


@app.after_request
def finish_request(response):
    endpoint = request.endpoint or ("unmatched" if request.url_rule is None else request.url_rule.rule)
    REQUEST_LATENCY.labels(method=request.method, endpoint=endpoint).observe(time.perf_counter() - g.started)
    REQUEST_COUNT.labels(method=request.method, endpoint=endpoint, status=response.status_code).inc()
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["X-Frame-Options"] = "DENY"
    response.headers["Referrer-Policy"] = "no-referrer"
    response.headers["Permissions-Policy"] = "camera=(), microphone=(), geolocation=()"
    response.headers["Content-Security-Policy"] = (
        "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src 'self' data:; "
        "base-uri 'none'; form-action 'self'; frame-ancestors 'none'"
    )
    if request.path.startswith("/api/workspace") or response.mimetype == "text/html":
        response.headers["Cache-Control"] = "no-store"
    return response


@app.errorhandler(400)
@app.errorhandler(401)
@app.errorhandler(403)
@app.errorhandler(404)
@app.errorhandler(409)
@app.errorhandler(413)
@app.errorhandler(415)
@app.errorhandler(429)
def api_error(error):
    if not request.path.startswith("/api/"):
        return error
    return jsonify(error=error.description), error.code


@app.errorhandler(sqlite3.OperationalError)
def storage_error(error):
    app.logger.warning("Workspace database operation failed: %s", error)
    return jsonify(error="Workspace storage is temporarily unavailable."), 503


@app.post("/api/workspace/register")
def register():
    data = body("username", "password")
    username = data.get("username", "")
    password = data.get("password", "")
    if not isinstance(username, str) or not isinstance(password, str):
        abort(400, "Enter a valid username and passphrase.")
    username = username.lower().strip()
    if not USERNAME.fullmatch(username) or username in RESERVED_USERNAMES or not 12 <= len(password) <= 128:
        abort(400, "Choose a demo username (3–32 characters) and a passphrase (12–128 characters).")
    with db(write=True) as conn:
        blocked = limited(conn, "register:" + (request.remote_addr or "local"), 10, 600)
    if blocked:
        abort(429, "Too many workspace sign-up attempts. Try again later.")
    hashed = generate_password_hash(password)
    with db(write=True) as conn:
        if conn.execute("SELECT count(*) FROM users").fetchone()[0] >= USER_LIMIT:
            abort(429, "This demo instance has reached its workspace capacity.")
        try:
            conn.execute("INSERT INTO users (username,password,role,created) VALUES(?,?,?,?)",
                         (username, hashed, ROLE_ANALYST, timestamp()))
        except sqlite3.IntegrityError:
            abort(409, "That demo username is unavailable.")
        workspace = new_workspace()
        audit(workspace, username, "Workspace created", "Private analyst workspace provisioned.")
        write_workspace(conn, username, workspace)
        current_session()
        return start_session(conn, username, ROLE_ANALYST)


@app.post("/api/workspace/login")
def login():
    data = body("username", "password")
    username, password = data.get("username"), data.get("password")
    if not isinstance(username, str) or not isinstance(password, str):
        abort(400, "Enter your username and passphrase.")
    username = username.lower().strip()
    if not USERNAME.fullmatch(username) or not 1 <= len(password) <= 128:
        abort(401, "Username or passphrase was not recognised.")
    with db(write=True) as conn:
        peer = request.remote_addr or "local"
        denied_peer = limited(conn, "login-peer:" + peer, 40, 300)
        denied_account = limited(conn, "login-account:" + username, 8, 300) if not denied_peer else False
        row = conn.execute("SELECT * FROM users WHERE username=?", (username,)).fetchone()
    if denied_peer or denied_account:
        abort(429, "Too many sign-in attempts. Try again in a few minutes.")
    valid = check_password_hash(row["password"] if row else DUMMY_PASSWORD, password)
    if not row or not valid or not row["active"]:
        abort(401, "Username or passphrase was not recognised.")
    current_session()
    with db(write=True) as conn:
        fresh = conn.execute("SELECT active,password,role FROM users WHERE username=?", (username,)).fetchone()
        if not fresh or not fresh["active"] or fresh["password"] != row["password"]:
            abort(401, "Username or passphrase was not recognised.")
        workspace = read_workspace(conn, username)
        audit(workspace, username, "Signed in", "Application session started.")
        write_workspace(conn, username, workspace)
        return start_session(conn, username, fresh["role"])


@app.post("/api/workspace/logout")
def logout():
    body()
    identity = require_session(write=True)
    with db(write=True) as conn:
        conn.execute("DELETE FROM sessions WHERE digest=?", (g.session_digest,))
        workspace = read_workspace(conn, identity["username"])
        audit(workspace, identity["username"], "Signed out", "Application session ended.")
        write_workspace(conn, identity["username"], workspace)
    response = jsonify(ok=True)
    response.delete_cookie(COOKIE, httponly=True, secure=cookie_secure(), samesite="Strict")
    return response


@app.get("/api/workspace")
def snapshot():
    identity = current_session()
    if identity:
        with db() as conn:
            workspace = read_workspace(conn, identity["username"])
    else:
        workspace = new_workspace()
    return jsonify(
        user={"username": identity["username"], "role": identity["role"]} if identity else None,
        csrf=identity["csrf"] if identity else None, expires=identity["expires"] if identity else None,
        data=workspace, scenarios=SCENARIOS, transitions=TRANSITIONS, decisions=DECISIONS, assignees=ASSIGNEES,
        summary={str(days): workspace_summary(workspace, days) for days in (7, 14)},
    )


@contextmanager
def edit_workspace(identity):
    with db(write=True) as conn:
        # Recheck the session under the same write lock as the mutation. An
        # administrator revocation or a concurrent logout takes effect atomically.
        active = conn.execute("SELECT 1 FROM sessions s JOIN users u ON u.username=s.username "
                              "WHERE s.digest=? AND s.expires>? AND u.active=1",
                              (g.session_digest, int(time.time()))).fetchone()
        if not active:
            abort(401, "Sign in to your private demo workspace.")
        workspace = read_workspace(conn, identity["username"])
        yield workspace, conn
        write_workspace(conn, identity["username"], workspace)


def find(items, identifier):
    item = next((item for item in items if item["id"] == identifier), None)
    if not item:
        abort(404, "This record is unavailable in your workspace.")
    return item


@app.patch("/api/workspace/transactions/<identifier>")
def decide(identifier):
    data = body("decision")
    identity = require_session(write=True)
    decision = data.get("decision")
    if decision not in DECISIONS:
        abort(400, "Select a supported transaction decision.")
    with edit_workspace(identity) as (workspace, conn):
        payment = find(workspace["transactions"], identifier)
        if payment["decision"] != decision:
            previous = payment["decision"]
            payment["decision"] = decision
            audit(workspace, identity["username"], "Transaction decision", f"{previous} → {decision} (simulation)", identifier)
    return jsonify(transaction=payment)


@app.patch("/api/workspace/incidents/<identifier>")
def change_incident(identifier):
    data = body("status", "assignee", "note")
    identity = require_session(write=True)
    if len(data) != 1:
        abort(400, "Submit one incident change at a time.")
    actor = identity["username"]
    with edit_workspace(identity) as (workspace, conn):
        incident = find(workspace["incidents"], identifier)
        if len(incident["timeline"]) >= 80:
            abort(409, "This demonstration case has reached its timeline limit.")
        if "status" in data:
            updated, prior = data["status"], incident["status"]
            if updated not in TRANSITIONS[prior]:
                abort(409, "The requested incident status change is unavailable.")
            incident.update(status=updated, closed_at=timestamp() if updated in CLOSED else None)
            action = "Simulated containment" if updated == "Contained" else "Status updated"
            detail = f"{prior} → {updated}"
        elif "assignee" in data:
            choice = data["assignee"]
            if choice not in (*ASSIGNEES, actor):
                abort(400, "Choose a demo analyst or assign to yourself.")
            if choice == incident["assignee"]:
                return jsonify(incident=incident)
            incident["assignee"] = choice
            action, detail = "Assigned", choice
        else:
            note = data.get("note")
            if not isinstance(note, str) or not 1 <= len(note.strip()) <= 500:
                abort(400, "Add a note of 1–500 characters.")
            incident["notes"].append({"time": timestamp(), "actor": actor, "text": note.strip()})
            action, detail = "Note added", "Investigation note recorded."
        incident["timeline"].append({"time": timestamp(), "actor": actor, "action": action, "detail": detail})
        audit(workspace, actor, action, detail, identifier)
    return jsonify(incident=incident)


@app.post("/api/workspace/simulations")
def simulate():
    data = body("scenario")
    identity = require_session(write=True)
    slug = data.get("scenario")
    if not isinstance(slug, str) or slug not in SCENARIOS:
        abort(400, "Select a supported demonstration scenario.")
    with edit_workspace(identity) as (workspace, conn):
        if len(workspace["runs"]) >= RUN_LIMIT:
            abort(409, "Reset your workspace before running another simulation.")
        instant = now_utc()
        payments, events = generate_scenario(slug, instant, next_id(workspace["transactions"], 4101),
                                             next_id(workspace["events"], 701))
        incidents = record_signals(workspace, payments, events)
        run = {"scenario": slug, "time": timestamp(instant), "incidents": incidents,
               "transactions": [item["id"] for item in payments], "events": [item["id"] for item in events]}
        workspace["runs"].append(run)
        audit(workspace, identity["username"], "Simulation run", SCENARIOS[slug][0], "Simulation Lab")
    return jsonify(run=run)


@app.post("/api/workspace/reset")
def reset():
    data = body("confirm")
    identity = require_session(write=True)
    if data.get("confirm") is not True:
        abort(400, "Confirm that you want to reset the synthetic workspace.")
    with edit_workspace(identity) as (workspace, conn):
        history = workspace["audit"]
        workspace.update(new_workspace(), audit=history)
        audit(workspace, identity["username"], "Workspace reset", "Synthetic cases restored to the baseline.")
    return jsonify(ok=True)


@app.get("/api/workspace/operators")
def operators():
    require_session(admin=True)
    with db() as conn:
        rows = conn.execute("SELECT username, role, active, created FROM users ORDER BY username").fetchall()
    return jsonify(operators=[dict(row) for row in rows])


@app.post("/api/workspace/operators/<username>/revoke")
def revoke_sessions(username):
    body()
    identity = require_session(admin=True, write=True)
    with edit_workspace(identity) as (workspace, conn):
        if username == identity["username"] or not USERNAME.fullmatch(username):
            abort(400, "Choose another analyst account.")
        target = conn.execute("SELECT role FROM users WHERE username=?", (username,)).fetchone()
        if not target or target["role"] != ROLE_ANALYST:
            abort(404, "The analyst account is unavailable.")
        count = conn.execute("DELETE FROM sessions WHERE username=?", (username,)).rowcount
        audit(workspace, identity["username"], "Privileged session revocation",
              f"Revoked {count} FinGuard demo session(s) for {username}.", "Identity Security")
    return jsonify(revoked=count)


@app.get("/health")
def health():
    return jsonify(status="healthy", service="finguard")


@app.get("/ready")
def ready():
    with db() as conn:
        conn.execute("SELECT 1 FROM users LIMIT 1").fetchone()
    return jsonify(status="ready", service="finguard")


@app.get("/api/transactions")
def api_transactions():
    return jsonify(SAMPLE_TRANSACTIONS)


@app.get("/api/balance")
def api_balance():
    return jsonify(balance=SAMPLE_BALANCE)


@app.get("/metrics")
def metrics():
    return Response(generate_latest(), content_type=CONTENT_TYPE_LATEST)


PAGES = ("fraud", "transactions", "threats", "incidents", "identity", "resilience",
         "insights", "simulation", "audit", "status", "settings")


@app.get("/")
def index():
    return Response(CONSOLE_HTML, content_type="text/html; charset=utf-8")


for page in PAGES:
    app.add_url_rule("/" + page, endpoint="page_" + page, view_func=index)


@app.get("/assets/console.css")
def stylesheet():
    return Response(CONSOLE_CSS, content_type="text/css; charset=utf-8")


@app.get("/assets/console.js")
def javascript():
    return Response(CONSOLE_JS, content_type="application/javascript; charset=utf-8")


@app.get("/favicon.svg")
def favicon():
    return Response(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">'
        '<rect x="2" y="2" width="60" height="60" rx="14" fill="#152c43" stroke="#4ce2ad" stroke-width="3"/>'
        '<path d="M22 17h24v7H30v7h13v7H30v10h-8z" fill="#edf3fe"/></svg>',
        mimetype="image/svg+xml",
    )


init_database()
DUMMY_PASSWORD = generate_password_hash(secrets.token_urlsafe(32))

CONSOLE_HTML = """<!doctype html>
<html lang="en" data-theme="dark">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="color-scheme" content="dark light">
  <title>FinGuard | Banking Fraud Intelligence &amp; Cyber Defence</title>
  <link rel="icon" href="/favicon.svg" type="image/svg+xml">
  <link rel="stylesheet" href="/assets/console.css">
  <script src="/assets/console.js" defer></script>
</head>
<body>
  <a class="skip-link" href="#main">Skip to main content</a>
  <div class="shell" id="shell">
    <aside class="sidebar" id="sidebar" aria-label="Workspace navigation">
      <a class="brand" href="/" aria-label="FinGuard Security Overview">
        <span class="logo" aria-hidden="true"><b>F</b></span>
        <span class="brand-copy"><strong>FinGuard</strong><small>Banking Security Operations</small></span>
      </a>
      <nav id="navigation" aria-label="Primary"></nav>
      <div class="sidebar-foot">
        <span class="environment"><i></i><span>Synthetic environment</span></span>
      </div>
    </aside>
    <div class="workspace">
      <header class="topbar">
        <button class="icon-button menu-button" id="menu" type="button" aria-controls="sidebar" aria-expanded="true" aria-label="Toggle navigation"><span aria-hidden="true">☰</span></button>
        <span class="breadcrumb" id="breadcrumb">Security Operations <span aria-hidden="true">/</span> Overview</span>
        <div class="toolbar">
          <button class="search-button" id="jump" type="button"><span class="glass" aria-hidden="true"></span><span>Search workspace</span><kbd>Ctrl K</kbd></button>
          <button class="icon-button theme-button" id="theme" type="button" aria-label="Switch to light theme" title="Switch to light theme"><span aria-hidden="true">☼</span></button>
          <div id="account"></div>
        </div>
      </header>
      <main class="content" id="main" tabindex="-1"><p class="muted">Loading security workspace…</p></main>
    </div>
  </div>
  <div class="toast" id="toast" hidden role="status"></div>
  <dialog id="dialog" aria-labelledby="dialog-title"></dialog>
  <noscript>Enable JavaScript to use the FinGuard console. The health and compatibility APIs remain available.</noscript>
</body>
</html>
"""

CONSOLE_CSS = r"""
:root {
  color-scheme: dark;
  --bg: #080f1d; --sidebar: #0c1525; --panel: #101b2d; --panel-2: #142136;
  --field: #0c1728; --hover: #17253a; --border: #23334b; --border-soft: #1b2a40;
  --text: #edf3fe; --muted: #99aac3; --faint: #7c91ae;
  --mint: #4ce2ad; --mint-bg: #153c36; --cyan: #77aaff; --cyan-bg: #1c3154;
  --red: #ff8194; --red-bg: #432838; --amber: #ffcb78; --amber-bg: #423322;
  --purple: #b2a2ff; --purple-bg: #333053; --focus: #94b9ff;
  --shadow: 0 10px 30px #02061024;
  font-family: "Inter", "Segoe UI", system-ui, sans-serif;
}
html[data-theme="light"] {
  color-scheme: light;
  --bg: #eef3f8; --sidebar: #f9fbfe; --panel: #ffffff; --panel-2: #f4f7fb;
  --field: #f3f6fa; --hover: #e9f0fa; --border: #d7e2ef; --border-soft: #e3ebf4;
  --text: #101d31; --muted: #455b78; --faint: #526879;
  --mint: #087655; --mint-bg: #dff3e9; --cyan: #2459a5; --cyan-bg: #e4edfb;
  --red: #a92843; --red-bg: #fbe6ea; --amber: #87550d; --amber-bg: #fff2d7;
  --purple: #5236a5; --purple-bg: #eee8ff; --focus: #325ab8;
  --shadow: 0 10px 25px #18355e0b;
}
*, *::before, *::after { box-sizing: border-box; }
[hidden] { display: none !important; }
body { margin: 0; min-width: 320px; background: var(--bg); color: var(--text); font-size: 14px; line-height: 1.48; }
a { color: var(--cyan); text-decoration: none; }
button, select, input, textarea { font: inherit; }
button { cursor: pointer; }
button:disabled { cursor: not-allowed; opacity: .52; }
button, a, input, select, textarea, canvas { -webkit-tap-highlight-color: transparent; }
:focus-visible { outline: 2px solid var(--focus); outline-offset: 3px; }
h1, h2, h3, p, dl, ul { margin-top: 0; }
h1, h2, h3 { line-height: 1.24; }
h1 { font-size: clamp(28px, 3.1vw, 37px); letter-spacing: -.038em; margin: 0 0 8px; }
h2 { font-size: 16px; letter-spacing: -.015em; margin: 0 0 4px; font-weight: 670; }
h3 { font-size: 14px; margin: 0 0 7px; }
p { margin-bottom: 12px; }
p:last-child { margin-bottom: 0; }
small { font-size: 12px; }
.muted { color: var(--muted); }
.faint { color: var(--faint); }
.mono { font: 12px/1.4 ui-monospace, Consolas, monospace; }
em { color: var(--muted); }
strong { font-weight: 650; }
.skip-link { position: fixed; left: 12px; top: -100px; z-index: 30; padding: 8px 12px; background: var(--panel); }
.skip-link:focus { top: 8px; }
.shell { display: grid; grid-template-columns: 232px minmax(0, 1fr); min-height: 100vh; }
.sidebar {
  position: sticky; top: 0; align-self: start; height: 100dvh; display: flex; flex-direction: column;
  overflow: auto; background: var(--sidebar); border-right: 1px solid var(--border-soft); z-index: 4;
}
.brand { padding: 21px 15px 25px; display: flex; text-decoration: none; align-items: center; gap: 11px; color: var(--text); }
.logo { flex: 0 0 35px; width: 35px; height: 38px; display: grid; place-items: center; color: var(--mint); background: var(--mint); clip-path: polygon(50% 0, 94% 16%, 94% 62%, 76% 85%, 50% 100%, 24% 85%, 6% 62%, 6% 16%); }
.logo b { width: 31px; height: 34px; display: grid; place-content: center; font-size: 20px; font-weight: 800; background: var(--mint-bg); clip-path: inherit; }
.brand-copy { line-height: 1.2; white-space: nowrap; }
.brand-copy strong { display: block; font-size: 20px; letter-spacing: -.04em; font-weight: 750; }
.brand-copy small { display: block; color: var(--faint); font-size: 10px; margin-top: 4px; letter-spacing: .005em; }
nav { display: grid; gap: 14px; padding: 0 12px 22px; }
.nav-heading { display: block; color: var(--faint); padding: 0 10px; margin: 0 0 6px; font-size: 10px; font-weight: 750; letter-spacing: .11em; text-transform: uppercase; }
.nav-link {
  display: flex; align-items: center; gap: 10px; border: 1px solid transparent; border-radius: 7px;
  color: var(--muted); min-height: 37px; padding: 0 9px; font-size: 12.5px; font-weight: 560; white-space: nowrap;
}
.nav-link:hover { color: var(--text); background: var(--hover); }
.nav-link[aria-current="page"] { color: var(--mint); background: var(--mint-bg); border-color: color-mix(in srgb, var(--mint) 21%, transparent); }
.nav-icon { display: grid; place-content: center; flex: 0 0 20px; width: 20px; height: 23px; font-size: 17px; line-height: 1; }
.sidebar-foot { margin-top: auto; padding: 17px 14px; border-top: 1px solid var(--border-soft); }
.environment { font-size: 11px; font-weight: 600; color: var(--muted); display: flex; align-items: center; gap: 8px; }
.environment i, .signal-dot { flex: 0 0 7px; height: 7px; width: 7px; border-radius: 50%; background: var(--mint); }
.environment i { box-shadow: 0 0 0 4px var(--mint-bg); }
.sidebar-collapsed { grid-template-columns: 65px minmax(0, 1fr); }
.sidebar-collapsed .brand { padding-inline: 14px; }
.sidebar-collapsed .brand-copy, .sidebar-collapsed .nav-label, .sidebar-collapsed .nav-heading, .sidebar-collapsed .environment span { display: none; }
.sidebar-collapsed nav { padding-inline: 9px; }
.sidebar-collapsed .nav-link { justify-content: center; padding: 0; }
.sidebar-collapsed .environment { justify-content: center; }
.workspace { min-width: 0; }
.topbar {
  height: 64px; position: sticky; top: 0; z-index: 3; background: var(--bg); border-bottom: 1px solid var(--border-soft);
  display: flex; gap: 13px; align-items: center; padding: 0 clamp(14px, 2.5vw, 34px);
}
.breadcrumb { display: flex; align-items: center; gap: 9px; color: var(--muted); font-size: 12px; white-space: nowrap; }
.breadcrumb span { color: var(--faint); }
.toolbar { display: flex; gap: 10px; margin-left: auto; align-items: center; }
.icon-button, .search-button, .button {
  padding: 8px 12px; color: var(--text); background: var(--panel); border: 1px solid var(--border);
  border-radius: 8px; min-height: 36px; display: inline-flex; align-items: center; justify-content: center;
  gap: 7px; font-size: 12.5px; font-weight: 645; white-space: nowrap;
}
.icon-button { width: 36px; height: 36px; padding: 0; font-size: 17px; }
.menu-button { border-color: transparent; background: transparent; color: var(--muted); }
.icon-button:hover, .button:hover, .search-button:hover { background: var(--hover); }
.search-button { color: var(--muted); min-width: 185px; justify-content: start; background: var(--field); }
.glass { display: inline-block; position: relative; width: 11px; height: 11px; border: 1.4px solid currentColor; border-radius: 50%; margin: 0 4px 1px 1px; }
.glass::after { content: ""; position: absolute; width: 5px; height: 1px; right: -4px; bottom: -2px; background: currentColor; transform: rotate(45deg); }
kbd { border: 1px solid var(--border); padding: 1px 4px; border-radius: 4px; color: var(--faint); font: 10px ui-monospace, Consolas, monospace; margin-left: auto; white-space: nowrap; }
.primary { color: #081e18; background: #57e2ad; border-color: #57e2ad; }
.primary:hover { background: #7deec2; }
.danger { color: var(--red); border-color: color-mix(in srgb, var(--red) 25%, var(--border)); }
.text-button { border: 0; background: none; padding: 0; color: var(--cyan); font: inherit; font-weight: 640; text-align: left; }
.text-button:hover { text-decoration: underline; }
.avatar { width: 24px; height: 24px; border-radius: 50%; background: var(--cyan-bg); color: var(--cyan); display: inline-grid; place-items: center; font-size: 11px; text-transform: uppercase; }
.content { max-width: 1540px; margin: auto; padding: 27px clamp(14px, 2.5vw, 34px) 42px; }
.page-head { display: flex; justify-content: space-between; align-items: end; gap: 12px 20px; margin-bottom: 22px; }
.page-head p { color: var(--muted); font-size: 13.5px; }
.page-tools { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; justify-content: end; }
.pill { display: inline-flex; align-items: center; gap: 5px; border-radius: 5px; padding: 3px 7px; font-size: 11px; font-weight: 670; white-space: nowrap; color: var(--cyan); background: var(--cyan-bg); }
.pill.neutral { color: var(--muted); background: var(--panel-2); }
.pill.critical { color: var(--red); background: var(--red-bg); }
.pill.high { color: var(--amber); background: var(--amber-bg); }
.pill.medium { color: var(--cyan); background: var(--cyan-bg); }
.pill.low, .pill.resolved { color: var(--mint); background: var(--mint-bg); }
.pill.contained { color: var(--purple); background: var(--purple-bg); }
.pill > i { width: 5px; height: 5px; border-radius: 50%; background: currentColor; }
.cards { display: grid; gap: 13px; grid-template-columns: repeat(4, minmax(0, 1fr)); margin-bottom: 15px; }
.kpi { padding: 15px 15px 13px; position: relative; min-height: 105px; overflow: hidden; }
.panel { background: var(--panel); border: 1px solid var(--border); border-radius: 11px; min-width: 0; box-shadow: var(--shadow); }
.kpi-label { font-size: 11.5px; font-weight: 650; color: var(--muted); display: block; margin-top: 1px; }
.kpi-value { display: block; font-size: clamp(21px, 2.35vw, 30px); font-variant-numeric: tabular-nums; letter-spacing: -.043em; font-weight: 745; line-height: 1.22; margin: 6px 0 4px; }
.kpi-foot { font-size: 10.5px; color: var(--faint); }
.kpi-icon { position: absolute; top: 14px; right: 12px; width: 26px; height: 26px; border-radius: 6px; display: grid; place-items: center; font-size: 14px; color: var(--cyan); background: var(--cyan-bg); }
.kpi.risk .kpi-icon { color: var(--red); background: var(--red-bg); }
.kpi.watch .kpi-icon { color: var(--amber); background: var(--amber-bg); }
.kpi.good .kpi-icon { color: var(--mint); background: var(--mint-bg); }
.panel-head { display: flex; justify-content: space-between; align-items: start; flex-wrap: wrap; gap: 7px; padding: 16px 17px 11px; }
.panel-head .muted { font-size: 11.5px; }
.panel-body { padding: 10px 17px 17px; }
.columns { display: grid; grid-template-columns: minmax(0, 2.15fr) minmax(244px, 1fr); gap: 14px; margin: 0 0 15px; align-items: start; }
.columns > .panel { align-self: stretch; }
.chart { min-height: 218px; position: relative; padding: 0 10px; }
.chart canvas { width: 100%; height: 211px; display: block; touch-action: pan-y; }
.chart-tooltip { background: var(--panel-2); color: var(--text); border: 1px solid var(--border); border-radius: 6px; padding: 5px 8px; position: absolute; right: 12px; top: 2px; z-index: 1; font-size: 11px; pointer-events: none; }
.chart-legend { display: flex; gap: 14px; padding: 0 17px 15px; flex-wrap: wrap; font-size: 11px; }
.chart-legend button { cursor: pointer; color: var(--muted); border: 0; background: none; font-size: inherit; padding: 0; font-weight: 600; display: inline-flex; align-items: center; gap: 6px; }
.chart-legend button[aria-pressed="false"] { opacity: .52; text-decoration: line-through; }
.legend-dot { display: inline-block; height: 7px; width: 7px; border-radius: 50%; background: var(--mint); flex: 0 0 7px; }
.legend-dot.critical { background: var(--red); }
.legend-dot.high { background: var(--amber); }
.legend-dot.medium { background: var(--cyan); }
.legend-dot.low { background: var(--mint); }
.risk-layout { display: grid; justify-items: center; align-content: start; gap: 8px; padding: 2px 16px 12px; }
.donut { position: relative; width: 121px; height: 121px; border-radius: 50%; background: var(--border); display: grid; place-items: center; }
.donut > div { border-radius: 50%; background: var(--panel); width: 91px; height: 91px; display: grid; place-content: center; text-align: center; }
.donut strong { font-size: 23px; font-weight: 730; line-height: 1.15; letter-spacing: -.04em; }
.donut small { font-size: 10px; color: var(--muted); }
.risk-legend { display: grid; gap: 2px; width: 100%; }
.risk-legend button { display: flex; align-items: center; gap: 8px; border: 0; background: transparent; min-height: 25px; padding: 2px 3px; text-align: left; color: var(--muted); font-size: 11px; border-radius: 4px; }
.risk-legend button:hover { background: var(--hover); color: var(--text); }
.risk-legend strong { margin-left: auto; color: var(--text); font-variant-numeric: tabular-nums; }
.inline-stats { display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); margin-bottom: 15px; padding: 8px 0; }
.inline-stats div { padding: 3px 12px; border-right: 1px solid var(--border-soft); }
.inline-stats div:last-child { border-right: 0; }
.inline-stats small { color: var(--muted); font-size: 10.5px; display: block; }
.inline-stats strong { font-size: 16px; font-variant-numeric: tabular-nums; }
.table-clip { overflow: auto; }
table { width: 100%; border-collapse: collapse; white-space: nowrap; text-align: left; font-size: 12px; }
thead th { color: var(--faint); font-size: 10.5px; font-weight: 650; padding: 9px 11px; background: var(--panel-2); }
tbody td { border-top: 1px solid var(--border-soft); padding: 9px 11px; }
thead th:first-child, tbody td:first-child { padding-left: 17px; }
thead th:last-child, tbody td:last-child { padding-right: 17px; }
tbody tr:hover { background: var(--hover); }
table .number { font-variant-numeric: tabular-nums; text-align: right; }
tbody tr:last-child td:first-child { border-bottom-left-radius: 10px; }
tbody tr:last-child td:last-child { border-bottom-right-radius: 10px; }
.filters { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; padding: 0 17px 12px; }
input, select, textarea { color: var(--text); border: 1px solid var(--border); background: var(--field); border-radius: 7px; padding: 7px 9px; min-height: 34px; font-size: 12px; }
input::placeholder, textarea::placeholder { color: var(--faint); }
.filters input { min-width: 185px; max-width: 100%; flex: 1 1 185px; }
.filters select { max-width: 100%; }
.pagination { padding: 10px 17px; display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 6px; color: var(--muted); font-size: 11px; border-top: 1px solid var(--border-soft); }
.pagination > span:last-child { display: inline-flex; align-items: center; gap: 5px; }
.pagination .button { min-height: 26px; padding: 3px 8px; }
.feed { list-style: none; margin: 0; padding: 0 15px 9px; }
.feed li { display: flex; gap: 9px; padding: 10px 0; border-bottom: 1px solid var(--border-soft); align-items: start; }
.feed li:last-child { border-bottom: 0; }
.feed .legend-dot { margin-top: 5px; }
.feed small { display: block; color: var(--muted); font-size: 10.5px; margin-top: 2px; }
.feed .text-button { color: var(--text); font-size: 12px; }
.feed time { margin-left: auto; font-size: 10px; color: var(--faint); white-space: nowrap; }
.empty { color: var(--muted); padding: 25px 16px; text-align: center; white-space: normal; }
.detail-list { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px; margin: 0 0 16px; }
.detail-list > div { background: var(--panel-2); border: 1px solid var(--border-soft); border-radius: 7px; padding: 8px 10px; overflow-wrap: anywhere; }
.detail-list dt { color: var(--muted); font-size: 11px; margin-bottom: 3px; }
.detail-list dd { margin: 0; font-weight: 620; }
.stack { display: grid; gap: 13px; }
.form-grid { display: grid; gap: 10px; }
label.field { display: grid; gap: 4px; color: var(--muted); font-size: 12px; }
.form-inline { display: flex; gap: 7px; flex-wrap: wrap; align-items: end; }
.form-inline > .field { flex: 1 1 150px; }
textarea { min-height: 74px; resize: vertical; width: 100%; }
dialog { max-width: min(620px, calc(100vw - 24px)); width: 100%; max-height: calc(100dvh - 28px); padding: 0; border: 1px solid var(--border); border-radius: 12px; background: var(--panel); color: var(--text); box-shadow: 0 22px 90px #0008; }
dialog::backdrop { background: #040916ba; }
.dialog-head { display: flex; align-items: start; justify-content: space-between; gap: 10px; padding: 15px 18px; border-bottom: 1px solid var(--border); }
.dialog-head h2 { font-size: 19px; }
.dialog-body { padding: 16px 18px 18px; }
.dialog-body ul { padding-left: 19px; margin-bottom: 15px; }
.dialog-body li { margin-bottom: 5px; overflow-wrap: anywhere; }
.dialog-body section { margin-bottom: 16px; }
.dialog-body section:last-child { margin-bottom: 0; }
.error { color: var(--red); font-weight: 580; }
.notice { padding: 10px 12px; border: 1px solid var(--border); border-radius: 7px; background: var(--panel-2); color: var(--muted); font-size: 12px; }
.toast { position: fixed; z-index: 9; bottom: 15px; right: 15px; max-width: calc(100vw - 30px); padding: 10px 14px; color: var(--mint); background: var(--panel); border: 1px solid var(--mint); border-radius: 7px; box-shadow: var(--shadow); }
.scenario-grid, .resource-grid { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 13px; margin-bottom: 15px; }
.scenario { padding: 16px; display: flex; flex-direction: column; align-items: start; gap: 6px; }
.scenario .muted { flex: 1; font-size: 12px; }
.scenario button { margin-top: 5px; }
.section-title { margin: 0 0 8px; }
.framework-title, .setting-note, .notice + .scenario-grid { margin-top: 15px; }
.jump-results { display: grid; gap: 4px; margin-top: 10px; }
.jump-results button { text-align: left; display: flex; justify-content: space-between; align-items: center; border: 1px solid var(--border-soft); border-radius: 6px; background: var(--field); color: var(--text); padding: 7px 9px; }
.jump-results button:hover { background: var(--hover); }
.timeline { list-style: none; padding: 0 !important; }
.timeline li { display: grid; grid-template-columns: minmax(100px, 1fr) minmax(0, 2fr); gap: 6px; border-left: 2px solid var(--border); padding: 5px 9px; }
.timeline small { display: block; color: var(--muted); }
.sr-only { position: absolute; width: 1px; height: 1px; padding: 0; margin: -1px; overflow: hidden; clip: rect(0, 0, 0, 0); white-space: nowrap; border: 0; }
@media (max-width: 1130px) {
  .shell { grid-template-columns: 205px minmax(0, 1fr); }
  .sidebar-collapsed { grid-template-columns: 65px minmax(0, 1fr); }
  .kpi-icon { top: 11px; right: 8px; width: 22px; height: 22px; }
}
@media (max-width: 920px) {
  .shell, .sidebar-collapsed { grid-template-columns: 65px minmax(0, 1fr); }
  .brand { padding-inline: 14px; }
  .brand-copy, .nav-label, .nav-heading, .environment span { display: none; }
  nav { padding-inline: 9px; }
  .nav-link { justify-content: center; padding: 0; }
  .environment { justify-content: center; }
  .shell.mobile-open .sidebar {
    position: fixed; inset: 0 auto 0 0; width: 232px; box-shadow: 8px 0 24px #0005;
  }
  .shell.mobile-open .sidebar .brand-copy, .shell.mobile-open .sidebar .nav-label,
  .shell.mobile-open .sidebar .nav-heading, .shell.mobile-open .sidebar .environment span { display: block; }
  .shell.mobile-open .sidebar .nav-link, .shell.mobile-open .sidebar .environment { justify-content: start; padding-inline: 9px; }
  .shell.mobile-open .topbar .menu-button { position: fixed; left: 242px; top: 14px; background: var(--panel); border-color: var(--border); }
  .shell.mobile-open .topbar { z-index: 5; }
}
@media (max-width: 720px) {
  .page-head { align-items: start; flex-direction: column; }
  .page-tools { justify-content: start; }
  .columns { grid-template-columns: 1fr; }
  .cards, .scenario-grid, .resource-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  .inline-stats { grid-template-columns: repeat(3, minmax(0, 1fr)); row-gap: 7px; }
  .inline-stats div:nth-child(3) { border-right: 0; }
  .breadcrumb { display: none; }
}
@media (max-width: 480px) {
  .shell, .sidebar-collapsed { display: block; }
  .sidebar { display: none; }
  .shell.mobile-open .sidebar { display: flex; }
  .topbar { gap: 5px; height: 54px; }
  .toolbar { gap: 5px; }
  .search-button { min-width: 0; }
  .search-button kbd { display: none; }
  .cards { gap: 7px; }
  .kpi { padding: 10px 8px; min-height: 90px; }
  .kpi-icon { display: none; }
  .content { padding-inline: 10px; }
  .scenario-grid, .resource-grid { grid-template-columns: 1fr; }
}
"""

CONSOLE_JS = r"""
"use strict";

const nav = [
  ["Monitor", [
    ["/", "Security Overview", "▦"],
    ["/fraud", "Fraud Intelligence", "◎"],
    ["/transactions", "Transaction Monitoring", "⇄"],
    ["/threats", "Threat Detection", "⌁"],
  ]],
  ["Investigate", [
    ["/incidents", "Incident Response", "◈"],
    ["/identity", "Identity Security", "⊙"],
    ["/resilience", "Operational Resilience", "◫"],
    ["/insights", "Security Insights", "≋"],
    ["/simulation", "Simulation Lab", "◇"],
  ]],
  ["Workspace", [
    ["/audit", "Audit Logs", "≡"],
    ["/status", "System Status", "◉"],
    ["/settings", "Settings", "⚙"],
  ]],
];
const descriptions = {
  "/": "Banking Fraud Intelligence & Cyber Defence Platform",
  "/fraud": "Prioritise suspicious payments and review the signals behind each risk score.",
  "/transactions": "Search the synthetic banking ledger and record payment decisions.",
  "/threats": "Review defensive detections and the telemetry that triggered them.",
  "/incidents": "Investigate evidence, assign analysts and track simulated response.",
  "/identity": "Investigate synthetic sessions, authentication failures and privileged access.",
  "/resilience": "Review simulated disruption, service availability and response readiness.",
  "/insights": "Explainable local analysis of payment anomalies and correlated signals.",
  "/simulation": "Run synthetic exercises through the same payment and threat detection rules.",
  "/audit": "Review actions taken in your private demo workspace.",
  "/status": "Check the console, probes and existing metrics endpoints.",
  "/settings": "Manage your current session and console preferences.",
};
const severityOrder = ["Critical", "High", "Medium", "Low"];
const paths = new Map(nav.flatMap(([, entries]) => entries).map(([url, title]) => [url, title]));
const $ = (query, root = document) => root.querySelector(query);
const shell = $("#shell");
const main = $("#main");
const modal = $("#dialog");
const displayDate = new Intl.DateTimeFormat("en-GB", { day: "2-digit", month: "short", timeZone: "UTC" });
const displayTime = new Intl.DateTimeFormat("en-GB", { hour: "2-digit", minute: "2-digit", timeZone: "UTC" });
const pounds = new Intl.NumberFormat("en-GB", { style: "currency", currency: "GBP", maximumFractionDigits: 0 });
const paymentPounds = new Intl.NumberFormat("en-GB", { style: "currency", currency: "GBP" });
const int = new Intl.NumberFormat("en-GB");
let state = null;
let days = 7;
let page = paths.has(location.pathname) ? location.pathname : "/";
let chartObserver;
let toastTimer;
let chartToggles = {};
let statusResult = null;
let operatorResult = null;
let requestId = 0;
const tableFilters = new Map();

function esc(value) {
  return String(value ?? "").replace(/[&<>"']/g, (char) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
  })[char]);
}
const dateOf = (value) => new Date(value.length === 10 ? value + "T00:00:00Z" : value);
const labelDate = (value) => displayDate.format(dateOf(value));
const labelTime = (value) => displayTime.format(dateOf(value));
const labelStamp = (value) => `${labelDate(value)} · ${labelTime(value)} UTC`;
const money = (pence, exact = false) => (exact ? paymentPounds : pounds).format(pence / 100);
function readTheme() {
  try { return localStorage.getItem("finguard-theme") === "light" ? "light" : "dark"; }
  catch { return "dark"; }
}
function setTheme(theme) {
  document.documentElement.dataset.theme = theme;
  const button = $("#theme");
  const next = theme === "dark" ? "light" : "dark";
  button.title = "Switch to " + next + " theme";
  button.setAttribute("aria-label", button.title);
  button.querySelector("span").textContent = theme === "dark" ? "☼" : "☾";
  try { localStorage.setItem("finguard-theme", theme); } catch { /* use the current tab */ }
}
setTheme(readTheme());

function showToast(message, error = false) {
  const toast = $("#toast");
  toast.textContent = message;
  toast.classList.toggle("error", error);
  toast.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { toast.hidden = true; }, 4400);
}

async function send(path, method = "GET", data = {}, token = state?.csrf) {
  const options = { method, credentials: "same-origin", cache: "no-store" };
  if (method !== "GET") {
    options.headers = { "Content-Type": "application/json", "X-FinGuard-Request": "1" };
    if (token) options.headers["X-FinGuard-CSRF"] = token;
    options.body = JSON.stringify(data);
  }
  const response = await fetch(path, options);
  const result = await response.json().catch(() => ({}));
  if (!response.ok) {
    const problem = new Error(result.error || `Request failed (${response.status}).`);
    problem.status = response.status;
    throw problem;
  }
  return result;
}

async function reload() {
  const id = ++requestId;
  const incoming = await send("/api/workspace");
  if (id !== requestId) return;
  state = incoming;
  render();
}

function navigate(path, params = "", push = true) {
  if (!paths.has(path)) return;
  if (modal.open) modal.close();
  page = path;
  if (push) history.pushState(null, "", path + params);
  if (path === "/fraud" && params) {
    const paramsMap = new URLSearchParams(params);
    tableFilters.set(path, { severity: paramsMap.get("severity") || "", query: "", status: "", sort: "recent", index: 0 });
  }
  shell.classList.remove("mobile-open");
  syncSidebar();
  render();
  window.scrollTo(0, 0);
  if (path === "/status") checkStatus();
  if (path === "/settings" && state?.user?.role === "Security Administrator") loadOperators();
}
window.addEventListener("popstate", () => navigate(location.pathname, location.search, false));

function summary() { return state.summary[String(days)]; }
function inWindow(records) {
  const first = summary().trend[0].date;
  const last = summary().trend.at(-1).date;
  return records.filter((record) => record.time.slice(0, 10) >= first && record.time.slice(0, 10) <= last);
}
const closed = (record) => ["Resolved", "False Positive"].includes(record.status);
const recent = (a, b) => b.time.localeCompare(a.time);
const triage = (a, b) => severityOrder.indexOf(a.severity) - severityOrder.indexOf(b.severity) || recent(a, b);
const pill = (label, kind = "neutral") => `<span class="pill ${esc(kind)}"><i aria-hidden="true"></i>${esc(label)}</span>`;
const severity = (label) => pill(label, label.toLowerCase());
function statusPill(status) {
  const colour = { "Resolved": "resolved", "Contained": "contained", "Investigating": "high", "New": "medium",
    "Flag": "high", "Hold for review": "contained", "Approve": "resolved", "Reject": "critical" }[status] || "neutral";
  return pill(status, colour);
}
const detailBtn = (type, id, label = id) => `<button type="button" class="text-button" data-action="detail" data-type="${esc(type)}" data-id="${esc(id)}">${esc(label)}</button>`;
const routeBtn = (path, label) => `<a href="${esc(path)}" class="button" data-nav>${esc(label)}</a>`;
const dateTool = () => `<label class="sr-only" for="days">Date range</label><select id="days">
  <option value="7" ${days === 7 ? "selected" : ""}>Last 7 days</option>
  <option value="14" ${days === 14 ? "selected" : ""}>Last 14 days</option></select>`;

function heading({ dates = true, controls = "" } = {}) {
  return `<div class="page-head"><div><h1>${esc(paths.get(page))}</h1>
    <p>${esc(descriptions[page])}</p></div>
    <div class="page-tools">${pill("Synthetic data", "neutral")}${dates ? dateTool() : ""}${controls}</div></div>`;
}
function panelHeader(title, subtitle = "", controls = "") {
  return `<div class="panel-head"><div><h2>${esc(title)}</h2>${subtitle ? `<p class="muted">${esc(subtitle)}</p>` : ""}</div>${controls}</div>`;
}
function kpi(label, value, description, accent, glyph) {
  return `<article class="panel kpi ${accent}"><span aria-hidden="true" class="kpi-icon">${glyph}</span>
    <span class="kpi-label">${esc(label)}</span><strong class="kpi-value">${esc(value)}</strong><small class="kpi-foot">${esc(description)}</small></article>`;
}
function dataTable(headers, rows, empty = "No records for the selected filters.") {
  return `<div class="table-clip"><table><thead><tr>${headers.map((header) => `<th scope="col">${esc(header)}</th>`).join("")}</tr></thead>
    <tbody>${rows.length ? rows.map((cells) => "<tr>" + cells.map((cell) => "<td>" + cell + "</td>").join("") + "</tr>").join("")
    : `<tr><td class="empty" colspan="${headers.length}">${esc(empty)}</td></tr>`}</tbody></table></div>`;
}
function customFields(pairs) {
  return `<dl class="detail-list">${pairs.map(([label, value]) => `<div><dt>${esc(label)}</dt><dd>${esc(value)}</dd></div>`).join("")}</dl>`;
}

const chartLabels = {
  fraud: ["Suspicious payments", "--mint"], threats: ["Threat alerts", "--cyan"], incidents: ["Incidents opened", "--purple"],
};
function trendPanel(title, subtitle, keys) {
  return `<section class="panel">${panelHeader(title, subtitle)}
    <div class="chart"><canvas id="trend" tabindex="0" role="img" aria-label="Detection counts by day. Use arrow keys to inspect." data-series="${keys.join(",")}"></canvas>
      <div class="chart-tooltip" id="chart-tooltip" role="status" hidden></div></div>
    <div class="chart-legend">${keys.map((key, i) =>
      `<button data-action="chart-series" data-key="${key}" aria-pressed="${chartToggles[key] !== false}" type="button">
        <i class="legend-dot ${i === 0 ? "low" : "medium"}"></i>${chartLabels[key][0]}</button>`).join("")}</div>
    <div class="sr-only">${dataTable(["Date", ...keys.map((key) => chartLabels[key][0])],
      summary().trend.map((day) => [labelDate(day.date), ...keys.map((key) => day[key])]))}</div>
  </section>`;
}
function bindChart() {
  const canvas = $("#trend");
  if (!canvas) return;
  const data = summary().trend;
  const series = canvas.dataset.series.split(",");
  const tip = $("#chart-tooltip");
  const ctx = canvas.getContext("2d");
  let active = -1;
  let xPositions = [];
  function draw() {
    const width = canvas.clientWidth;
    const height = canvas.clientHeight;
    if (!width || !height) return;
    const pixelRatio = Math.min(window.devicePixelRatio || 1, 2);
    canvas.width = width * pixelRatio; canvas.height = height * pixelRatio;
    ctx.setTransform(pixelRatio, 0, 0, pixelRatio, 0, 0);
    const styles = getComputedStyle(document.documentElement);
    const color = (key) => styles.getPropertyValue(key).trim();
    const keys = series.filter((key) => chartToggles[key] !== false);
    const high = Math.ceil(Math.max(4, ...data.flatMap((point) => keys.map((key) => point[key]))) / 4) * 4;
    const top = 16, left = 30, right = width - 16, bottom = height - 31;
    const x = (i) => left + (right - left) * i / Math.max(1, data.length - 1);
    const y = (value) => bottom - (bottom - top) * value / high;
    xPositions = data.map((_, i) => x(i));
    ctx.font = "10px 'Segoe UI', sans-serif";
    ctx.lineWidth = 1;
    for (let i = 0; i <= 4; i++) {
      const value = high * i / 4;
      ctx.strokeStyle = color("--border");
      ctx.beginPath(); ctx.moveTo(left, y(value)); ctx.lineTo(right, y(value)); ctx.stroke();
      ctx.fillStyle = color("--faint"); ctx.textAlign = "right";
      ctx.fillText(String(value), left - 8, y(value) + 3);
    }
    ctx.textAlign = "center";
    ctx.fillStyle = color("--faint");
    const step = width < 375 ? Math.ceil(data.length / 4) : Math.ceil(data.length / 7);
    data.forEach((point, i) => {
      if (i % step === 0 || i === data.length - 1) ctx.fillText(labelDate(point.date), x(i), height - 10);
    });
    keys.forEach((key, seriesIndex) => {
      const shade = color(chartLabels[key][1]);
      if (seriesIndex === 0) {
        const fill = ctx.createLinearGradient(0, top, 0, bottom);
        fill.addColorStop(0, shade + "38"); fill.addColorStop(1, shade + "00");
        ctx.beginPath(); ctx.moveTo(left, bottom);
        data.forEach((point, i) => ctx.lineTo(x(i), y(point[key])));
        ctx.lineTo(right, bottom); ctx.closePath(); ctx.fillStyle = fill; ctx.fill();
      }
      ctx.beginPath();
      data.forEach((point, i) => (i ? ctx.lineTo(x(i), y(point[key])) : ctx.moveTo(x(i), y(point[key]))));
      ctx.strokeStyle = shade; ctx.lineWidth = 2.1; ctx.lineJoin = "round"; ctx.stroke();
      data.forEach((point, i) => {
        if (i !== active && (data.length > 8 || width < 360)) return;
        ctx.beginPath(); ctx.arc(x(i), y(point[key]), i === active ? 4.25 : 2.25, 0, Math.PI * 2);
        ctx.fillStyle = shade; ctx.fill();
      });
    });
    if (active >= 0) {
      ctx.strokeStyle = color("--faint"); ctx.lineWidth = .7; ctx.setLineDash([3, 3]);
      ctx.beginPath(); ctx.moveTo(x(active), top); ctx.lineTo(x(active), bottom); ctx.stroke(); ctx.setLineDash([]);
      tip.textContent = [labelDate(data[active].date), ...keys.map((key) => chartLabels[key][0] + " " + data[active][key])].join(" · ");
      tip.hidden = false;
    } else tip.hidden = true;
  }
  canvas.addEventListener("pointermove", (event) => {
    const point = event.clientX - canvas.getBoundingClientRect().left;
    let nearest = 0;
    xPositions.forEach((pos, i) => { if (Math.abs(pos - point) < Math.abs(xPositions[nearest] - point)) nearest = i; });
    if (nearest !== active) { active = nearest; draw(); }
  });
  canvas.addEventListener("pointerleave", () => { active = -1; draw(); });
  canvas.addEventListener("blur", () => { active = -1; draw(); });
  canvas.addEventListener("keydown", (event) => {
    if (!["ArrowLeft", "ArrowRight"].includes(event.key)) return;
    event.preventDefault();
    active = active < 0 ? 0 : Math.max(0, Math.min(data.length - 1, active + (event.key === "ArrowLeft" ? -1 : 1)));
    draw();
  });
  chartObserver = new ResizeObserver(draw);
  chartObserver.observe(canvas);
  draw();
}

function riskPanel() {
  const stats = summary();
  return `<section class="panel">${panelHeader("Risk distribution", "Payment scores by severity")}
    <div class="risk-layout">
      <div class="donut" id="risk-donut" aria-hidden="true"><div><strong>${int.format(stats.total)}</strong><small>payments</small></div></div>
      <div class="risk-legend">${severityOrder.map((level) => `<button type="button" data-action="risk-filter" data-level="${level}">
        <i class="legend-dot ${level.toLowerCase()}"></i>${level}<strong>${stats.risk[level]}</strong></button>`).join("")}</div>
    </div>
  </section>`;
}
function drawDonut() {
  const ring = $("#risk-donut");
  if (!ring) return;
  const stats = summary();
  let offset = 0;
  const colours = ["--red", "--amber", "--cyan", "--mint"];
  if (!stats.total) return;
  const stops = severityOrder.flatMap((name, i) => {
    if (!stats.risk[name]) return [];
    const start = offset;
    offset += stats.risk[name] / stats.total * 100;
    return [`var(${colours[i]}) ${start.toFixed(2)}% ${offset.toFixed(2)}%`];
  });
  ring.style.backgroundImage = `conic-gradient(${stops.join(", ")})`;
}

function overview() {
  const stats = summary();
  const cases = inWindow(state.data.incidents).filter((item) => !closed(item)).sort(triage).slice(0, 5);
  const events = inWindow(state.data.events).filter((item) => item.detected).sort(recent).slice(0, 5);
  return heading({ controls: routeBtn("/simulation", "Simulation Lab") }) + `
    <div class="cards">
      ${kpi("Transactions analysed", int.format(stats.total), "Synthetic payment records", "", "⇄")}
      ${kpi("Suspicious transactions", int.format(stats.suspicious), "Risk score 45 or above", "watch", "◎")}
      ${kpi("Critical threats", int.format(stats.critical), "Open critical incidents", "risk", "◈")}
      ${kpi("Financial exposure", money(stats.exposure), "Uncleared suspicious payments", "good", "£")}
    </div>
    <div class="columns">${trendPanel("Detection activity", "Daily payment and cyber detections", ["fraud", "threats"])}${riskPanel()}</div>
    <div class="panel inline-stats" aria-label="Security outcomes">
      ${[["Active incidents", stats.active], ["Resolved incidents", stats.resolved], ["Compromised account indicators", stats.compromised],
        ["Authentication anomalies", stats.auth], ["Simulated fraud prevented", money(stats.prevented)]]
        .map(([title, value]) => `<div><small>${esc(title)}</small><strong>${esc(value)}</strong></div>`).join("")}
    </div>
    <div class="columns">
      <section class="panel">${panelHeader("Priority incidents", "Open cases ordered by severity", routeBtn("/incidents", "View incidents →"))}
        ${dataTable(["Incident", "Severity", "System", "Status"], cases.map((item) =>
          [detailBtn("incident", item.id, item.title), severity(item.severity), esc(item.system), statusPill(item.status)]))}
      </section>
      <section class="panel">${panelHeader("Security event feed", "Recently detected synthetic signals", routeBtn("/threats", "View feed →"))}
        ${events.length ? `<ul class="feed">${events.map((item) => `<li><i class="legend-dot ${item.severity.toLowerCase()}"></i>
          <div>${detailBtn("event", item.id, item.title)}<small>${esc(item.system)}</small></div>
          <time datetime="${esc(item.time)}">${labelDate(item.time)}<br>${labelTime(item.time)}</time></li>`).join("")}</ul>`
          : '<p class="empty">No detected events in this period.</p>'}
      </section>
    </div>`;
}

const paymentColumns = ["Payment", "Beneficiary / account", "Timestamp (UTC)", "Amount", "Risk", "Decision"];
const caseColumns = ["Incident", "Severity", "Affected system", "Owner", "Status", "Opened (UTC)"];
const eventColumns = ["Event", "Severity", "System", "Account", "Timestamp (UTC)"];
const tableViews = {
  "/fraud": {
    title: "Suspicious payment queue", sub: "Payments scoring 45 or above",
    records: () => inWindow(state.data.transactions).filter((item) => item.score >= 45),
    headers: paymentColumns, row: paymentRow, options: () => ["Unreviewed", ...state.decisions],
  },
  "/transactions": {
    title: "Transaction ledger", sub: "All synthetic payments in this period",
    records: () => inWindow(state.data.transactions), headers: paymentColumns,
    row: paymentRow, options: () => ["Unreviewed", ...state.decisions],
  },
  "/threats": {
    title: "Security telemetry", sub: "Alert decisions include the evaluated thresholds",
    records: () => inWindow(state.data.events), headers: eventColumns,
    row: eventRow, options: () => ["Detected", "Below threshold"],
  },
  "/incidents": {
    title: "Incident queue", sub: "Includes open and closed investigations",
    records: () => inWindow(state.data.incidents), headers: caseColumns,
    row: caseRow, options: () => Object.keys(state.transitions),
  },
  "/identity": {
    title: "Authentication and access log", sub: "Synthetic login and privilege signals",
    records: () => inWindow(state.data.events).filter((item) => ["credential_failures", "unfamiliar_login", "privilege"].includes(item.kind)),
    headers: eventColumns, row: eventRow, options: () => ["Detected", "Below threshold"],
  },
  "/audit": {
    title: "Workspace audit trail", sub: "Session, investigation and simulation actions",
    records: () => inWindow(state.data.audit),
    headers: ["Timestamp (UTC)", "Actor", "Action", "Record", "Detail"],
    row: (item) => [esc(labelStamp(item.time)), esc(item.actor), esc(item.action), esc(item.entity), esc(item.detail)],
  },
};

function paymentRow(item) {
  return [detailBtn("payment", item.id), `${esc(item.payee)}<br><small class="muted">${esc(item.account)} · ${esc(item.country)}</small>`,
    esc(labelStamp(item.time)), esc(money(item.pence, true)), severity(item.severity) + " " + esc(item.score), statusPill(item.decision)];
}
function caseRow(item) {
  return [`${detailBtn("incident", item.id, item.title)}<br><small class="muted mono">${esc(item.id)}</small>`,
    severity(item.severity), esc(item.system), esc(item.assignee), statusPill(item.status), esc(labelStamp(item.time))];
}
function eventRow(item) {
  return [`${detailBtn("event", item.id, item.title)}<br><small class="muted mono">${esc(item.id)}</small>`,
    item.detected ? severity(item.severity) : pill("Below threshold"), esc(item.system), esc(item.account), esc(labelStamp(item.time))];
}

function filters() {
  if (!tableFilters.has(page)) {
    const selected = page === "/fraud" ? new URLSearchParams(location.search).get("severity") : "";
    tableFilters.set(page, { severity: severityOrder.includes(selected) ? selected : "", status: "",
      query: "", sort: ["/fraud", "/incidents"].includes(page) ? "risk" : "recent", index: 0 });
  }
  return tableFilters.get(page);
}
function selectOptions(options, selected) {
  return options.map(([value, label]) => `<option value="${esc(value)}" ${value === selected ? "selected" : ""}>${esc(label)}</option>`).join("");
}
function choiceFilter(key, title, choices, selected) {
  return `<label class="sr-only" for="filter-${key}">${esc(title)}</label><select id="filter-${key}" data-filter="${key}">
    ${selectOptions(choices, selected)}</select>`;
}
function tablePanel() {
  const config = tableViews[page];
  const f = filters();
  return `<section class="panel">${panelHeader(config.title, config.sub)}
    <div class="filters">
      <label class="sr-only" for="filter-query">Search ${esc(config.title)}</label>
      <input id="filter-query" type="search" value="${esc(f.query)}" data-filter="query" placeholder="Search records…">
      ${page !== "/audit" ? choiceFilter("severity", "Severity", [["", "All severities"], ...severityOrder.map((name) => [name, name])], f.severity) : ""}
      ${config.options ? choiceFilter("status", "Status or decision", [["", "All statuses"], ...config.options().map((name) => [name, name])], f.status) : ""}
      ${choiceFilter("sort", "Sort order", [["recent", "Most recent"], ["oldest", "Oldest first"], ...(page === "/audit" ? [] : [["risk", "Highest risk"]])], f.sort)}
    </div><div id="filtered-table"></div>
  </section>`;
}
function applyFilters() {
  const area = $("#filtered-table");
  if (!area) return;
  const config = tableViews[page];
  const f = filters();
  const needle = f.query.trim().toLowerCase();
  const rows = config.records().filter((item) => {
    const status = item.decision || item.status || (item.detected ? "Detected" : "Below threshold");
    const searchable = [item.id, item.title, item.payee, item.account, item.country, item.system, item.actor,
      item.action, item.detail, item.entity, item.assignee, item.severity, status].join(" ").toLowerCase();
    return (!f.severity || item.severity === f.severity) && (!f.status || status === f.status) && searchable.includes(needle);
  });
  if (f.sort === "risk") rows.sort((a, b) => (b.score ?? 0) - (a.score ?? 0) || triage(a, b));
  else rows.sort(f.sort === "oldest" ? (a, b) => recent(b, a) : recent);
  const size = 12;
  f.index = Math.min(f.index, Math.max(0, Math.ceil(rows.length / size) - 1));
  const start = f.index * size;
  area.innerHTML = dataTable(config.headers, rows.slice(start, start + size).map(config.row)) + `
    <div class="pagination"><span role="status">${rows.length ? `${start + 1}–${Math.min(start + size, rows.length)} of ${rows.length}` : "0 records"}</span>
      <span><button class="button" type="button" data-action="table-page" data-step="-1" ${start ? "" : "disabled"}>Previous</button>
        <button class="button" type="button" data-action="table-page" data-step="1" ${start + size < rows.length ? "" : "disabled"}>Next</button></span></div>`;
}

const loginPrompt = (message, label = "Sign in") =>
  `<div class="notice">${esc(message)} <button class="text-button" data-action="login" type="button">${esc(label)} →</button></div>`;
function fraud() {
  const stats = summary();
  return heading({ controls: routeBtn("/insights", "Risk methodology") }) + `<div class="cards">
    ${kpi("Suspicious payments", stats.suspicious, "Score 45 or above", "watch", "◎")}
    ${kpi("Exposure", money(stats.exposure), "Uncleared suspicious payments", "risk", "£")}
    ${kpi("Simulated fraud prevented", money(stats.prevented), "Rejected suspicious payments", "good", "✓")}
    ${kpi("Compromised account indicators", stats.compromised, "Correlated account signals", "", "⊙")}
  </div>` + tablePanel();
}
function transactions() { return heading() + tablePanel(); }
function threats() {
  const events = inWindow(state.data.events);
  return heading() + `<div class="cards">
    ${kpi("Events evaluated", events.length, "Synthetic observations", "", "⌁")}
    ${kpi("Alerts raised", events.filter((e) => e.detected).length, "Exceeded the rule threshold", "watch", "◈")}
    ${kpi("Critical alerts", events.filter((e) => e.detected && e.severity === "Critical").length, "Immediate review priority", "risk", "◇")}
    ${kpi("Below threshold", events.filter((e) => !e.detected).length, "Retained as context", "good", "✓")}
  </div>` + tablePanel();
}
function incidents() {
  const stats = summary();
  return heading({ controls: routeBtn("/simulation", "Run an exercise") }) + `<div class="cards">
    ${kpi("Active incidents", stats.active, "Open investigations", "", "◈")}
    ${kpi("Critical incidents", stats.critical, "Open critical cases", "risk", "◇")}
    ${kpi("Resolved incidents", stats.resolved, "Completed investigations", "good", "✓")}
    ${kpi("Mean time to resolve", stats.recovery === null ? "—" : stats.recovery + " min", "Simulated case history", "watch", "◷")}
  </div>` + tablePanel();
}
function identity() {
  const stats = summary();
  const events = inWindow(state.data.events);
  return heading({ controls: routeBtn("/settings", "Application access") }) + `<div class="cards">
    ${kpi("Authentication anomalies", stats.auth, "Detected identity signals", "watch", "⊙")}
    ${kpi("Suspicious sessions", events.filter((e) => e.detected && e.kind === "unfamiliar_login").length, "New device and location", "risk", "↗")}
    ${kpi("Privilege alerts", events.filter((e) => e.detected && e.kind === "privilege").length, "Elevations without approval", "", "⌁")}
    ${kpi("Correlated accounts", stats.compromised, "Payment and login signals", "watch", "◈")}
  </div>` + tablePanel();
}
function resilience() {
  const stats = summary();
  const percent = stats.active ? Math.round(stats.assigned / stats.active * 100) : null;
  return heading() + `<div class="cards">
      ${kpi("Service disruption", stats.downtime + " min", "Recorded simulation impact", "watch", "◷")}
      ${kpi("Mean time to resolve", stats.recovery === null ? "—" : stats.recovery + " min", "Resolved synthetic cases", "", "↺")}
      ${kpi("Response readiness", percent === null ? "—" : percent + "%", "Open cases with an assigned analyst", "good", "✓")}
      ${kpi("Financial exposure", money(stats.exposure), "Uncleared suspicious payments", "risk", "£")}
    </div>
    <div class="columns">${trendPanel("Incident trend", "Daily cases opened in the simulation", ["incidents"])}
      <section class="panel">${panelHeader("Third-party risk", "Synthetic dependency impact")}
        <div class="panel-body stack">${stats.services.filter((s) => s.provider !== "Bank-operated").map((service) =>
          `<div><strong>${esc(service.provider)}</strong> ${pill(service.downtime > service.target ? "Tolerance exceeded" : "Within demo tolerance",
          service.downtime > service.target ? "high" : "low")}<p class="muted">${esc(service.name)} · ${service.downtime} min recorded downtime</p></div>`).join("")}</div>
      </section></div>
    <section class="panel">${panelHeader("Service availability", "Simulated uptime and disruption windows")}
      ${dataTable(["Service", "Supplier", "Availability", "Disruption", "Demo tolerance", "Cases"], stats.services.map((service) =>
        [esc(service.name), esc(service.provider), esc(service.availability.toFixed(2) + "%"), service.downtime + " min",
          service.target + " min", service.cases]))}</section>
    <h2 class="section-title framework-title">Educational references</h2>
    <div class="resource-grid">
      <article class="panel scenario"><h3>NIST Cybersecurity Framework 2.0</h3><p class="muted">Govern, identify, protect, detect, respond and recover.</p>
        <a href="https://www.nist.gov/cyberframework" rel="noopener noreferrer" target="_blank">NIST framework ↗</a></article>
      <article class="panel scenario"><h3>NCSC Cyber Assessment Framework</h3><p class="muted">Response and recovery planning for essential functions.</p>
        <a href="https://www.ncsc.gov.uk/collection/cyber-assessment-framework/caf-objective-d/principle-d1-response-and-recovery-planning" rel="noopener noreferrer" target="_blank">NCSC Principle D1 ↗</a></article>
      <article class="panel scenario"><h3>Financial services resilience</h3><p class="muted">Explore impact tolerances and scenario testing for important services.</p>
        <a href="https://www.bankofengland.co.uk/prudential-regulation/publication/2021/march/operational-resilience-impact-tolerances-for-important-business-services-ss" rel="noopener noreferrer" target="_blank">PRA supervisory statement ↗</a></article>
    </div>
    <p class="muted">Educational demonstration. Demo thresholds are exploratory and carry no compliance certification.</p>`;
}

function insights() {
  const payments = inWindow(state.data.transactions);
  const correlations = inWindow(state.data.incidents).filter((item) => item.category === "Correlated").sort(triage);
  const outliers = payments.filter((item) => item.anomaly !== null).sort((a, b) => b.anomaly - a.anomaly);
  const frequency = new Map();
  payments.forEach((p) => p.reasons.forEach((r) => frequency.set(r.label, (frequency.get(r.label) || 0) + 1)));
  const rules = [...frequency.entries()].sort((a, b) => b[1] - a[1]);
  return heading() + `<div class="columns">
      <section class="panel">${panelHeader("Account and payment correlations", "Events linked in time on the same synthetic account")}
        ${dataTable(["Case", "Risk", "Account", "Sources"], correlations.map((item) =>
          [detailBtn("incident", item.id, item.title), severity(item.severity), esc(item.account), item.evidence.length]),
          "No linked authentication and payment incidents in this period.")}</section>
      <section class="panel">${panelHeader("Detection methodology", "Local, explainable scoring")}
        <div class="panel-body stack"><div><strong>Rule-based risk</strong><p class="muted">Payments start at five points. Evidence adds weighted indicators and the score is capped at 100. High and critical payments open cases.</p></div>
          <div><strong>Statistical anomaly indicator</strong><p class="muted">Median absolute deviation compares a payment with the same account's preceding 14 days. The statistic uses at least five earlier payments.</p></div></div>
      </section></div>
    <div class="columns">
      <section class="panel">${panelHeader("Payment outliers", "Robust deviations above historical account spending")}
        ${dataTable(["Payment", "Amount", "Account median", "Robust deviations"], outliers.slice(0, 10).map((item) =>
          [detailBtn("payment", item.id), esc(money(item.pence, true)), esc(money(item.median_pence, true)), esc(item.anomaly)]))}</section>
      <section class="panel">${panelHeader("Most frequent risk signals")}
        ${dataTable(["Signal", "Payments"], rules.map(([title, count]) => [esc(title), count]))}</section>
    </div>`;
}

function simulation() {
  return heading({ dates: false }) + `
    ${!state.user ? loginPrompt("Open a private demo workspace to run or reset scenarios.", "Access demo workspace") : ""}
    <div class="scenario-grid">${Object.entries(state.scenarios).map(([slug, [name, description]]) => `<article class="panel scenario">
      <span class="legend-dot medium" aria-hidden="true"></span><h2>${esc(name)}</h2><p class="muted">${esc(description)}</p>
      <button class="button" type="button" data-action="simulate" data-scenario="${esc(slug)}">Run scenario →</button></article>`).join("")}</div>
    <section class="panel">${panelHeader("Simulation history", "Exercises run in this workspace",
      '<button class="button danger" type="button" data-action="reset">Reset demo</button>')}
      ${dataTable(["Scenario", "Time (UTC)", "Payments", "Events", "Incidents"], [...state.data.runs].reverse().map((item) =>
        [esc(state.scenarios[item.scenario][0]), esc(labelStamp(item.time)), item.transactions.length, item.events.length,
          item.incidents.map((id) => detailBtn("incident", id)).join(" · ")]), "Run a scenario to see its generated evidence here.")}</section>`;
}
function auditPage() {
  return heading() + (state.user ? tablePanel() : loginPrompt("Audit logs belong to your private workspace."));
}
function statusPage() {
  const properties = statusResult || [
    ["Application health", "/health", "Checking"], ["Application readiness", "/ready", "Checking"], ["Metrics", "/metrics", "Checking"],
  ];
  return heading({ dates: false, controls: '<button class="button" data-action="check-status" type="button">Check again</button>' }) + `
    <div class="resource-grid">${properties.map(([title, path, result]) => `<article class="panel scenario">
      <h2>${esc(title)}</h2>${pill(result, result === "Available" ? "low" : result === "Unavailable" ? "critical" : "neutral")}
      <a class="mono" href="${esc(path)}" target="_blank" rel="noopener noreferrer">${esc(path)} ↗</a></article>`).join("")}</div>
    <section class="panel">${panelHeader("Compatibility endpoints", "Original read-only application interfaces")}
      <div class="panel-body stack">${["/api/transactions", "/api/balance"].map((path) => `<a class="mono" href="${path}" target="_blank" rel="noopener noreferrer">${path} ↗</a>`).join("")}
      <p class="muted">These endpoints retain the original public sample data. Workspace decisions and simulations use separate authenticated endpoints.</p></div></section>`;
}
async function checkStatus() {
  statusResult = null;
  if (page === "/status") render();
  const checks = [["Application health", "/health"], ["Application readiness", "/ready"], ["Metrics", "/metrics"]];
  statusResult = await Promise.all(checks.map(async ([title, path]) => {
    try {
      const response = await fetch(path, { cache: "no-store" });
      return [title, path, response.ok ? "Available" : "Unavailable"];
    } catch { return [title, path, "Unavailable"]; }
  }));
  if (page === "/status") render();
}
function settings() {
  const user = state.user;
  return heading({ dates: false }) + `<div class="columns">
    <section class="panel">${panelHeader("Workspace identity")}
      <div class="panel-body">${user ? customFields([["Username", user.username], ["Role", user.role],
        ["Session expiry", labelStamp(new Date(state.expires * 1000).toISOString())]]) +
        '<button type="button" class="button" data-action="logout">Sign out</button>' : loginPrompt("Sign in to manage your private workspace.")}</div>
    </section>
    <section class="panel">${panelHeader("Appearance", "Saved in this browser")}
      <div class="panel-body form-inline"><button type="button" class="button ${readTheme() === "dark" ? "primary" : ""}" data-action="set-theme" data-theme="dark" aria-pressed="${readTheme() === "dark"}">Dark</button>
        <button type="button" class="button ${readTheme() === "light" ? "primary" : ""}" data-action="set-theme" data-theme="light" aria-pressed="${readTheme() === "light"}">Light</button></div>
    </section></div>
    ${user?.role === "Security Administrator" ? `<section class="panel">${panelHeader("Demo operator directory", "Manage active sessions for analyst accounts on this replica",
      '<button type="button" class="button" data-action="refresh-operators">Refresh</button>')}
      ${operatorResult ? dataTable(["Username", "Role", "Created (UTC)", "Actions"], operatorResult.map((item) =>
        [esc(item.username), esc(item.role), esc(labelStamp(item.created)), item.role === "Security Analyst" ?
          `<button type="button" class="button danger" data-action="revoke" data-id="${esc(item.username)}">Revoke sessions</button>` : "—"])) :
        '<p class="empty">Loading operator directory…</p>'}</section>` : ""}
    <p class="muted setting-note">The demo workspace is stored on the serving instance. Use synthetic data in investigation notes.</p>`;
}
async function loadOperators() {
  try {
    const response = await send("/api/workspace/operators");
    if (state?.user?.role === "Security Administrator") operatorResult = response.operators;
    if (page === "/settings") render();
  } catch (error) { showToast(error.message, true); }
}

const layouts = {
  "/": overview, "/fraud": fraud, "/transactions": transactions, "/threats": threats, "/incidents": incidents,
  "/identity": identity, "/resilience": resilience, "/insights": insights, "/simulation": simulation,
  "/audit": auditPage, "/status": statusPage, "/settings": settings,
};
function render() {
  chartObserver?.disconnect();
  $("#navigation").innerHTML = nav.map(([group, entries]) => `<div><span class="nav-heading">${group}</span>
    ${entries.map(([path, title, icon]) => `<a data-nav href="${path}" aria-label="${title}" title="${title}"
      class="nav-link" ${path === page ? 'aria-current="page"' : ""}><span class="nav-icon" aria-hidden="true">${icon}</span>
      <span class="nav-label">${title}</span></a>`).join("")}</div>`).join("");
  $("#breadcrumb").innerHTML = `Security Operations <span aria-hidden="true">/</span> ${esc(paths.get(page))}`;
  const user = state?.user;
  $("#account").innerHTML = user ?
    `<a href="/settings" class="button account-button" data-nav title="${esc(user.role)}"><span class="avatar" aria-hidden="true">${esc(user.username[0])}</span>${esc(user.username)}</a>` :
    '<button class="button" type="button" data-action="login">Sign in</button>';
  if (!state) return;
  main.innerHTML = layouts[page]();
  applyFilters();
  bindChart();
  drawDonut();
}

function showDialog(title, subtitle, markup) {
  modal.innerHTML = `<div class="dialog-head"><div><h2 id="dialog-title">${esc(title)}</h2>
    ${subtitle ? `<p class="muted">${esc(subtitle)}</p>` : ""}</div>
    <button type="button" class="icon-button" data-action="close-dialog" aria-label="Close dialog">×</button></div>
    <div class="dialog-body">${markup}</div>`;
  if (!modal.open) modal.showModal();
  const firstField = $("input, textarea, select", modal);
  (firstField || $("button", modal)).focus();
}

function authDialog(mode = "login") {
  const create = mode === "register";
  showDialog(create ? "Create a private demo workspace" : "Sign in to FinGuard",
    create ? "Your account will have the Security Analyst role." : "Access your private findings and simulations.",
    `<form class="form-grid" data-submit="auth" data-mode="${mode}">
      <label class="field">Username<input name="username" type="text" maxlength="32" autocomplete="username" required></label>
      <label class="field">Passphrase<input name="password" type="password" minlength="${create ? "12" : "1"}" maxlength="128"
        autocomplete="${create ? "new-password" : "current-password"}" required></label>
      ${create ? '<p class="muted">Use a demo-only passphrase of at least 12 characters.</p>' : ""}
      <p class="error" role="alert" hidden></p>
      <div class="form-inline"><button type="submit" class="button primary">${create ? "Create workspace" : "Sign in"}</button>
      <button class="text-button" type="button" data-action="auth-mode" data-mode="${create ? "login" : "register"}">${create ? "Use an existing account" : "Create analyst workspace"}</button></div>
    </form>`);
}

function findRecord(kind, id) {
  const key = { payment: "transactions", event: "events", incident: "incidents" }[kind];
  return key && state.data[key].find((item) => item.id === id);
}
function signalName(name) {
  return name.replaceAll("_", " ").replace(/^./, (c) => c.toUpperCase());
}
function displaySignal(value) {
  return typeof value === "boolean" ? (value ? "Yes" : "No") : value;
}
function detail(kind, id) {
  const item = findRecord(kind, id);
  if (!item) { showToast("This record is unavailable in your workspace.", true); return; }

  if (kind === "payment") {
    const factors = item.reasons.length ? item.reasons.map((reason) =>
      `<li><strong>${esc(reason.label)} <span class="mono">+${reason.points}</span></strong><br><span class="muted">${esc(reason.evidence)}</span></li>`).join("")
      : '<li class="muted">No risk rule triggered. The payment retained its five-point starting score.</li>';
    showDialog(item.id + " · payment review", item.payee, customFields([
      ["Amount", money(item.pence, true)], ["Account", item.account], ["Destination", item.country],
      ["Time (UTC)", labelStamp(item.time)], ["Risk score", item.score + " / 100 · " + item.severity], ["Decision", item.decision],
    ]) + `<section><h3>Explainable risk signals</h3><ul>${factors}</ul><p class="muted">Account median ${esc(money(item.median_pence, true))}
       across ${item.prior_count} preceding payment records.</p></section>
      ${item.incident ? `<section><h3>Linked incident</h3>${detailBtn("incident", item.incident)}</section>` : ""}
      ${state.user ? `<form class="form-inline" data-submit="payment" data-id="${esc(item.id)}">
        <label class="field">Simulated decision<select name="decision">${selectOptions(state.decisions.map((d) => [d, d]), item.decision)}</select></label>
        <button class="button primary" type="submit">Record decision</button></form>` :
        loginPrompt("Sign in to record a simulated decision.")}`);
    return;
  }
  if (kind === "event") {
    showDialog(item.title, item.id + " · synthetic cyber telemetry", customFields([
      ["Affected system", item.system], ["Synthetic account", item.account],
      ["Time (UTC)", labelStamp(item.time)], ["Source address", item.address],
      ["Detection", item.detected ? item.severity + " alert" : "Below threshold"],
    ]) + `<section><h3>Detection reason</h3><p>${esc(item.explanation)}</p></section>
       <section><h3>Observed evidence</h3>${customFields(Object.entries(item.signals).map(([key, value]) => [signalName(key), displaySignal(value)]))}</section>
       <section><h3>Recommended response</h3><p>${esc(item.remediation)}</p></section>`);
    return;
  }

  const proof = item.evidence.map((record) => detailBtn(record.startsWith("TX-") ? "payment" : "event", record)).join(" · ");
  const notes = item.notes.length ? `<ul>${item.notes.map((note) =>
    `<li><small class="muted">${esc(note.actor)} · ${esc(labelStamp(note.time))}</small><br>${esc(note.text)}</li>`).join("")}</ul>`
    : '<p class="muted">No investigation notes yet.</p>';
  const timeline = `<ul class="timeline">${item.timeline.map((entry) => `<li>
    <div><strong>${esc(entry.action)}</strong><small>${esc(labelStamp(entry.time))}</small></div>
    <div>${esc(entry.detail)}<small>${esc(entry.actor)}</small></div></li>`).join("")}</ul>`;

  const actions = state.user ? `
    <form class="form-inline" data-submit="incident" data-id="${esc(item.id)}">
      <label class="field">Change status<select name="status" required><option value="">Choose status</option>
        ${selectOptions(state.transitions[item.status].map((s) => [s, s === "Contained" ? "Contained (simulation)" : s]), "")}</select></label>
      <button class="button primary" type="submit">Update status</button></form>
    <form class="form-inline" data-submit="incident" data-id="${esc(item.id)}">
      <label class="field">Assign analyst<select name="assignee">
        ${selectOptions([...state.assignees.map((a) => [a, a]), [state.user.username, "Assign to me"]],
          item.assignee)}</select></label>
      <button class="button" type="submit">Update assignee</button></form>` : loginPrompt("Sign in to investigate and update this case.");
  showDialog(item.title, item.id + " · " + item.category + " detection", customFields([
    ["Severity", item.severity], ["Status", item.status], ["Affected system", item.system],
    ["Time (UTC)", labelStamp(item.time)], ["Assigned analyst", item.assignee], ["Account", item.account],
  ]) + `
    <section><h3>Detection reason</h3><p>${esc(item.reason)}</p></section>
    <section><h3>Supporting evidence</h3><p>${proof}</p></section>
    <section><h3>Recommended remediation</h3><p>${esc(item.remediation)}</p></section>
    <section class="stack">${actions}</section>
    <section><h3>Investigation notes</h3>${notes}
      ${state.user ? `<form class="form-grid" data-submit="incident" data-id="${esc(item.id)}">
        <label class="field">Add a synthetic investigation note<textarea name="note" placeholder="Record what you verified…" maxlength="500" required></textarea></label>
        <div><button class="button" type="submit">Save note</button></div></form>` : ""}</section>
    <section><h3>Incident timeline</h3>${timeline}</section>`);
}

function jumpDialog() {
  showDialog("Search workspace", "", '<label class="field">Search pages and records<input id="jump-query" type="search" placeholder="e.g. payments, INC-1041, ransomware"></label><div id="jump-results" class="jump-results"></div>');
  $("#jump-query").focus();
  searchResults();
}
function searchResults() {
  const query = $("#jump-query").value.trim().toLowerCase();
  const views = [...paths].filter(([, title]) => title.toLowerCase().includes(query)).slice(0, query ? 5 : 7);
  const records = query ? [
    ...state.data.incidents.map((r) => ["incident", r, r.title]),
    ...state.data.transactions.map((r) => ["payment", r, r.payee]),
    ...state.data.events.map((r) => ["event", r, r.title]),
  ].filter(([, r, title]) => `${r.id} ${title} ${r.account}`.toLowerCase().includes(query)).slice(0, 9) : [];
  $("#jump-results").innerHTML = views.map(([url, title]) =>
    `<button type="button" data-action="jump-page" data-path="${url}">${esc(title)}<small class="muted">Page</small></button>`).join("") +
    records.map(([kind, r, title]) => `<button type="button" data-action="detail" data-type="${kind}" data-id="${esc(r.id)}">
      ${esc(title)}<small class="muted">${esc(r.id)}</small></button>`).join("") +
    (!views.length && !records.length ? '<p class="muted">No matching pages or records.</p>' : "");
}

function needAccount() {
  if (state?.user) return true;
  authDialog();
  return false;
}

async function mutate(button, callback) {
  if (button?.disabled) return;
  if (button) button.disabled = true;
  try {
    await callback();
  } catch (error) {
    if (error.status === 401) {
      try { await reload(); } catch { /* retain the error message */ }
      authDialog();
    }
    const inline = button?.closest("form")?.querySelector(".error");
    if (inline) { inline.textContent = error.message; inline.hidden = false; }
    else showToast(error.message, true);
  } finally {
    if (button) button.disabled = false;
  }
}

function syncSidebar() {
  const compact = matchMedia("(max-width: 920px)").matches;
  $("#menu").setAttribute("aria-expanded", compact ? String(shell.classList.contains("mobile-open")) :
    String(!shell.classList.contains("sidebar-collapsed")));
}
matchMedia("(max-width: 920px)").addEventListener("change", syncSidebar);
$("#menu").addEventListener("click", () => {
  shell.classList.toggle(matchMedia("(max-width: 920px)").matches ? "mobile-open" : "sidebar-collapsed");
  syncSidebar();
});
syncSidebar();
$("#theme").addEventListener("click", () => {
  setTheme(document.documentElement.dataset.theme === "dark" ? "light" : "dark");
  render();
  $("#theme").focus();
});
$("#jump").addEventListener("click", () => { if (state) jumpDialog(); });
document.addEventListener("keydown", (event) => {
  if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === "k") {
    event.preventDefault();
    if (state) jumpDialog();
  }
});
document.addEventListener("input", (event) => {
  if (event.target.id === "jump-query") searchResults();
  if (event.target.dataset.filter === "query") {
    Object.assign(filters(), { query: event.target.value, index: 0 });
    applyFilters();
  }
});
document.addEventListener("change", (event) => {
  if (event.target.id === "days") {
    days = Number(event.target.value);
    render();
    $("#days")?.focus();
  }
  const key = event.target.dataset.filter;
  if (["severity", "status", "sort"].includes(key)) {
    Object.assign(filters(), { [key]: event.target.value, index: 0 });
    applyFilters();
  }
});

document.addEventListener("submit", (event) => {
  const form = event.target.closest("form[data-submit]");
  if (!form) return;
  event.preventDefault();
  const payload = Object.fromEntries(new FormData(form));
  const button = form.querySelector("button[type=submit]");
  const type = form.dataset.submit;
  mutate(button, async () => {
    if (type === "auth") {
      await send("/api/workspace/" + form.dataset.mode, "POST", payload);
      modal.close();
      operatorResult = null;
      await reload();
      showToast(form.dataset.mode === "register" ? "Private analyst workspace created." : "Signed in.");
      if (page === "/settings" && state.user?.role === "Security Administrator") loadOperators();
      return;
    }
    if (!needAccount()) return;
    const kind = type === "payment" ? "transactions" : "incidents";
    await send(`/api/workspace/${kind}/${encodeURIComponent(form.dataset.id)}`, "PATCH", payload);
    await reload();
    detail(type, form.dataset.id);
    showToast(type === "payment" ? "Simulated decision recorded." : "Incident updated.");
  });
});

document.addEventListener("click", (event) => {
  const anchor = event.target.closest("a[data-nav], a.brand");
  if (anchor && !event.metaKey && !event.ctrlKey && !event.shiftKey && event.button === 0) {
    event.preventDefault();
    navigate(anchor.pathname, anchor.search);
    return;
  }
  const button = event.target.closest("button[data-action]");
  if (!button) return;
  const action = button.dataset.action;
  switch (action) {
    case "login": authDialog(); break;
    case "auth-mode": authDialog(button.dataset.mode); break;
    case "close-dialog": modal.close(); break;
    case "detail": detail(button.dataset.type, button.dataset.id); break;
    case "jump-page": navigate(button.dataset.path); break;
    case "risk-filter":
      navigate(button.dataset.level === "Low" ? "/transactions" : "/fraud",
        button.dataset.level === "Low" ? "" : "?severity=" + encodeURIComponent(button.dataset.level));
      if (button.dataset.level === "Low") {
        Object.assign(filters(), { severity: "Low", index: 0 });
        render();
      }
      break;
    case "table-page": {
      const f = filters();
      f.index = Math.max(0, f.index + Number(button.dataset.step));
      applyFilters();
      $(`[data-step="${button.dataset.step}"]:not(:disabled)`)?.focus();
      break;
    }
    case "chart-series":
      chartToggles[button.dataset.key] = button.getAttribute("aria-pressed") === "false";
      render();
      $(`[data-key="${button.dataset.key}"]`)?.focus();
      break;
    case "set-theme":
      setTheme(button.dataset.theme); render(); $(`button[data-theme="${button.dataset.theme}"]`)?.focus(); break;
    case "check-status": checkStatus(); break;
    case "refresh-operators": loadOperators(); break;
    case "logout":
      mutate(button, async () => {
        await send("/api/workspace/logout", "POST");
        operatorResult = null;
        tableFilters.clear();
        await reload();
        showToast("Signed out.");
      });
      break;
    case "simulate":
      if (!needAccount()) break;
      mutate(button, async () => {
        const { run } = await send("/api/workspace/simulations", "POST", { scenario: button.dataset.scenario });
        await reload();
        if (run.incidents.length) detail("incident", run.incidents[0]);
        showToast(`Scenario evaluated. ${run.incidents.length} incident(s) opened.`);
      });
      break;
    case "reset":
      if (needAccount()) showDialog("Reset demo workspace?", "", '<p>This restores the synthetic baseline for your account and keeps your audit trail.</p><button class="button danger" type="button" data-action="confirm-reset">Reset workspace</button>');
      break;
    case "confirm-reset":
      mutate(button, async () => {
        await send("/api/workspace/reset", "POST", { confirm: true });
        modal.close();
        await reload();
        showToast("Demo workspace reset.");
      });
      break;
    case "revoke":
      showDialog("Revoke analyst sessions?", button.dataset.id,
        `<p>This signs the analyst out of FinGuard on this serving instance.</p>
          <button class="button danger" type="button" data-action="confirm-revoke" data-id="${esc(button.dataset.id)}">Revoke sessions</button>`);
      break;
    case "confirm-revoke":
      mutate(button, async () => {
        const response = await send(`/api/workspace/operators/${encodeURIComponent(button.dataset.id)}/revoke`, "POST");
        modal.close();
        await reload();
        await loadOperators();
        showToast(`Revoked ${response.revoked} session(s).`);
      });
      break;
  }
});

render();
reload().then(() => {
  if (page === "/status") checkStatus();
  if (page === "/settings" && state?.user?.role === "Security Administrator") loadOperators();
}).catch((error) => {
  main.innerHTML = '<p class="error" role="alert"></p>';
  $("p", main).textContent = "Could not load the workspace. " + error.message;
});
"""


def main():
    parser = argparse.ArgumentParser(description="FinGuard synthetic banking security console")
    commands = parser.add_subparsers(dest="command")
    provision = commands.add_parser("provision-user", help="Create a local demo identity")
    provision.add_argument("username", help="Demo username")
    provision.add_argument("--role", choices=("administrator", "analyst"), default="analyst")
    args = parser.parse_args()
    if args.command == "provision-user":
        password = getpass("Demo passphrase: ")
        if password != getpass("Confirm demo passphrase: "):
            parser.error("Passphrases did not match.")
        try:
            provision_user(args.username.strip().lower(), password,
                           ROLE_ADMIN if args.role == "administrator" else ROLE_ANALYST)
        except (ValueError, sqlite3.IntegrityError) as error:
            parser.error(str(error))
        print(f"Provisioned {args.role} demo identity.")
    else:
        app.run(host="0.0.0.0", port=int(os.environ.get("PORT", 8080)))


if __name__ == "__main__":
    main()
