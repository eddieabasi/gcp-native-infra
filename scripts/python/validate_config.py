"""CLI used by shell scripts to fail fast on invalid local configuration."""

from __future__ import annotations

import argparse
import sys

from scripts.python.config import ConfigError, load_and_validate
from scripts.python.naming import names_for


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Validate provisioning configuration")
    parser.add_argument("--env-file", help="Optional KEY=VALUE file to load first")
    parser.add_argument(
        "--print-names",
        action="store_true",
        help="Print derived resource names as KEY=VALUE lines",
    )
    args = parser.parse_args(argv)

    try:
        config = load_and_validate(args.env_file)
    except ConfigError as exc:
        print(f"config error: {exc}", file=sys.stderr)
        return 2

    if args.print_names:
        names = names_for(config["SERVICE_NAME"], config["ENVIRONMENT"])
        for key, value in names.as_dict().items():
            print(f"{key.upper()}={value}")
    else:
        print("config ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
