from unittest.mock import MagicMock

from fastapi.testclient import TestClient

from app.api import routes_tasks as routes
from app.api.main import app
from app.api.models import lane

api = TestClient(app)


def test_invalid():
    assert api.post("/tasks", json={"type": "unknown"}).status_code == 422
    assert (
        api.post("/tasks/batch", json={"count": 2001, "mix": True}).status_code == 422
    )


def test_lane():
    assert lane("monte_carlo_pi", {"samples": 1000000}) == "fast"
    assert lane("monte_carlo_pi", {"samples": 1000001}) == "standard"
    assert lane("image_resize", {}) == "standard"


def test_batch(monkeypatch):
    sqs = MagicMock()
    sqs.send_message_batch.side_effect = lambda **kw: {"Successful": kw["Entries"]}
    monkeypatch.setattr(routes, "connect", MagicMock())
    monkeypatch.setattr(routes, "client", lambda _: sqs)
    monkeypatch.setattr(routes, "setting", str)
    response = api.post(
        "/tasks/batch",
        json={"count": 21, "type": "monte_carlo_pi", "params": {"samples": 100}},
    )
    assert response.status_code == 202 and len(response.json()) == 21
    assert [
        len(c.kwargs["Entries"]) for c in sqs.send_message_batch.call_args_list
    ] == [10, 10, 1]
