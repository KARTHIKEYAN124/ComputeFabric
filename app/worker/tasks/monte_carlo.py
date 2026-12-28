import math
import random
import time


def run(p):
    start = time.monotonic()
    n = p.get("samples", 5000000)
    try:
        import numpy as np
    except ImportError:
        rand = random.Random(p.get("seed")).random
        hits = sum(rand() ** 2 + rand() ** 2 <= 1 for _ in range(n))
    else:
        rng = np.random.default_rng(p.get("seed"))
        hits = 0
        for offset in range(0, n, 100000):
            x, y = rng.random((2, min(n - offset, 100000)))
            hits += int((x * x + y * y <= 1).sum())
    time.sleep(p.get("extra_ms", 0) / 1000)
    estimate = 4 * hits / n
    return {
        "estimate": estimate,
        "error": abs(math.pi - estimate),
        "duration": time.monotonic() - start,
    }, {}
