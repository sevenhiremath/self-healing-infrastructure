"""Check what survives a fresh Flask process. No AWS or systemd required."""

import logging
import multiprocessing as mp
import sys
from contextlib import contextmanager
from http.client import HTTPConnection
from pathlib import Path


def serve(ready):
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    from app import app
    from werkzeug.serving import make_server

    logging.getLogger("werkzeug").setLevel(logging.ERROR)
    with make_server("127.0.0.1", 0, app) as server:
        ready.send(server.server_port)
        ready.close()
        server.serve_forever()


@contextmanager
def fresh_process():
    ctx = mp.get_context("spawn")
    reader, writer = ctx.Pipe(duplex=False)
    child = ctx.Process(target=serve, args=(writer,))
    child.start()
    writer.close()
    try:
        if not reader.poll(10):
            raise TimeoutError("Flask did not start within 10 seconds")
        yield reader.recv()
    finally:
        reader.close()
        if child.is_alive():
            child.kill()
        child.join()


def check(port, path, expected):
    client = HTTPConnection("127.0.0.1", port, timeout=5)
    try:
        client.request("GET", path)
        response = client.getresponse()
        body = response.read().decode()
        print(f"  GET {path:<10} {response.status}  {body}")
        if (response.status, body) != (200, expected):
            raise RuntimeError(f"Expected HTTP 200 and {expected!r} from {path}")
    finally:
        client.close()


if __name__ == "__main__":
    print("First process")
    with fresh_process() as port:
        check(port, "/health", "OK")
        check(port, "/counter", "1")
        check(port, "/counter", "2")

    print("Fresh process after forced exit")
    with fresh_process() as port:
        check(port, "/health", "OK")
        check(port, "/counter", "1")
    print("PASS  Both processes answered. The counter reset.")
