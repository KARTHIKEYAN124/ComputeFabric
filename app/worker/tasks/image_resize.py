import io
import time

from PIL import Image, ImageDraw


def run(p, data):
    files = {}
    sizes = p.get("sizes", [1280, 640, 320])
    with Image.open(io.BytesIO(data)) as original:
        image = original.convert("RGB")
        for width in sizes:
            resized = image.resize(
                (width, max(1, round(image.height * width / image.width))),
                Image.Resampling.LANCZOS,
            )
            ImageDraw.Draw(resized).text(
                (8, 8),
                p.get("watermark", "ComputeFabric"),
                fill="white",
                stroke_width=1,
                stroke_fill="black",
            )
            buf = io.BytesIO()
            resized.save(buf, "JPEG", quality=90)
            files[f"{width}.jpg"] = buf.getvalue()
    time.sleep(p.get("extra_ms", 0) / 1000)
    return {"sizes": sizes, "bytes": sum(map(len, files.values()))}, files
