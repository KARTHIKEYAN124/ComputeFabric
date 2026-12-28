import csv
import io
import random
import time
from collections import defaultdict


def run(p):
    rng = random.Random(p.get("seed"))
    source = io.StringIO()
    writer = csv.writer(source)
    for i in range(p.get("rows", 200000)):
        writer.writerow(
            [
                f"2026-01-{i % 28 + 1:02}",
                rng.choice(["East", "West", "North", "South"]),
                rng.choice(["A", "B", "C"]),
                rng.randrange(1, 100001),
            ]
        )
    source.seek(0)
    groups = defaultdict(list)
    for _date, region, product, cents in csv.reader(source):
        groups[region, product].append(int(cents))
    out = io.StringIO()
    fields = ["region", "product", "sum", "mean", "count"]
    report = csv.DictWriter(out, fieldnames=fields)
    report.writeheader()
    rows = []
    for (region, product), values in sorted(groups.items()):
        total = sum(values) / 100
        rows.append(
            dict(
                region=region,
                product=product,
                sum=total,
                mean=round(total / len(values), 2),
                count=len(values),
            )
        )
    report.writerows(rows)
    time.sleep(p.get("extra_ms", 0) / 1000)
    return {"groups": rows}, {"aggregate.csv": out.getvalue().encode()}
