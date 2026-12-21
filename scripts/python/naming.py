"""Deterministic GCP resource names derived from service and environment.

Cloud Run service IDs, service-account IDs, and similar identifiers have
length and character limits. Centralizing the names keeps scripts, Cloud
Build files, and docs in agreement.
"""

from __future__ import annotations

import re
from dataclasses import dataclass

ALLOWED_ENVIRONMENTS = ("dev", "staging", "prod")
_NAME_RE = re.compile(r"^[a-z]([a-z0-9-]{0,20}[a-z0-9])?$")


class NamingError(ValueError):
    """Raised when a service or environment name cannot be used in GCP IDs."""


def validate_service_name(service_name: str) -> str:
    if not _NAME_RE.match(service_name):
        raise NamingError(
            "SERVICE_NAME must be 1-22 characters, start with a letter, "
            "and contain only lowercase letters, digits, and hyphens"
        )
    return service_name


def validate_environment(environment: str) -> str:
    if environment not in ALLOWED_ENVIRONMENTS:
        raise NamingError(
            f"ENVIRONMENT must be one of {', '.join(ALLOWED_ENVIRONMENTS)}"
        )
    return environment


@dataclass(frozen=True)
class ResourceNames:
    service_name: str
    environment: str

    @property
    def suffix(self) -> str:
        return f"{self.service_name}-{self.environment}"

    @property
    def run_service(self) -> str:
        return self.suffix

    @property
    def run_job(self) -> str:
        return f"{self.suffix}-job"

    @property
    def sql_instance(self) -> str:
        # Cloud SQL instance IDs must be unique per project and start with a letter.
        return f"{self.suffix}-pg"

    @property
    def sql_database(self) -> str:
        return self.service_name.replace("-", "_")

    @property
    def sql_user(self) -> str:
        return f"{self.service_name.replace('-', '_')}_app"

    @property
    def topic(self) -> str:
        return f"{self.suffix}-events"

    @property
    def subscription(self) -> str:
        return f"{self.suffix}-events-sub"

    @property
    def dead_letter_topic(self) -> str:
        return f"{self.suffix}-events-dlq"

    @property
    def db_password_secret(self) -> str:
        return f"{self.suffix}-db-password"

    @property
    def db_url_secret(self) -> str:
        return f"{self.suffix}-db-url"

    @property
    def runtime_sa_id(self) -> str:
        # Service account IDs are limited to 30 characters.
        return _fit_sa_id(f"{self.service_name}-run-{self.environment}")

    @property
    def job_sa_id(self) -> str:
        return _fit_sa_id(f"{self.service_name}-job-{self.environment}")

    @property
    def build_sa_id(self) -> str:
        return _fit_sa_id(f"{self.service_name}-build-{self.environment}")

    @property
    def artifact_repo(self) -> str:
        return f"{self.service_name}-images"

    def as_dict(self) -> dict[str, str]:
        return {
            "run_service": self.run_service,
            "run_job": self.run_job,
            "sql_instance": self.sql_instance,
            "sql_database": self.sql_database,
            "sql_user": self.sql_user,
            "topic": self.topic,
            "subscription": self.subscription,
            "dead_letter_topic": self.dead_letter_topic,
            "db_password_secret": self.db_password_secret,
            "db_url_secret": self.db_url_secret,
            "runtime_sa_id": self.runtime_sa_id,
            "job_sa_id": self.job_sa_id,
            "build_sa_id": self.build_sa_id,
            "artifact_repo": self.artifact_repo,
        }


def _fit_sa_id(account_id: str) -> str:
    if len(account_id) > 30:
        raise NamingError(
            f"service account id '{account_id}' exceeds the 30-character limit; "
            "shorten SERVICE_NAME"
        )
    if not re.match(r"^[a-z][a-z0-9-]{4,28}[a-z0-9]$", account_id):
        raise NamingError(f"service account id '{account_id}' is not a valid GCP id")
    return account_id


def names_for(service_name: str, environment: str) -> ResourceNames:
    return ResourceNames(
        service_name=validate_service_name(service_name),
        environment=validate_environment(environment),
    )
