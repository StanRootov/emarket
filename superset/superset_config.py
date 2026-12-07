import os
from urllib.parse import quote

SECRET_KEY = os.environ["SUPERSET_SECRET_KEY"]
if not SECRET_KEY or not os.environ["SUPERSET_DB_PASSWORD"]:
    raise RuntimeError("Superset secret key and metadata password are required")
SQLALCHEMY_DATABASE_URI = (
    "postgresql+psycopg2://superset:"
    f"{quote(os.environ['SUPERSET_DB_PASSWORD'], safe='')}"
    "@superset-db:5432/"
    f"{os.environ.get('SUPERSET_DB_NAME', 'superset')}"
)

DATA_CACHE_CONFIG = {
    "CACHE_TYPE": "NullCache",
    "CACHE_DEFAULT_TIMEOUT": -1,
}
FEATURE_FLAGS = {
    "GLOBAL_ASYNC_QUERIES": False,
    "ALERT_REPORTS": False,
    "THUMBNAILS": False,
    "ENABLE_TEMPLATE_PROCESSING": True,
}
