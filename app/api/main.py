from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import FastAPI, HTTPException, Request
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


@app.get("/approve")
def approval_page():
    from fastapi.responses import HTMLResponse

    return HTMLResponse(
        """<!doctype html><title>ComputeFabric approval</title>
    <h1>Raise the worker limit?</h1><p>More workers can increase AWS charges.</p>
    <button>Approve capacity increase</button><output></output>
    <script>
    const token=new URLSearchParams(location.hash.slice(1)).get('token');
    history.replaceState(null,'','/approve');
    document.querySelector('button').onclick=async function(){
      this.disabled=true;
      const r=await fetch('/approve',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({token})});
      document.querySelector('output').textContent=r.ok?'Approved':'Approval failed ('+r.status+')';
    }
    </script>""",
        headers={"Cache-Control": "no-store", "Referrer-Policy": "no-referrer"},
    )


@app.post("/approve")
def approve(body: dict, request: Request):
    import hmac
    import json

    from fastapi.responses import HTMLResponse

    from app.common.config import client

    token = body.get("token")
    if not isinstance(token, str) or not hmac.compare_digest(
        token.encode(), setting("approval/token").encode()
    ):
        raise HTTPException(403, "Invalid link")
    chain = request.headers.get("x-forwarded-for", "").split(",")
    ip = chain[-3].strip() if len(chain) >= 3 else request.client.host
    payload = {
        "queryStringParameters": {"token": token},
        "requestContext": {"http": {"sourceIp": ip}},
    }
    response = client("lambda").invoke(
        FunctionName="computefabric-approve", Payload=json.dumps(payload).encode()
    )
    if response.get("FunctionError"):
        raise HTTPException(502, "Approval unavailable")
    result = json.load(response["Payload"])
    return HTMLResponse(
        result["body"],
        status_code=result["statusCode"],
        headers={"Cache-Control": "no-store"},
    )
