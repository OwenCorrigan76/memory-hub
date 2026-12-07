#!/usr/bin/env python3
"""Validate MemoryHub chart and image versions before a Helm artifact release."""

from __future__ import annotations

import argparse
import re
from pathlib import Path
from typing import Any

try:
    import yaml
except ImportError as exc:  # pragma: no cover - exercised by CI setup failure
    raise SystemExit("PyYAML is required: python3 -m pip install PyYAML") from exc


ROOT = Path(__file__).resolve().parents[1]
CHART_DIR = ROOT / "charts" / "memoryhub"
SEMVER = re.compile(
    r"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)"
    r"(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$"
)
RELEASE_TAG = re.compile(r"^memoryhub/v(.+)$")
APPLICATION_IMAGES = {
    "mcp": "memory-hub-mcp",
    "auth": "auth-server",
    "ui": "memoryhub-ui",
}


def fail(message: str) -> None:
    raise SystemExit(f"Helm release contract check failed: {message}")


def load_yaml(path: Path) -> dict[str, Any]:
    try:
        value = yaml.safe_load(path.read_text())
    except (OSError, yaml.YAMLError) as exc:
        fail(f"could not read {path.relative_to(ROOT)}: {exc}")
    if not isinstance(value, dict):
        fail(f"{path.relative_to(ROOT)} must contain a YAML mapping")
    return value


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--release-tag",
        help="validate a publisher tag in the form memoryhub/vX.Y.Z",
    )
    parser.add_argument(
        "--image-owner",
        help=(
            "also require image repositories under ghcr.io/<owner>; use the "
            "fork owner when validating fork-published release artifacts"
        ),
    )
    parser.add_argument(
        "--check-images",
        action="store_true",
        help="require the three application image tags to match Chart.yaml version",
    )
    return parser.parse_args()


def validate_version(version: Any, field: str) -> str:
    if not isinstance(version, str) or not SEMVER.fullmatch(version):
        fail(f"Chart.yaml {field} must be a semantic version like 1.2.3; got {version!r}")
    return version


def validate_image_values(
    version: str,
    values: dict[str, Any],
    owner: str | None,
    *,
    check_tags: bool,
) -> None:
    for component, image_name in APPLICATION_IMAGES.items():
        component_values = values.get(component)
        image = component_values.get("image") if isinstance(component_values, dict) else None
        if not isinstance(image, dict):
            fail(f"values.yaml must define {component}.image as a mapping")

        tag = image.get("tag")
        if check_tags and tag != version:
            fail(
                f"{component}.image.tag must match the chart release version "
                f"({version}); got {tag!r}"
            )

        if owner:
            expected_repository = f"ghcr.io/{owner.lower()}/{image_name}"
            repository = image.get("repository")
            if repository != expected_repository:
                fail(
                    f"{component}.image.repository must be {expected_repository!r} "
                    f"for owner {owner!r}; got {repository!r}"
                )


def main() -> None:
    args = parse_args()
    chart = load_yaml(CHART_DIR / "Chart.yaml")
    chart_version = validate_version(chart.get("version"), "version")
    app_version = validate_version(chart.get("appVersion"), "appVersion")

    if chart_version != app_version:
        fail(
            "Chart.yaml version and appVersion must match for a MemoryHub "
            f"release; got {chart_version!r} and {app_version!r}"
        )

    check_tags = args.check_images
    if args.release_tag:
        match = RELEASE_TAG.fullmatch(args.release_tag)
        if not match:
            fail("release tag must have the form memoryhub/vX.Y.Z")
        tag_version = validate_version(match.group(1), "release tag version")
        if tag_version != chart_version:
            fail(
                f"release tag version ({tag_version}) does not match chart "
                f"version ({chart_version})"
            )
        check_tags = True

    if check_tags or args.image_owner:
        values = load_yaml(CHART_DIR / "values.yaml")
        validate_image_values(
            chart_version,
            values,
            args.image_owner,
            check_tags=check_tags,
        )

    print(f"Helm release contract is valid for chart version {chart_version}.")


if __name__ == "__main__":
    main()
