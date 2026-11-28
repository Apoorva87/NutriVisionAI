"""Meals API — CRUD operations on meals."""

from datetime import date, datetime, timedelta
from typing import Any, Dict, List, Optional

from fastapi import APIRouter, Depends, Request
from fastapi.responses import JSONResponse
from pydantic import ValidationError

from app.db import (
    delete_meal,
    fetch_daily_summary,
    fetch_meal_detail,
    fetch_recent_meals,
    fetch_settings,
    insert_meal,
    update_meal,
)
from app.providers.nutrition import calculate_item_nutrition, normalize_food_name
from app.schemas import MealItemInput
from app.api.deps import get_current_user

router = APIRouter(prefix="/meals", tags=["meals"])


def _calculate_totals(items: List[Dict[str, Any]]) -> Dict[str, float]:
    totals = {"calories": 0.0, "protein_g": 0.0, "carbs_g": 0.0, "fat_g": 0.0}
    for item in items:
        for key in totals:
            totals[key] += float(item[key])
    return {key: round(value, 1) for key, value in totals.items()}


def _build_dashboard(summary: Dict[str, Any], settings: Dict[str, Any]) -> Dict[str, Any]:
    calorie_goal = settings["calorie_goal"]
    return {
        "calories": round(summary["calories"], 1),
        "protein_g": round(summary["protein_g"], 1),
        "carbs_g": round(summary["carbs_g"], 1),
        "fat_g": round(summary["fat_g"], 1),
        "calorie_goal": calorie_goal,
        "remaining_calories": round(calorie_goal - summary["calories"], 1),
        "macro_goals": settings["macro_goals"],
    }


def _first_error(exc: ValidationError) -> str:
    err = exc.errors()[0]
    field = ".".join(str(part) for part in err.get("loc", ())) or "item"
    return "{0}: {1}".format(field, err.get("msg", "invalid value"))


def _number(value: Any, field: str, minimum: float = 0.0) -> float:
    try:
        number = float(value)
    except (TypeError, ValueError):
        raise ValueError("{0} must be a number".format(field))
    if number != number or number < minimum:  # NaN or negative
        raise ValueError("{0} must be >= {1:g}".format(field, minimum))
    return number


@router.post("")
async def create_meal(
    request: Request,
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> JSONResponse:
    """Create a new meal. Accepts JSON body {meal_name, image_path?, items: [...]}."""
    try:
        body = await request.json()
    except Exception:
        return JSONResponse({"error": "Invalid JSON."}, status_code=400)

    if not isinstance(body, dict):
        return JSONResponse({"error": "Expected a JSON object."}, status_code=400)

    meal_name = str(body.get("meal_name") or "Meal").strip() or "Meal"
    image_path = str(body.get("image_path") or "")
    raw_items = body.get("items", [])
    try:
        created_at = _parse_created_at(body.get("created_at"))
    except ValueError as exc:
        return JSONResponse({"error": str(exc)}, status_code=400)

    if not isinstance(raw_items, list):
        return JSONResponse({"error": "Items must be a list."}, status_code=400)

    items = []
    unresolved_items = []
    for item in raw_items:
        try:
            validated = MealItemInput.model_validate(item)
        except ValidationError as exc:
            return JSONResponse({"error": "Invalid meal item: {0}".format(_first_error(exc))}, status_code=400)
        grams = float(validated.estimated_grams)
        client_nutrition = validated.client_nutrition()
        canonical_name = normalize_food_name(validated.canonical_name)
        if client_nutrition is not None and any(v > 0 for v in client_nutrition.values()):
            # The client already showed the user these numbers (AI estimate,
            # barcode label, custom food, or a manual override): store them
            # rather than re-deriving from a possibly fuzzy name match.
            # All-zero nutrition means "unknown", not "zero calories", so it
            # falls through to catalogue resolution (and is rejected if unknown).
            canonical_name = canonical_name or validated.canonical_name.strip().lower()
            nutrition = client_nutrition
        elif not canonical_name:
            unresolved_items.append(validated.detected_name or validated.canonical_name)
            continue
        else:
            nutrition = calculate_item_nutrition(canonical_name, grams)
        items.append({
            "detected_name": str(validated.detected_name),
            "canonical_name": canonical_name,
            "portion_label": str(validated.portion_label),
            "estimated_grams": grams,
            "uncertainty": str(validated.uncertainty),
            "confidence": float(validated.confidence),
            **nutrition,
        })

    if unresolved_items:
        return JSONResponse(
            {"error": "Map or remove these items before saving: {0}".format(", ".join(sorted(set(unresolved_items))))},
            status_code=400,
        )
    if not items:
        return JSONResponse({"error": "No valid meal items to save."}, status_code=400)

    return _save_meal(current_user, meal_name, image_path, items, created_at)


def _parse_created_at(value: Any) -> Optional[str]:
    """Accept an ISO 8601 timestamp (with or without offset) for back-dated meals.

    Stored like every other meal: naive server-local time, second precision.
    """
    if value in (None, ""):
        return None
    text = str(value).strip()
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"  # fromisoformat on 3.9 rejects "Z"
    try:
        moment = datetime.fromisoformat(text)
    except ValueError:
        raise ValueError("created_at must be an ISO 8601 timestamp.")
    if moment.tzinfo is not None:
        moment = moment.astimezone().replace(tzinfo=None)
    if moment > datetime.now() + timedelta(minutes=5):
        raise ValueError("created_at cannot be in the future.")
    return moment.isoformat(timespec="seconds")


def _save_meal(
    current_user: Dict[str, Any],
    meal_name: str,
    image_path: str,
    items: List[Dict[str, Any]],
    created_at: Optional[str] = None,
) -> JSONResponse:
    totals = _calculate_totals(items)
    user_name = current_user["name"]
    meal_id = insert_meal(
        {
            "user_id": current_user["id"],
            "user_name": user_name,
            "meal_name": meal_name,
            "image_path": image_path,
            "created_at": created_at or datetime.now().isoformat(timespec="seconds"),
            "total_calories": totals["calories"],
            "total_protein_g": totals["protein_g"],
            "total_carbs_g": totals["carbs_g"],
            "total_fat_g": totals["fat_g"],
        },
        items,
    )
    settings = fetch_settings()
    today = date.today().isoformat()
    dashboard = _build_dashboard(fetch_daily_summary(today, user_name, user_id=current_user["id"]), settings)
    return JSONResponse({"meal_id": meal_id, "totals": totals, "dashboard": dashboard})


_ITEM_FIELDS = (
    "detected_name", "canonical_name", "portion_label", "estimated_grams",
    "uncertainty", "confidence", "calories", "protein_g", "carbs_g", "fat_g",
)


@router.post("/{meal_id}/repeat")
async def repeat_meal(
    meal_id: int,
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> JSONResponse:
    """Log one of the user's earlier meals again, timestamped now."""
    meal = fetch_meal_detail(meal_id, current_user["name"], user_id=current_user["id"])
    if not meal:
        return JSONResponse({"error": "Meal not found."}, status_code=404)
    items = [{key: item[key] for key in _ITEM_FIELDS} for item in meal.get("items", [])]
    if not items:
        return JSONResponse({"error": "That meal has no items to repeat."}, status_code=400)
    # The copy shares the original photo; delete_meal only removes an upload
    # once no meal references it any more.
    return _save_meal(current_user, meal["meal_name"], str(meal.get("image_path") or ""), items)


@router.get("/{meal_id}")
async def get_meal(
    meal_id: int,
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> JSONResponse:
    meal = fetch_meal_detail(meal_id, current_user["name"], user_id=current_user["id"])
    if not meal:
        return JSONResponse({"error": "Meal not found."}, status_code=404)
    return JSONResponse(meal)


@router.put("/{meal_id}")
async def update_meal_endpoint(
    request: Request,
    meal_id: int,
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> JSONResponse:
    try:
        body = await request.json()
    except Exception:
        return JSONResponse({"error": "Invalid JSON body."}, status_code=400)

    if not isinstance(body, dict):
        return JSONResponse({"error": "Expected a JSON object."}, status_code=400)

    updates: Dict[str, Any] = {}
    if "meal_name" in body:
        updates["meal_name"] = str(body["meal_name"]).strip() or "Meal"
    if "items" in body and isinstance(body["items"], list):
        try:
            updates["items"] = [
                {
                    "detected_name": str(it.get("detected_name", it.get("canonical_name", ""))),
                    "canonical_name": str(it.get("canonical_name", "")),
                    "portion_label": str(it.get("portion_label", "medium")),
                    "estimated_grams": _number(it.get("estimated_grams", 0), "estimated_grams"),
                    "uncertainty": str(it.get("uncertainty", "")),
                    "confidence": min(1.0, _number(it.get("confidence", 1), "confidence")),
                    "calories": _number(it.get("calories", 0), "calories"),
                    "protein_g": _number(it.get("protein_g", 0), "protein_g"),
                    "carbs_g": _number(it.get("carbs_g", 0), "carbs_g"),
                    "fat_g": _number(it.get("fat_g", 0), "fat_g"),
                }
                for it in body["items"]
                if isinstance(it, dict)
            ]
        except ValueError as exc:
            return JSONResponse({"error": "Invalid meal item: {0}".format(exc)}, status_code=400)
    if not updates:
        return JSONResponse({"error": "Nothing to update."}, status_code=400)

    result = update_meal(meal_id, current_user["id"], updates)
    if not result:
        return JSONResponse({"error": "Meal not found."}, status_code=404)
    return JSONResponse(result)


@router.delete("/{meal_id}")
async def delete_meal_endpoint(
    meal_id: int,
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> JSONResponse:
    deleted = delete_meal(meal_id, current_user["id"])
    if not deleted:
        return JSONResponse({"error": "Meal not found."}, status_code=404)
    return JSONResponse({"ok": True})


@router.get("")
async def list_recent_meals(
    limit: int = 10,
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> JSONResponse:
    """List recent meals for the current user."""
    meals = fetch_recent_meals(current_user["name"], limit=max(1, min(limit, 50)), user_id=current_user["id"])
    return JSONResponse({"meals": meals})
