from pathlib import Path

from app.worker.tasks.csv_aggregate import run

if __name__ == "__main__":
    Path("sample.csv").write_bytes(run({"rows": 1000, "seed": 1})[1]["aggregate.csv"])
