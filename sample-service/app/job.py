"""One-shot entrypoint for the Cloud Run job that reuses the service image."""

from __future__ import annotations

import os
import sys


def main() -> int:
    environment = os.getenv("ENVIRONMENT", "local")
    print(f"hello-job-ok environment={environment}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
