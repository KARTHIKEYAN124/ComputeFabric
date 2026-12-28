import argparse
import asyncio
import time

import httpx


async def run(args):
    async with httpx.AsyncClient(base_url=args.url.rstrip("/"), timeout=60) as client:
        start = time.monotonic()
        total = 0
        for offset, count in (
            [(0, 300), (300, 1000), (600, 300)] if args.waves else [(0, args.count)]
        ):
            await asyncio.sleep(max(0, start + offset - time.monotonic()))
            for i in range(0, count, args.batch_size):
                before = time.monotonic()
                n = min(args.batch_size, count - i)
                body = {"count": n}
                if args.mix:
                    body["mix"] = True
                else:
                    body["type"] = args.type
                response = await client.post("/tasks/batch", json=body)
                response.raise_for_status()
                if len(response.json()) != n:
                    raise RuntimeError("Unexpected batch length")
                total += n
                print(
                    f"{total} submitted in {time.monotonic() - start:.1f}s", flush=True
                )
                if i + n < count:
                    await asyncio.sleep(
                        max(0, before + 1 / args.rate - time.monotonic())
                    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", required=True)
    parser.add_argument("--count", type=int, default=1000)
    parser.add_argument("--mix", action="store_true")
    parser.add_argument("--waves", action="store_true")
    parser.add_argument(
        "--type",
        default="monte_carlo_pi",
        choices=["image_resize", "csv_aggregate", "monte_carlo_pi"],
    )
    parser.add_argument("--batch-size", type=int, default=50)
    parser.add_argument("--rate", type=float, default=2)
    args = parser.parse_args()
    if args.count < 1 or args.rate <= 0 or not 1 <= args.batch_size <= 2000:
        parser.error("Use positive count and rate and a batch size of 1 to 2000")
    asyncio.run(run(args))
