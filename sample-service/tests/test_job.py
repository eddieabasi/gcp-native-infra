from app.job import main


def test_job_exits_zero(capsys) -> None:
    assert main() == 0
    captured = capsys.readouterr()
    assert "hello-job-ok" in captured.out
