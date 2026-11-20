#!/usr/bin/env bash
set -e

mkdir -p "${PXF_BASE}/servers/minio"
cp -R /opt/emarket/pxf/minio/. "${PXF_BASE}/servers/minio/"

pxf cluster sync
