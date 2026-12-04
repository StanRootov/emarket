import os

from superset.app import create_app
from superset.extensions import appbuilder

app = create_app()
with app.app_context():
    sm = appbuilder.sm
    if sm.find_user(username="admin") is None:
        role = sm.find_role("Admin")
        if role is None:
            raise RuntimeError("Admin role not found")
        password = os.environ["SUPERSET_ADMIN_PASSWORD"]
        if not password:
            raise RuntimeError("Superset admin password is required")
        if not sm.add_user(
            username="admin",
            first_name="Superset",
            last_name="Admin",
            email="admin@example.invalid",
            role=role,
            password=password,
        ):
            raise RuntimeError("Failed to create Superset admin")
