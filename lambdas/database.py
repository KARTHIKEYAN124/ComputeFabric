import ssl
from contextlib import contextmanager

import pg8000.dbapi

from app.common.config import setting


@contextmanager
def database():
    conn = pg8000.dbapi.connect(
        host=setting("db/host"),
        database=setting("db/name"),
        user=setting("db/user"),
        password=setting("db/password"),
        ssl_context=ssl.create_default_context(cafile="rds.pem"),
        timeout=6,
    )
    try:
        yield conn.cursor()
        conn.commit()
    finally:
        conn.close()
