from pathlib import Path

import pytest

from scripts.python.config import (
    ConfigError,
    load_and_validate,
    merge_config,
    parse_env_file,
    validate_config,
)


def test_parse_env_example() -> None:
    values = parse_env_file(Path("env.example"))
    assert values["REGION"] == "us-central1"
    assert values["ENVIRONMENT"] == "dev"
    assert values["SERVICE_NAME"] == "hello"
    assert values["SQL_IP_MODE"] == "private"


def test_placeholder_project_id_is_rejected() -> None:
    values = parse_env_file(Path("env.example"))
    with pytest.raises(ConfigError, match="placeholder"):
        validate_config(values)


def test_process_env_overrides_file() -> None:
    merged = merge_config(
        {"PROJECT_ID": "from-file", "REGION": "us-central1"},
        {"PROJECT_ID": "from-env", "ENVIRONMENT": "dev", "SERVICE_NAME": "hello"},
    )
    assert merged["PROJECT_ID"] == "from-env"


def test_load_and_validate_accepts_complete_config(tmp_path: Path) -> None:
    env_file = tmp_path / "dev.env"
    env_file.write_text(
        "\n".join(
            [
                "PROJECT_ID=example-project",
                "REGION=us-central1",
                "ENVIRONMENT=dev",
                "SERVICE_NAME=hello",
                "SQL_IP_MODE=private",
            ]
        ),
        encoding="utf-8",
    )
    config = load_and_validate(env_file, process_env={})
    assert config["PROJECT_ID"] == "example-project"
    assert config["SQL_IP_MODE"] == "private"


def test_invalid_sql_ip_mode() -> None:
    with pytest.raises(ConfigError, match="SQL_IP_MODE"):
        validate_config(
            {
                "PROJECT_ID": "example-project",
                "REGION": "us-central1",
                "ENVIRONMENT": "dev",
                "SERVICE_NAME": "hello",
                "SQL_IP_MODE": "public-and-private",
            }
        )
