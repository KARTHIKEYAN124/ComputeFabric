import os
from pathlib import Path
from uuid import uuid4

import psycopg
import pytest
from psycopg.rows import dict_row

from app.worker import worker


@pytest.mark.skipif(
    not os.getenv("CF_TEST_POSTGRES"), reason="requires isolated PostgreSQL 16"
)
def test_reclaim_expired_lease(monkeypatch):
    def connect():
        return psycopg.connect(
            "host=127.0.0.1 port=55438 user=postgres dbname=postgres",
            row_factory=dict_row,
        )

    uid = uuid4()
    with connect() as db:
        db.execute(Path("app/common/schema.sql").read_text())
        db.execute(
            """INSERT INTO tasks(id,type,params,status,lane,worker_id,heartbeat_at,leased_until)
        VALUES(%s,'monte_carlo_pi','{"samples":1000}','running','standard','interrupted',now()-interval '2 minutes',now()-interval '1 minute')""",
            (uid,),
        )
    monkeypatch.setattr(worker, "connect", connect)
    monkeypatch.setattr(worker, "upload", lambda *_: "fixture.json")
    monkeypatch.setattr(worker, "completed", lambda *_: None)
    msg = worker.next_sql_task()
    assert worker.next_sql_task() is None
    worker.process(msg, "replacement", "postgres")
    with connect() as db:
        row = db.execute(
            "SELECT status,retry_count,worker_id FROM tasks WHERE id=%s", (uid,)
        ).fetchone()
        assert row == {"status": "done", "retry_count": 1, "worker_id": "replacement"}
        assert worker.next_sql_task() is None
