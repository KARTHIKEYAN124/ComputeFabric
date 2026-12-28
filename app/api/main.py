from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import FastAPI, HTTPException
from fastapi.responses import FileResponse

from app.api import routes_stats, routes_tasks
from app.api.db import connect
from app.common.config import log, setting

base = Path(__file__).parent


@asynccontextmanager
async def startup(app):
    for name in [
        "queue/task_url",
        "queue/fast_url",
        "queue/dlq_url",
        "bucket/results",
        "asg/worker_name",
    ]:
        setting(name)
    with connect() as db:
        db.execute("SELECT pg_advisory_xact_lock(202620)")
        db.execute((base.parent / "common/schema.sql").read_text())
    log("api_started")
    yield


app = FastAPI(lifespan=startup)
app.include_router(routes_tasks.router)
app.include_router(routes_stats.router)


@app.get("/health")
def health():
    try:
        with connect() as db:
            db.execute("SELECT 1")
    except Exception as exc:
        raise HTTPException(503, "Database unavailable") from exc
    return {"status": "ok"}


@app.get("/")
def dashboard():
    return FileResponse(base / "static/dashboard.html")
