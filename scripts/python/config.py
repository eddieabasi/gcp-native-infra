"""Parse env.example-style files and validate required provisioning keys.

This module never talks to GCP. Scripts call it before any gcloud command
so a missing PROJECT_ID or an invalid ENVIRONMENT fails locally.
"""

from __future__ import annotations

import os
from pathlib import Path
from typing import Mapping

from scripts.python.naming import NamingError, names_for

REQUIRED_KEYS = ("PROJECT_ID", "REGION", "ENVIRONMENT", "SERVICE_NAME")
ALLOWED_SQL_IP_MODES = ("public", "private")
ALLOWED_VPC_EGRESS = ("private-ranges-only", "all-traffic")


class ConfigError(ValueError):
    """Raised when an environment file or process environment is incomplete."""


def parse_env_file(path: str | Path) -> dict[str, str]:
    values: dict[str, str] = {}
    text = Path(path).read_text(encoding="utf-8")
    for lineno, raw in enumerate(text.splitlines(), start=1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if "=" not in line:
            raise ConfigError(f"{path}:{lineno}: expected KEY=VALUE")
        key, value = line.split("=", 1)
        key = key.strip()
        value = value.strip().strip("'").strip('"')
        if not key:
            raise ConfigError(f"{path}:{lineno}: empty key")
        values[key] = value
    return values


def merge_config(
    file_values: Mapping[str, str],
    process_env: Mapping[str, str] | None = None,
) -> dict[str, str]:
    """File values fill gaps; already-exported process variables win."""
    merged = dict(file_values)
    env = process_env if process_env is not None else os.environ
    for key, value in env.items():
        if value != "":
            merged[key] = value
    return merged


def validate_config(config: Mapping[str, str]) -> dict[str, str]:
    missing = [key for key in REQUIRED_KEYS if not str(config.get(key, "")).strip()]
    if missing:
        raise ConfigError(f"missing required keys: {', '.join(missing)}")

    project_id = config["PROJECT_ID"].strip()
    if project_id == "your-gcp-project-id":
        raise ConfigError("PROJECT_ID is still the env.example placeholder")

    try:
        names_for(config["SERVICE_NAME"].strip(), config["ENVIRONMENT"].strip())
    except NamingError as exc:
        raise ConfigError(str(exc)) from exc

    sql_ip_mode = config.get("SQL_IP_MODE", "private").strip() or "private"
    if sql_ip_mode not in ALLOWED_SQL_IP_MODES:
        raise ConfigError("SQL_IP_MODE must be public or private")

    vpc_egress = config.get("VPC_EGRESS", "private-ranges-only").strip()
    if vpc_egress not in ALLOWED_VPC_EGRESS:
        raise ConfigError("VPC_EGRESS must be private-ranges-only or all-traffic")

    validated = dict(config)
    validated["PROJECT_ID"] = project_id
    validated["REGION"] = config["REGION"].strip()
    validated["ENVIRONMENT"] = config["ENVIRONMENT"].strip()
    validated["SERVICE_NAME"] = config["SERVICE_NAME"].strip()
    validated["SQL_IP_MODE"] = sql_ip_mode
    validated["VPC_EGRESS"] = vpc_egress
    return validated


def load_and_validate(
    env_file: str | Path | None = None,
    process_env: Mapping[str, str] | None = None,
) -> dict[str, str]:
    file_values: dict[str, str] = {}
    if env_file is not None:
        file_values = parse_env_file(env_file)
    return validate_config(merge_config(file_values, process_env))
