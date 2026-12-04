# Recovery drills

## Kill one worker

Run these commands from the repository root on Linux with Python and procps installed.

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/python -m unittest discover -s tests -v
.venv/bin/python scripts/measure_worker_recovery.py
```

The script starts Gunicorn on a private loopback port and waits for a healthy response. It sends SIGKILL to its only worker. The timer stops once the original master has a different worker and the health route returns HTTP 200 with the body `OK`. It uses a monotonic clock and polls roughly every 50 milliseconds. If it cannot verify recovery within 15 seconds the command fails. It cleans up its own server.

Five local runs on 4 December 2026 used Linux 6.18.64, Python 3.12.16 and Gunicorn 26.0.0. Each row came from a fresh master process.

| Run | Master PID | Worker before | Worker after | Observed seconds |
| --- | --- | --- | --- | --- |
| 1 | 7 | 10 | 13 | 0.077 |
| 2 | 15 | 18 | 21 | 0.073 |
| 3 | 23 | 26 | 29 | 0.059 |
| 4 | 31 | 34 | 37 | 0.055 |
| 5 | 39 | 42 | 45 | 0.056 |

All five returned HTTP 200. These numbers include polling and startup time on this particular machine. The socket can queue a request while the worker starts. A customer making requests through an ALB would see different timings. None of these runs involved EC2.

## Kill the main service process

The recovery job in [Lab checks](../.github/workflows/check.yml) installs the repository unit on a fresh Ubuntu runner. It waits for HTTP to work, kills the Gunicorn master and checks for both a different systemd main PID and a successful health request. The master cannot restart itself, so this exercises the service manager. Allow 30 seconds. A timeout fails the job and the next step prints the journal. Successful runs print the result and CSV row in the job log.

To repeat on a disposable Linux machine with the lab installed and running on port 5000, run the following from the repository root.

```bash
bash scripts/measure_systemd_recovery.sh
cat docs/failure-tests.csv
```

The workspace that produced the five measurements above has no systemd manager. On the Ubuntu runner, killing master PID 3103 resulted in a new main PID of 3147 and a successful HTTP response after 3.215 seconds. In a separate drill on that runner the worker recovered in 0.095 seconds. Both are single observations from commit `0cdfce6`. The same run passed four route tests and five mocked Terraform tests. [Read the recovery log](https://github.com/sevenhiremath/self-healing-infrastructure/actions/runs/47253201194/job/144773896797) · [Read the infrastructure log](https://github.com/sevenhiremath/self-healing-infrastructure/actions/runs/47253201194/job/144773896548)

The local CSV can contain older T1 rows that counted a new PID alone. T2 rows also require HTTP.

## What still needs an AWS exercise

A healthy process on localhost covers one layer. To measure instance recovery on an approved lab deployment, capture the initial instance IDs, target states, release version and UTC time. Keep an external probe running from the allowed client network throughout the drill. Record its timestamps, status codes and timeouts. Replace one instance while maintaining desired capacity. Record when the ASG requests a replacement, when the new target first reports healthy and when the client next receives HTTP 200. Keep the remaining healthy target serving during the exercise. The client may see no interruption even if replacement takes minutes. Stop if the second target is unhealthy. No instance replacement time has been measured here.
