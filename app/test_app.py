"""Regression tests for the standalone FinGuard console."""
import os
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

import_dir = tempfile.TemporaryDirectory()
os.environ["FINGUARD_DB"] = str(Path(import_dir.name) / "import.sqlite3")
import app as fin  # noqa: E402

JSON_HEADERS = {"X-FinGuard-Request": "1"}
DEMO_PASSPHRASE = "a test-only analyst passphrase"


class ConsoleTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        fin.app.config.update(TESTING=True, DATABASE=str(Path(self.directory.name) / "workspace.sqlite3"))
        fin.init_database()
        self.client = fin.app.test_client()

    def send(self, path, data=None, csrf=None, client=None, method="POST", **headers):
        request_headers = dict(JSON_HEADERS, **headers)
        if csrf:
            request_headers["X-FinGuard-CSRF"] = csrf
        return (client or self.client).open(path, method=method, json=data or {}, headers=request_headers)

    def signup(self, username="demo.alex", client=None):
        response = self.send("/api/workspace/register", {"username": username, "password": DEMO_PASSPHRASE}, client=client)
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json["user"]["role"], fin.ROLE_ANALYST)
        return response.json["csrf"]

    def workspace(self, client=None):
        return (client or self.client).get("/api/workspace").json

    def run_scenario(self, slug, csrf, client=None):
        response = self.send("/api/workspace/simulations", {"scenario": slug}, csrf, client=client)
        self.assertEqual(response.status_code, 200, response.text)
        return response.json["run"]

    def test_compatibility_contracts_and_metrics(self):
        self.assertEqual(self.client.get("/health").json, {"status": "healthy", "service": "finguard"})
        self.assertEqual(self.client.get("/ready").json, {"status": "ready", "service": "finguard"})
        self.assertEqual(self.client.get("/api/transactions").json, fin.SAMPLE_TRANSACTIONS)
        self.assertEqual(len(self.client.get("/api/transactions").json), 5)
        self.assertEqual(self.client.get("/api/balance").json, {"balance": 2669.5})
        root = self.client.get("/")
        self.assertEqual(root.status_code, 200)
        self.assertIn("Banking Fraud Intelligence", root.text)
        self.assertIn("script-src 'self'", root.headers["Content-Security-Policy"])
        self.assertEqual(root.headers["Cache-Control"], "no-store")
        for page in fin.PAGES:
            self.assertEqual(self.client.get("/" + page).status_code, 200, page)
        self.assertEqual(self.client.get("/assets/console.js").mimetype, "application/javascript")
        self.assertEqual(self.client.get("/assets/console.css").mimetype, "text/css")
        self.assertEqual(self.client.get("/unregistered").status_code, 404)
        metrics = self.client.get("/metrics")
        self.assertEqual(metrics.status_code, 200)
        for series in ('http_requests_total{endpoint="index",method="GET",status="200"}',
                       'http_request_duration_seconds_bucket{endpoint="health",le=',
                       "finguard_active_transactions 5.0", "finguard_account_balance 2669.5"):
            self.assertIn(series, metrics.text)

    def test_public_preview_and_private_mutations(self):
        initial = self.workspace()
        self.assertIsNone(initial["user"])
        self.assertEqual(initial["data"]["audit"], [])
        self.assertGreater(initial["summary"]["7"]["total"], 0)
        self.assertEqual(self.send("/api/workspace/simulations", {"scenario": "ransomware"}).status_code, 401)
        self.assertEqual(self.client.get("/api/workspace/operators").status_code, 401)
        self.assertEqual(self.send("/api/workspace/register",
                                   {"username": "demo.bad", "password": DEMO_PASSPHRASE, "role": fin.ROLE_ADMIN}).status_code, 400)
        self.assertEqual(self.send("/api/workspace/register",
                                   {"username": "admin", "password": DEMO_PASSPHRASE}).status_code, 400)
        csrf = self.signup()
        self.assertEqual(self.send("/api/workspace/simulations", {"scenario": "ransomware"}).status_code, 403)
        self.assertEqual(self.send("/api/workspace/simulations", {"scenario": "ransomware"}, csrf,
                                   Origin="https://outside.invalid").status_code, 403)
        self.assertEqual(self.send("/api/workspace/simulations", {"scenario": "ransomware"}, csrf,
                                   **{"Sec-Fetch-Site": "cross-site"}).status_code, 403)
        self.assertEqual(self.client.get("/api/workspace/operators").status_code, 403)

    def test_readiness_requires_workspace_schema(self):
        with fin.db(write=True) as conn:
            conn.execute("DROP TABLE users")
        self.assertEqual(self.client.get("/health").status_code, 200)
        self.assertEqual(self.client.get("/ready").status_code, 503)
        fin.init_database()
        self.assertEqual(self.client.get("/ready").status_code, 200)

    def test_session_cookie_sign_in_and_logout(self):
        self.signup()
        current = self.workspace()["csrf"]
        response = self.send("/api/workspace/logout", csrf=current)
        self.assertEqual(response.status_code, 200)
        self.assertIsNone(self.workspace()["user"])
        response = self.send("/api/workspace/login", {"username": "demo.alex", "password": DEMO_PASSPHRASE})
        self.assertEqual(response.status_code, 200)
        cookie = response.headers["Set-Cookie"]
        self.assertIn("HttpOnly", cookie)
        self.assertIn("SameSite=Strict", cookie)
        self.assertNotIn(current, cookie)
        with fin.app.test_request_context("/", base_url="http://finguard.local"):
            self.assertTrue(fin.cookie_secure())
        with fin.app.test_request_context("/", base_url="http://localhost:8080"):
            self.assertFalse(fin.cookie_secure())
        with fin.db() as conn:
            stored = conn.execute("SELECT password FROM users").fetchone()["password"]
            self.assertTrue(stored.startswith("scrypt:"))
            self.assertNotIn(DEMO_PASSPHRASE, stored)

    def test_simulation_correlates_same_account_and_enriches_metrics(self):
        csrf = self.signup()
        before = self.workspace()["summary"]["7"]
        run = self.run_scenario("account-takeover", csrf)
        content = self.workspace()
        payment = next(item for item in content["data"]["transactions"] if item["id"] == run["transactions"][0])
        incident = next(item for item in content["data"]["incidents"] if item["id"] == run["incidents"][0])
        self.assertEqual(payment["score"], 100)
        self.assertEqual(payment["related_events"], run["events"])
        self.assertEqual(incident["category"], "Correlated")
        self.assertEqual(incident["evidence"], run["transactions"] + run["events"])
        self.assertIn("Potential account takeover", [reason["label"] for reason in payment["reasons"]])
        self.assertGreater(content["summary"]["7"]["exposure"], before["exposure"])
        self.assertEqual(content["summary"]["7"]["total"], before["total"] + 1)

    def test_all_scenarios_return_traceable_alerts_or_payment_evidence(self):
        csrf = self.signup()
        for slug in fin.SCENARIOS:
            with self.subTest(scenario=slug):
                report = self.run_scenario(slug, csrf)
                self.assertTrue(report["incidents"])
                self.assertTrue(report["events"] or report["transactions"])
        history = self.workspace()["data"]
        self.assertEqual(len(history["runs"]), 7)
        self.assertEqual(history["audit"][-1]["action"], "Simulation run")

    def test_case_management_payment_decisions_and_reset(self):
        csrf = self.signup()
        run = self.run_scenario("app-fraud", csrf)
        path = "/api/workspace/incidents/" + run["incidents"][0]
        self.assertEqual(self.send(path, {"status": "Resolved"}, csrf, method="PATCH").status_code, 409)
        self.assertEqual(self.send(path, {"status": "Investigating"}, csrf, method="PATCH").json["incident"]["status"], "Investigating")
        self.assertEqual(self.send(path, {"assignee": "demo.alex"}, csrf, method="PATCH").json["incident"]["assignee"], "demo.alex")
        notes = self.send(path, {"note": "Customer intent checked in the simulation."}, csrf, method="PATCH").json["incident"]["notes"]
        self.assertEqual(notes[0]["actor"], "demo.alex")
        incident = self.send(path, {"status": "Contained"}, csrf, method="PATCH").json["incident"]
        self.assertEqual(incident["timeline"][-1]["action"], "Simulated containment")
        self.assertEqual(self.send(path, {"status": "Resolved"}, csrf, method="PATCH").json["incident"]["status"], "Resolved")
        payment_path = "/api/workspace/transactions/" + run["transactions"][0]
        for decision in fin.DECISIONS:
            decision_result = self.send(payment_path, {"decision": decision}, csrf, method="PATCH")
            self.assertEqual(decision_result.json["transaction"]["decision"], decision)
        self.assertGreater(self.workspace()["summary"]["7"]["prevented"], 0)
        self.assertEqual(self.send("/api/workspace/reset", {"confirm": False}, csrf).status_code, 400)
        self.assertEqual(self.send("/api/workspace/reset", {"confirm": True}, csrf).status_code, 200)
        self.assertEqual(self.workspace()["data"]["runs"], [])
        self.assertEqual(self.workspace()["data"]["audit"][-1]["action"], "Workspace reset")

    def test_private_workspaces_and_real_server_side_admin_revocation(self):
        alice = self.signup()
        bob = fin.app.test_client()
        bob_csrf = self.signup("demo.bob", bob)
        run = self.run_scenario("ransomware", alice)
        self.assertEqual(self.workspace(bob)["data"]["runs"], [])
        case = "/api/workspace/incidents/" + run["incidents"][0]
        self.assertEqual(self.send(case, {"note": "Cannot write to another workspace."}, bob_csrf, bob, "PATCH").status_code, 404)
        self.assertEqual(self.send("/api/workspace/operators/demo.bob/revoke", csrf=alice).status_code, 403)
        fin.provision_user("admin", "operator test passphrase only", fin.ROLE_ADMIN)
        admin = fin.app.test_client()
        session = self.send("/api/workspace/login", {"username": "admin", "password": "operator test passphrase only"}, client=admin)
        self.assertEqual(session.status_code, 200)
        self.assertEqual(session.json["user"]["role"], fin.ROLE_ADMIN)
        directory = admin.get("/api/workspace/operators").json["operators"]
        self.assertEqual({item["username"] for item in directory}, {"admin", "demo.alex", "demo.bob"})
        self.assertTrue(all("workspace" not in item and "password" not in item for item in directory))
        response = self.send("/api/workspace/operators/demo.bob/revoke", csrf=session.json["csrf"], client=admin)
        self.assertEqual(response.json["revoked"], 1)
        self.assertIsNone(self.workspace(bob)["user"])
        self.assertEqual(self.workspace()["user"]["username"], "demo.alex")
        self.assertEqual(self.workspace(admin)["data"]["audit"][-1]["action"], "Privileged session revocation")

    def test_sign_in_rate_limit(self):
        for _ in range(8):
            response = self.send("/api/workspace/login", {"username": "demo.missing", "password": "incorrect"})
            self.assertEqual(response.status_code, 401)
        response = self.send("/api/workspace/login", {"username": "demo.missing", "password": "incorrect"})
        self.assertEqual(response.status_code, 429)


class DetectionTests(unittest.TestCase):
    def setUp(self):
        self.at = datetime(2026, 12, 2, 15, 0, tzinfo=timezone.utc)

    def test_weighted_scoring_uses_only_same_account_past_activity(self):
        history = [fin.transaction(n, self.at - timedelta(minutes=n), "AC-100", "Synthetic Payee",
                                   270_000, "Transfers") for n in (1, 2, 3)]
        history += [fin.transaction(10 + n, self.at - timedelta(days=n), "AC-100", "Synthetic Grocer",
                                    10_000, "Retail") for n in range(1, 6)]
        prior_payment = fin.transaction(42, self.at, "AC-100", "Synthetic Payee", 270_000,
                                       "Transfers", "JP", watchlisted=True, pressure=True, new_payee=True)
        result = fin.score_transaction(prior_payment, history, [])
        labels = {item["label"] for item in result["reasons"]}
        self.assertTrue({"Unusually large payment", "Payment velocity", "Possible duplicate", "Unfamiliar geography",
                         "Potential APP fraud", "Synthetic beneficiary watchlist", "Unusual spending pattern"} <= labels)
        self.assertEqual(result["score"], 100)
        neutral = fin.score_transaction(fin.transaction(43, self.at, "AC-101", "Normal", 3000, "Retail"), history, [])
        self.assertEqual(neutral["score"], 5)

    def test_ato_does_not_correlate_future_or_other_account_events(self):
        payments, events = fin.generate_scenario("account-takeover", self.at, 4101, 701)
        unrelated = [dict(e, account="AC-999") for e in events]
        future = [dict(e, time=fin.timestamp(self.at + timedelta(minutes=5))) for e in events]
        for telemetry in (unrelated, future, list(reversed(events))[:1]):
            self.assertEqual(fin.score_transaction(payments[0], [], telemetry)["related_events"], [])

    def test_every_cyber_rule_evaluates_an_observation(self):
        samples = [fin.event(900 + i, self.at, kind, "AC-100", system, **signals)
                   for i, (kind, system, signals) in enumerate(fin.SEED_EXTENDED_EVENTS)]
        for slug in fin.SCENARIOS:
            samples.extend(fin.generate_scenario(slug, self.at, 4000, 810)[1])
        detected = {item["kind"] for item in map(fin.analyse_event, samples) if item["detected"]}
        self.assertEqual(detected, set(fin.THREAT_RULES))
        quiet = fin.analyse_event(fin.event(901, self.at, "ransomware", "AC-100", "Payment Gateway", renames=3, canary=False))
        self.assertFalse(quiet["detected"])
        self.assertEqual(quiet["severity"], "Low")


if __name__ == "__main__":
    unittest.main()
