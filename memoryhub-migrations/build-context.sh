#!/usr/bin/env bash
# Stage only the two Alembic environments and their runtime dependencies.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$SCRIPT_DIR/.build-context"

echo "Preparing MemoryHub migration image build context..."
rm -rf -- "$BUILD_DIR"
mkdir -p \
    "$BUILD_DIR/core/memoryhub_core/src/memoryhub_core" \
    "$BUILD_DIR/core/alembic" \
    "$BUILD_DIR/auth/alembic" \
    "$BUILD_DIR/auth/src"

cp "$SCRIPT_DIR/Containerfile" "$SCRIPT_DIR/run-migrations.sh" "$BUILD_DIR/"

cp "$REPO_ROOT/pyproject.toml" "$BUILD_DIR/core/memoryhub_core/pyproject.toml"
rsync -a --exclude='__pycache__' --exclude='*.pyc' --exclude='*.pyo' \
    --exclude='.mypy_cache' \
    "$REPO_ROOT/src/memoryhub_core/" \
    "$BUILD_DIR/core/memoryhub_core/src/memoryhub_core/"
cp "$REPO_ROOT/alembic.ini" "$BUILD_DIR/core/alembic.ini"
rsync -a --exclude='__pycache__' --exclude='*.pyc' --exclude='*.pyo' \
    "$REPO_ROOT/alembic/" "$BUILD_DIR/core/alembic/"

cp "$REPO_ROOT/memoryhub-auth/alembic.ini" "$BUILD_DIR/auth/alembic.ini"
rsync -a --exclude='__pycache__' --exclude='*.pyc' --exclude='*.pyo' \
    "$REPO_ROOT/memoryhub-auth/alembic/" "$BUILD_DIR/auth/alembic/"
cp "$REPO_ROOT/memoryhub-auth/src/__init__.py" "$BUILD_DIR/auth/src/__init__.py"
cp "$REPO_ROOT/memoryhub-auth/src/models.py" "$BUILD_DIR/auth/src/models.py"

find "$BUILD_DIR" -type f -name '*.py' -exec chmod 644 {} \;
find "$BUILD_DIR" -type d -exec chmod 755 {} \;

echo "Migration image build context ready at $BUILD_DIR"
