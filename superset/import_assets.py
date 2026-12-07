import os
from pathlib import Path

import yaml
from flask import g

from superset.app import create_app


ASSETS_DIR = Path(__file__).parent / "assets"
DATABASE_CONFIG = "databases/emarket_dwh.yaml"


def main() -> None:
    contents = {
        path.relative_to(ASSETS_DIR).as_posix(): path.read_text(
            encoding="utf-8"
        )
        for path in sorted(ASSETS_DIR.rglob("*.yaml"))
    }

    if "metadata.yaml" not in contents:
        raise RuntimeError("Asset metadata not found")

    if DATABASE_CONFIG not in contents:
        raise RuntimeError("Database configuration not found")

    dashboard_uuids = {
        yaml.safe_load(content)["uuid"]
        for name, content in contents.items()
        if name.startswith("dashboards/")
    }

    if not dashboard_uuids:
        raise RuntimeError("No dashboards found")

    app = create_app()

    with app.app_context():
        from superset.commands.dashboard.importers.v1 import (
            ImportDashboardsCommand,
        )
        from superset.extensions import appbuilder, db
        from superset.models.dashboard import Dashboard

        g.user = appbuilder.sm.find_user(username="admin")

        if g.user is None:
            raise RuntimeError("Superset admin not found")

        existing_uuids = {
            str(uuid)
            for (uuid,) in db.session.query(Dashboard.uuid).all()
        }

        if dashboard_uuids <= existing_uuids:
            print("BI assets already imported")
            return

        if dashboard_uuids & existing_uuids:
            raise RuntimeError("Partial dashboard import detected")

        password = os.environ.get("BI_READER_PASSWORD")

        if not password:
            raise RuntimeError("BI_READER_PASSWORD is required")

        ImportDashboardsCommand(
            contents,
            passwords={DATABASE_CONFIG: password},
            overwrite=False,
        ).run()

        print(f"Imported {len(dashboard_uuids)} dashboards")


if __name__ == "__main__":
    main()
