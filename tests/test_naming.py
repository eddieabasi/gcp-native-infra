import pytest

from scripts.python.naming import NamingError, names_for


def test_dev_names_are_stable() -> None:
    names = names_for("hello", "dev")
    assert names.run_service == "hello-dev"
    assert names.run_job == "hello-dev-job"
    assert names.sql_instance == "hello-dev-pg"
    assert names.topic == "hello-dev-events"
    assert names.subscription == "hello-dev-events-sub"
    assert names.runtime_sa_id == "hello-run-dev"
    assert names.build_sa_id == "hello-build-dev"
    assert names.db_password_secret == "hello-dev-db-password"


def test_rejects_unknown_environment() -> None:
    with pytest.raises(NamingError):
        names_for("hello", "qa")


def test_rejects_invalid_service_name() -> None:
    with pytest.raises(NamingError):
        names_for("Hello_World", "dev")


def test_rejects_service_account_id_that_is_too_long() -> None:
    names = names_for("abcdefghijklmnopqr", "staging")
    with pytest.raises(NamingError):
        _ = names.build_sa_id
