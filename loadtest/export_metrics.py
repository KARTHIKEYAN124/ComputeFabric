import argparse
import csv
from datetime import datetime, timedelta, timezone
from pathlib import Path

import boto3
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.dates import DateFormatter


def query(key, ns, metric, dimension, value):
    return {
        "Id": key,
        "MetricStat": {
            "Metric": {
                "Namespace": ns,
                "MetricName": metric,
                "Dimensions": [{"Name": dimension, "Value": value}],
            },
            "Period": 60,
            "Stat": "Sum" if metric == "TasksCompleted" else "Average",
        },
    }


def export(cw, start, end, out, queue_namespace="ComputeFabric"):
    queries = [
        query(
            "visible",
            queue_namespace,
            "ApproximateNumberOfMessagesVisible",
            "QueueName",
            "computefabric-tasks",
        ),
        query(
            "inflight",
            queue_namespace,
            "ApproximateNumberOfMessagesNotVisible",
            "QueueName",
            "computefabric-tasks",
        ),
        query(
            "dlq",
            queue_namespace,
            "ApproximateNumberOfMessagesVisible",
            "QueueName",
            "computefabric-dlq",
        ),
        query(
            "workers",
            "AWS/AutoScaling",
            "GroupInServiceInstances",
            "AutoScalingGroupName",
            "computefabric-worker",
        ),
        *[
            query(lane, "ComputeFabric", "TasksCompleted", "Lane", lane)
            for lane in ["standard", "fast"]
        ],
    ]
    data = {q["Id"]: {} for q in queries}
    params = dict(StartTime=start, EndTime=end, MetricDataQueries=queries)
    while True:
        page = cw.get_metric_data(**params)
        for series in page["MetricDataResults"]:
            if series.get("StatusCode") in ("InternalError", "Forbidden"):
                raise RuntimeError(series["Id"])
            data[series["Id"]].update(
                zip(series["Timestamps"], series["Values"], strict=True)
            )
        if not page.get("NextToken"):
            break
        params["NextToken"] = page["NextToken"]
    times = sorted(set().union(*data.values()))
    if not times:
        raise RuntimeError("CloudWatch returned no metrics for this window")
    out.mkdir(exist_ok=True, parents=True)
    totals = [sum(data[k].get(t, 0) for k in ("standard", "fast")) for t in times]
    with (out / "metrics.csv").open("w", newline="") as file:
        writer = csv.writer(file)
        writer.writerow(["utc", *data, "completed"])
        for t, total in zip(times, totals, strict=True):
            writer.writerow(
                [
                    t.astimezone(timezone.utc).isoformat(),
                    *[s.get(t) for s in data.values()],
                    total,
                ]
            )
    for name in ("scaling", "throughput"):
        fig, axis = plt.subplots(figsize=(11, 4), layout="constrained")
        axis.xaxis.set_major_formatter(DateFormatter("%H:%M"))
        axis.set_xlabel("Time (UTC)")
        axis.grid(alpha=0.2)
        if name == "scaling":
            for ax, key, color in [
                (axis, "visible", "#345adc"),
                (axis.twinx(), "workers", "#008369"),
            ]:
                ax.step(
                    times,
                    [data[key].get(t, float("nan")) for t in times],
                    where="post",
                    color=color,
                )
                ax.set_ylabel(
                    "Visible messages" if key == "visible" else "Workers in service",
                    color=color,
                )
                ax.set_ylim(bottom=0)
        else:
            axis.bar(times, totals, width=0.8 / 1440, color="#345adc")
            axis.set_ylabel("Completed tasks per minute")
        fig.savefig(out / (name + ".png"), dpi=150)
        plt.close(fig)


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--start", type=datetime.fromisoformat)
    p.add_argument(
        "--end", type=datetime.fromisoformat, default=datetime.now(timezone.utc)
    )
    p.add_argument("--out", type=Path, default=Path("loadtest/out"))
    p.add_argument("--queue-namespace", default="ComputeFabric")
    a = p.parse_args()
    export(
        boto3.client("cloudwatch", region_name="us-east-1"),
        a.start or a.end - timedelta(minutes=30),
        a.end,
        a.out,
        a.queue_namespace,
    )
