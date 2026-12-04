"""Kill the only worker in a private Gunicorn process and wait for HTTP recovery."""
import json
import os
from pathlib import Path
import signal
import socket
import subprocess
import sys
import time
from http.client import HTTPException
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]


def healthy(url):
    try:
        with urlopen(url, timeout=0.4) as response:
            return response.status == 200 and response.read() == b"OK"
    except (OSError, HTTPException):
        return False


def wait_for_worker(master, url, previous=None):
    deadline = time.monotonic() + 15
    while time.monotonic() < deadline:
        if master.poll() is not None:
            raise RuntimeError("Gunicorn master exited")
        children = subprocess.run(["ps", "--ppid", str(master.pid), "-o", "pid="],
                                  capture_output=True, text=True, check=False)
        if children.returncode not in (0, 1):
            raise RuntimeError(children.stderr)
        pids = children.stdout.split()
        if len(pids) == 1 and int(pids[0]) != previous and healthy(url):
            return int(pids[0])
        time.sleep(0.05)
    raise TimeoutError("No single healthy worker observed within 15 seconds")


def main():
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen()
        port = listener.getsockname()[1]
        master = subprocess.Popen(
            [sys.executable, "-m", "gunicorn", "--no-control-socket", "--workers", "1",
             "--bind", f"fd://{listener.fileno()}", "app:app"],
            cwd=ROOT, pass_fds=(listener.fileno(),), start_new_session=True,
        )
    try:
        url = f"http://127.0.0.1:{port}/health"
        worker = wait_for_worker(master, url)
        started = time.monotonic()
        os.kill(worker, signal.SIGKILL)
        replacement = wait_for_worker(master, url, previous=worker)
        print(json.dumps({
            "drill": "worker", "master_pid": master.pid, "old_worker": worker,
            "new_worker": replacement, "http_status": 200,
            "observed_seconds": round(time.monotonic() - started, 3),
        }))
    finally:
        if master.poll() is None:
            master.terminate()
            try:
                master.wait(timeout=5)
            except subprocess.TimeoutExpired:
                os.killpg(master.pid, signal.SIGKILL)
                master.wait()


if __name__ == "__main__":
    main()
