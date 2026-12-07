#!/usr/bin/env bash
# Prepare the auth service Containerfile context for either OpenShift or CI.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${1:-$SCRIPT_DIR/.build-context}"

echo "Preparing auth build context..."
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"
cp "$SCRIPT_DIR/Containerfile" "$SCRIPT_DIR/requirements.txt" "$BUILD_DIR/"
cp "$SCRIPT_DIR/conftest.py" "$BUILD_DIR/" 2>/dev/null || true
rsync -a --exclude='__pycache__' --exclude='*.pyc' --exclude='*.pyo' \
    --exclude='.mypy_cache' "$SCRIPT_DIR/src/" "$BUILD_DIR/src/"
rsync -a --exclude='__pycache__' --exclude='*.pyc' --exclude='*.pyo' \
    "$SCRIPT_DIR/alembic" "$BUILD_DIR/"
cp "$SCRIPT_DIR/alembic.ini" "$BUILD_DIR/"

FIXED_COUNT=$(find "$BUILD_DIR" -name '*.py' -perm 600 2>/dev/null | wc -l | tr -d ' ')
if [ "$FIXED_COUNT" -gt 0 ]; then
    find "$BUILD_DIR" -name '*.py' -perm 600 -exec chmod 644 {} \;
fi
find "$BUILD_DIR" -type d -exec chmod 755 {} \;

echo "Auth build context ready at $BUILD_DIR"
