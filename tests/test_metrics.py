from datetime import datetime, timedelta, timezone
from unittest.mock import MagicMock

from loadtest.export_metrics import export


def test_metrics(tmp_path):
    start = datetime.now(timezone.utc)
    cw = MagicMock()
    cw.get_metric_data.side_effect = [
        {
            "MetricDataResults": [dict(Id="fast", Timestamps=[start], Values=[7])],
            "NextToken": "page2",
        },
        {
            "MetricDataResults": [
                dict(Id=k, Timestamps=[start], Values=[3])
                for k in ["workers", "standard", "visible"]
            ]
        },
    ]
    export(cw, start, start + timedelta(minutes=1), tmp_path)
    assert (tmp_path / "metrics.csv").read_text().strip().endswith(",10")
    for name in ["scaling", "throughput"]:
        assert (tmp_path / (name + ".png")).read_bytes().startswith(b"\x89PNG")
