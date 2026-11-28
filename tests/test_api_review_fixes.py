"""Regression tests for the 2026-11 review fixes to the v1 JSON API."""

import shutil
import sqlite3
import tempfile
import unittest
from datetime import datetime, timedelta
from pathlib import Path
from unittest.mock import patch

import app.config as config
import app.db as db
from starlette.testclient import TestClient


def _item(name="rice", grams=150, **extra):
    item = {
        "detected_name": name,
        "canonical_name": name,
        "portion_label": "medium",
        "estimated_grams": grams,
        "uncertainty": "low",
        "confidence": 0.9,
    }
    item.update(extra)
    return item


class ReviewFixTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmpdir = Path(tempfile.mkdtemp(prefix="nutrisight-review-"))
        seed = Path(__file__).resolve().parents[1] / "data" / "nutrition_seed.json"
        self.upload_dir = self.tmpdir / "uploads"
        self.upload_dir.mkdir()
        self._saved = (db.DB_PATH, config.DB_PATH, config.UPLOAD_DIR)
        db.DB_PATH = config.DB_PATH = self.tmpdir / "app.db"
        config.UPLOAD_DIR = self.upload_dir
        db.init_db(seed)
        from app.main import app as fastapi_app
        self.client = TestClient(fastapi_app, raise_server_exceptions=False)

    def tearDown(self) -> None:
        db.DB_PATH, config.DB_PATH, config.UPLOAD_DIR = self._saved
        shutil.rmtree(self.tmpdir, ignore_errors=True)

    # -- helpers -----------------------------------------------------------
    def _login(self, email="alice@example.com", name="Alice"):
        res = self.client.post("/api/v1/auth/login", json={"name": name, "email": email})
        self.assertEqual(res.status_code, 200, res.text)
        self.client.cookies.clear()  # exercise Bearer auth only
        return {"Authorization": "Bearer {0}".format(res.json()["token"])}

    def _create_meal(self, headers, **body):
        payload = {"meal_name": "Lunch", "items": [_item()]}
        payload.update(body)
        return self.client.post("/api/v1/meals", json=payload, headers=headers)

    def _settings_body(self, **extra):
        body = {
            "calorie_goal": 2000, "protein_g": 150, "carbs_g": 200, "fat_g": 60,
            "model_provider": "lmstudio", "portion_estimation_style": "quick",
        }
        body.update(extra)
        return body

    # -- settings ------------------------------------------------------------
    def test_settings_save_keeps_stored_api_key_and_never_returns_it(self):
        self.client.put("/api/v1/settings", json=self._settings_body(openai_api_key="sk-secret"))
        # Clients save goals without sending keys; that must not wipe the key.
        res = self.client.put("/api/v1/settings", json=self._settings_body(calorie_goal=2100))
        self.assertEqual(res.status_code, 200)
        self.assertEqual(db.fetch_settings()["openai_api_key"], "sk-secret")
        self.assertEqual(db.fetch_settings()["calorie_goal"], 2100)

        got = self.client.get("/api/v1/settings").json()
        self.assertEqual(got["openai_api_key"], "")
        self.assertTrue(got["openai_api_key_configured"])
        self.assertFalse(got["google_api_key_configured"])
        self.assertNotIn("sk-secret", res.text)

    def test_settings_blank_key_does_not_overwrite(self):
        self.client.put("/api/v1/settings", json=self._settings_body(google_api_key="g-key"))
        self.client.put("/api/v1/settings", json=self._settings_body(google_api_key="  "))
        self.assertEqual(db.fetch_settings()["google_api_key"], "g-key")

    # -- auth ----------------------------------------------------------------
    def test_dead_bearer_token_is_rejected_with_json_401(self):
        res = self.client.get("/api/v1/dashboard", headers={"Authorization": "Bearer nope"})
        self.assertEqual(res.status_code, 401)
        self.assertIn("error", res.json())

    def test_logout_succeeds_with_dead_token(self):
        res = self.client.post("/api/v1/auth/logout", headers={"Authorization": "Bearer nope"})
        self.assertEqual(res.status_code, 200)

    def test_active_session_expiry_slides_forward(self):
        headers = self._login()
        token = headers["Authorization"].split()[1]
        soon = (datetime.utcnow() + timedelta(days=1)).isoformat(timespec="seconds")
        conn = sqlite3.connect(db.DB_PATH)
        conn.execute("UPDATE user_sessions SET expires_at = ? WHERE session_token = ?", (soon, token))
        conn.commit()
        conn.close()
        self.assertEqual(self.client.get("/api/v1/auth/me", headers=headers).status_code, 200)
        self.assertGreater(db.fetch_session(token)["expires_at"], soon)

    # -- error shape -----------------------------------------------------------
    def test_v1_errors_are_json_not_text(self):
        bad_item = self._create_meal({}, items=[_item(grams=0)])
        self.assertEqual(bad_item.status_code, 400)
        self.assertIn("estimated_grams", bad_item.json()["error"])

        not_object = self.client.post("/api/v1/meals", json=[1, 2])
        self.assertEqual(not_object.status_code, 400)

        bad_query = self.client.get("/api/v1/history?days=abc")
        self.assertEqual(bad_query.status_code, 400)
        self.assertIn("days", bad_query.json()["error"])

        missing = self.client.get("/api/v1/no-such-route")
        self.assertEqual(missing.status_code, 404)
        self.assertIn("error", missing.json())

    def test_put_meal_rejects_non_numeric_values(self):
        headers = self._login()
        meal_id = self._create_meal(headers).json()["meal_id"]
        res = self.client.put(
            "/api/v1/meals/{0}".format(meal_id),
            json={"items": [dict(_item(), calories="abc")]},
            headers=headers,
        )
        self.assertEqual(res.status_code, 400)

    def test_null_image_path_is_stored_empty(self):
        headers = self._login()
        meal_id = self._create_meal(headers, image_path=None).json()["meal_id"]
        meal = db.fetch_meal_detail(meal_id, user_id=db.fetch_user_by_email("alice@example.com")["id"])
        self.assertEqual(meal["image_path"], "")

    # -- meals: client nutrition, back-dating, repeat, delete ---------------------
    def test_client_nutrition_is_stored_for_items_outside_the_catalogue(self):
        res = self._create_meal({}, items=[
            _item("grandma's dal", 200, calories=310, protein_g=18, carbs_g=40, fat_g=8),
        ])
        self.assertEqual(res.status_code, 200, res.text)
        self.assertEqual(res.json()["totals"]["calories"], 310)

    def test_client_override_beats_catalogue_values(self):
        res = self._create_meal({}, items=[_item("rice", 150, calories=999, protein_g=1, carbs_g=2, fat_g=3)])
        self.assertEqual(res.json()["totals"]["calories"], 999)

    def test_zero_client_nutrition_falls_back_to_catalogue(self):
        res = self._create_meal({}, items=[_item("rice", 150, calories=0, protein_g=0, carbs_g=0, fat_g=0)])
        self.assertGreater(res.json()["totals"]["calories"], 0)

    def test_meal_can_be_back_dated_but_not_future_dated(self):
        headers = self._login()
        earlier = (datetime.now() - timedelta(days=1)).replace(microsecond=0)
        res = self._create_meal(headers, created_at=earlier.isoformat())
        self.assertEqual(res.status_code, 200, res.text)
        uid = db.fetch_user_by_email("alice@example.com")["id"]
        meal = db.fetch_meal_detail(res.json()["meal_id"], user_id=uid)
        self.assertEqual(meal["created_at"], earlier.isoformat())
        # Yesterday's meal must not count towards today's dashboard.
        self.assertEqual(res.json()["dashboard"]["calories"], 0)

        future = (datetime.now() + timedelta(days=1)).isoformat()
        self.assertEqual(self._create_meal(headers, created_at=future).status_code, 400)
        self.assertEqual(self._create_meal(headers, created_at="yesterday").status_code, 400)

    def test_repeat_meal_copies_items_for_owner_only(self):
        alice = self._login()
        original = self._create_meal(alice, items=[_item("rice", 150), _item("dal", 100)]).json()
        res = self.client.post("/api/v1/meals/{0}/repeat".format(original["meal_id"]), headers=alice)
        self.assertEqual(res.status_code, 200, res.text)
        self.assertNotEqual(res.json()["meal_id"], original["meal_id"])
        self.assertEqual(res.json()["totals"], original["totals"])
        self.assertAlmostEqual(res.json()["dashboard"]["calories"], 2 * original["totals"]["calories"], places=0)

        bob = self._login("bob@example.com", "Bob")
        other = self.client.post("/api/v1/meals/{0}/repeat".format(original["meal_id"]), headers=bob)
        self.assertEqual(other.status_code, 404)

    def test_delete_meal_removes_items_and_unshared_photo(self):
        headers = self._login()
        photo = self.upload_dir / "abc.jpg"
        photo.write_bytes(b"jpg")
        meal_id = self._create_meal(headers, image_path="/uploads/abc.jpg").json()["meal_id"]
        copy_id = self.client.post("/api/v1/meals/{0}/repeat".format(meal_id), headers=headers).json()["meal_id"]

        self.client.delete("/api/v1/meals/{0}".format(meal_id), headers=headers)
        self.assertTrue(photo.exists(), "photo is still used by the repeated meal")
        self.client.delete("/api/v1/meals/{0}".format(copy_id), headers=headers)
        self.assertFalse(photo.exists())

        conn = sqlite3.connect(db.DB_PATH)
        orphans = conn.execute(
            "SELECT COUNT(*) FROM meal_items WHERE meal_id IN (?, ?)", (meal_id, copy_id)
        ).fetchone()[0]
        conn.close()
        self.assertEqual(orphans, 0)

    # -- history -------------------------------------------------------------
    def test_history_grouped_meals_is_keyed_by_day(self):
        headers = self._login()
        self._create_meal(headers)
        grouped = self.client.get("/api/v1/history?days=7", headers=headers).json()["grouped_meals"]
        self.assertIsInstance(grouped, dict)
        (day, meals), = grouped.items()
        self.assertEqual(day, datetime.now().date().isoformat())
        self.assertEqual(meals[0]["meal_name"], "Lunch")

    def test_history_window_is_calendar_days(self):
        headers = self._login()
        old = (datetime.now() - timedelta(days=10)).replace(microsecond=0).isoformat()
        self._create_meal(headers, created_at=old)
        self._create_meal(headers)
        history = self.client.get("/api/v1/history?days=7", headers=headers).json()
        # The 10-day-old meal is outside a 7-day window even though only two
        # days have meals at all.
        self.assertEqual(len(history["trends"]), 1)
        self.assertEqual(list(history["grouped_meals"]), [datetime.now().date().isoformat()])
        self.assertEqual(len(self.client.get("/api/v1/history?days=14", headers=headers).json()["trends"]), 2)

    # -- uploads -------------------------------------------------------------
    def test_upload_extension_is_forced_to_an_image_type(self):
        from app.schemas import AnalysisResult, NutritionTotals

        result = AnalysisResult(
            image_path="", items=[], provider_metadata={},
            totals=NutritionTotals(calories=0, protein_g=0, carbs_g=0, fat_g=0),
        )
        with patch("app.api.analysis.run_analysis", return_value=result):
            res = self.client.post(
                "/api/v1/analysis",
                files={"image": ("evil.html", b"<script>alert(1)</script>", "text/html")},
            )
        self.assertEqual(res.status_code, 200, res.text)
        self.assertTrue(res.json()["image_path"].endswith(".jpg"))
        self.assertEqual([p.suffix for p in self.upload_dir.iterdir()], [".jpg"])

    def test_failed_analysis_discards_the_upload(self):
        from app.services import RemoteProviderUnavailable

        with patch("app.api.analysis.run_analysis", side_effect=RemoteProviderUnavailable("down")):
            res = self.client.post("/api/v1/analysis", files={"image": ("a.jpg", b"jpg", "image/jpeg")})
        self.assertEqual(res.status_code, 503)
        self.assertEqual(list(self.upload_dir.iterdir()), [])

    # -- AI lookup save / custom foods -----------------------------------------
    def test_ai_lookup_save_cannot_overwrite_catalogue_food(self):
        before = db.fetch_nutrition_item("rice")["calories"]
        res = self.client.post("/api/v1/llm/food-lookup/save", json={
            "food_name": "rice", "serving_grams": 100, "calories": 9999,
            "protein_g": 1, "carbs_g": 1, "fat_g": 1,
        })
        self.assertEqual(res.status_code, 409)
        self.assertEqual(db.fetch_nutrition_item("rice")["calories"], before)

    def test_custom_food_log_validates_servings(self):
        headers = self._login()
        self.client.post("/api/v1/custom-foods", headers=headers, json={
            "food_name": "Granola", "serving_grams": 50, "calories": 220,
            "protein_g": 5, "carbs_g": 30, "fat_g": 10,
        })
        food_id = self.client.get("/api/v1/custom-foods", headers=headers).json()["items"][0]["id"]
        for servings in ("abc", -3, 0):
            res = self.client.post(
                "/api/v1/custom-foods/{0}/log".format(food_id),
                json={"meal_name": "Snack", "servings": servings}, headers=headers,
            )
            self.assertEqual(res.status_code, 400, servings)


if __name__ == "__main__":
    unittest.main()
