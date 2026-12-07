#!/usr/bin/env python3
"""Check that configurable application image values reach rendered workloads."""

from __future__ import annotations

import sys
from pathlib import Path
from typing import Any

import yaml


EXPECTED = {
    ("memory-hub-mcp", "memory-hub-mcp"): ("mcp-server", "registry.example.com/team/mcp:test-mcp"),
    ("auth-server", "memoryhub-auth"): ("auth-server", "registry.example.com/team/auth:test-auth"),
    ("memoryhub-ui", "memoryhub-ui"): ("memoryhub-ui", "registry.example.com/team/ui:test-ui"),
}


def fail(message: str) -> None:
    raise SystemExit(f"Helm image override check failed: {message}")


def deployment_image(document: dict[str, Any], container_name: str) -> str | None:
    pod_spec = document.get("spec", {}).get("template", {}).get("spec", {})
    for container in pod_spec.get("containers", []):
        if container.get("name") == container_name:
            return container.get("image")
    return None


def main() -> None:
    if len(sys.argv) != 2:
        fail("usage: check_helm_image_overrides.py RENDERED_YAML")

    rendered_path = Path(sys.argv[1])
    try:
        documents = [doc for doc in yaml.safe_load_all(rendered_path.read_text()) if doc]
    except (OSError, yaml.YAMLError) as exc:
        fail(f"could not read rendered Helm output: {exc}")

    deployments = {
        (doc.get("metadata", {}).get("name"), doc.get("metadata", {}).get("namespace")): doc
        for doc in documents
        if doc.get("kind") == "Deployment"
    }
    for (deployment_name, namespace), (container_name, expected_image) in EXPECTED.items():
        deployment = deployments.get((deployment_name, namespace))
        if not deployment:
            fail(f"missing Deployment {deployment_name} in namespace {namespace}")
        image = deployment_image(deployment, container_name)
        if image != expected_image:
            fail(
                f"Deployment {deployment_name} should use {expected_image!r}; "
                f"got {image!r}"
            )

    print("Custom MCP, auth, and UI image repositories and tags reach the rendered Deployments.")


if __name__ == "__main__":
    main()
