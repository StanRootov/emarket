#!/bin/sh
set -eu

superset db upgrade
superset init
python /app/emarket/create_admin.py
python /app/emarket/import_assets.py
