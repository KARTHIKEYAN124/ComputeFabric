import io

import pytest
from PIL import Image

from app.common.config import execute
from app.worker.tasks import csv_aggregate, image_resize, monte_carlo


def test_pi():
    summary, _ = monte_carlo.run(dict(samples=1000000, seed=8))
    assert summary["error"] < 0.01 and summary["duration"] > 0


def test_image():
    buf = io.BytesIO()
    Image.new("RGB", (100, 50)).save(buf, "JPEG")
    summary, files = image_resize.run({"sizes": [40]}, buf.getvalue())
    assert summary["bytes"] and Image.open(io.BytesIO(files["40.jpg"])).size == (40, 20)


def test_csv():
    summary, files = csv_aggregate.run(dict(rows=50, seed=2))
    assert sum(x["count"] for x in summary["groups"]) == 50
    assert b"mean" in files["aggregate.csv"]


def test_poison():
    with pytest.raises(ValueError):
        execute(monte_carlo.run, {"fail": True})
