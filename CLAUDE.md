# NutriVisionAI

Multi-platform nutrition tracking app with AI food recognition.

## Architecture

```
├── app/            # Python backend (FastAPI)
│   ├── api/        # JSON REST API (v1) — used by iOS and web
│   ├── templates/  # Jinja2 HTML templates (web frontend, legacy routes)
│   ├── static/     # Web JS/CSS
│   ├── providers/  # Vision/LLM/nutrition provider abstractions
│   ├── db.py       # SQLite data layer
│   ├── services.py # Business logic (analysis pipeline, LLM integration)
│   ├── schemas.py  # Pydantic models — THE API CONTRACT
│   └── main.py     # FastAPI app, mounts API router + legacy HTML routes
├── ios/            # Swift iOS app (SwiftUI, targets iOS 17+)
└── site/           # Old static HTML (deprecated, kept for reference)
```

## API layer

- **Versioned API** (`/api/v1/*`) — JSON-only, Bearer token or cookie auth. Used by both iOS and the web JS; it is the only JSON API.
- `main.py` itself only serves the Jinja2 HTML pages (`/`, `/analyze`, `/log`, `/history`, `/settings`, `/admin/*`). The old form-encoded routes (`/api/meals`, `/auth/session`) no longer exist; only the dead `index.html` template still references them.
- Every `/api/v1` error is `{"error": "..."}` (see the exception handlers in `main.py`) — that is what iOS `APIClient` decodes.

## Key conventions

- All API responses are JSON. Never return HTML from `/api/v1/*` routes.
- Auth: Bearer token OR cookie session — see `app/api/deps.py:get_current_user`.
- `schemas.py` is the shared contract. When you change a schema, update the matching Swift struct in `ios/NutriVisionAI/Models/NutritionModels.swift`.
- Database is SQLite with WAL mode. No migrations framework — schema is in `db.py:init_db()`.
- Tests: `pytest` for backend. Run with `.venv/bin/python -m pytest tests/ -v`.
- Foreign keys are NOT enabled (the id-0 fallback user would violate them), so `ON DELETE CASCADE` never fires — delete child rows explicitly.
- Uploads are served from `/uploads` on the app origin: always store them via `app/api/uploads.py:save_image_upload` (extension allowlist).
- App icon: edit `scripts/render_app_icon.py` (source of truth) and re-run it; it regenerates `assets/brand/app-icon.svg`, the iOS 1024px icon and the web favicons.

## Running

```bash
source .venv/bin/activate
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

API docs at http://localhost:8000/docs (auto-generated OpenAPI).
