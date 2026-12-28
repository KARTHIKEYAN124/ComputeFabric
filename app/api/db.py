import psycopg
from psycopg.rows import dict_row

from app.common.config import setting


def connect():
    return psycopg.connect(
        host=setting("db/host"),
        dbname=setting("db/name"),
        user=setting("db/user"),
        password=setting("db/password"),
        sslmode="require",
        connect_timeout=4,
        row_factory=dict_row,
    )
