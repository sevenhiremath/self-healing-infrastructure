"""Measure the lab unit on a disposable Linux host with systemd."""
import csv
from datetime import datetime, timezone
from http.client import HTTPException
from pathlib import Path
import subprocess
import time
from urllib.request import urlopen

UNIT = "self-healing-infra.service"
URL = "http://127.0.0.1:5000/health"
RESULTS = Path("docs/failure-tests.csv")


def pid():
    return int(subprocess.check_output(["systemctl", "show", "-p", "MainPID",
                                        "--value", UNIT], timeout=2))


def healthy():
    try:
        with urlopen(URL, timeout=0.4) as response:
            return response.status == 200 and response.read() == b"OK"
    except (OSError, HTTPException):
        return False


def main():
    previous = pid()
    if not previous or not healthy():
        raise SystemExit("The service needs a live main PID and a healthy HTTP baseline")
    start = time.monotonic()
    subprocess.run(["sudo", "-n", "systemctl", "kill", "--kill-who=main",
                    "--signal=SIGKILL", UNIT], check=True, timeout=5)
    new = 0
    while time.monotonic() - start < 30:
        candidate = pid()
        if candidate and candidate != previous and healthy():
            new = candidate
            break
        time.sleep(0.1)
    seconds = round(time.monotonic() - start, 3)
    passed = bool(new) and seconds <= 30
    outcome = "PASS" if passed else "FAIL"
    RESULTS.parent.mkdir(exist_ok=True)
    with RESULTS.open("a", newline="") as output:
        rows = csv.writer(output)
        if output.tell() == 0:
            rows.writerow(["timestamp", "test_id", "failure", "recovery_mechanism",
                           "recovery_time_seconds", "manual_intervention", "result"])
        rows.writerow([datetime.now(timezone.utc).isoformat(), "T2", "SIGKILL master",
                       "systemd and HTTP", seconds if passed else "", "none", outcome])
    print(f"{outcome} previous PID {previous} new PID {new} observed seconds {seconds}")
    if not passed:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
