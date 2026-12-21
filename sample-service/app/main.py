"""Minimal FastAPI service used by the Cloud Build deploy pipeline.

The service stays free of GCP client libraries so a container can start
quickly on Cloud Run. Database or Pub/Sub wiring belongs in later
revisions; the hello path only needs process environment.
"""

from __future__ import annotations

import os

from fastapi import FastAPI

app = FastAPI(title="hello", version="0.1.0")


def _environment() -> str:
    return os.getenv("ENVIRONMENT", "local")


@app.get("/")
def hello() -> dict[str, str]:
    greeting = os.getenv("GREETING", "hello")
    return {
        "message": greeting,
        "environment": _environment(),
        "service": os.getenv("K_SERVICE", "hello-local"),
    }


@app.get("/healthz")
def healthz() -> dict[str, str]:
    # Liveness: process is up. Cloud Run also uses this path in examples.
    return {"status": "ok"}


@app.get("/readyz")
def readyz() -> dict[str, str]:
    # Readiness stays local for the MVP. A later revision can ping Cloud SQL.
    return {"status": "ready", "environment": _environment()}
