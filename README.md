# Self healing infrastructure on AWS

[![Lab checks](https://github.com/sevenhiremath/self-healing-infrastructure/actions/workflows/check.yml/badge.svg?branch=main)](https://github.com/sevenhiremath/self-healing-infrastructure/actions/workflows/check.yml)

What happens if my Flask service crashes while the machine it runs on is still healthy?

I started with a Flask app and a systemd unit, then put two copies behind an AWS load balancer. Each kind of failure now has something that brings the service back. The drills check that a real request works afterwards.

[Kill a process yourself](#try-it-without-aws) · [Read the Terraform](terraform/main.tf) · [See the measured drills](docs/drills.md) · [Open the runbook](docs/operations.md)

![HTTP on port 80 enters an Application Load Balancer, which forwards to Gunicorn on port 5000 across two public subnets in separate availability zones. Each EC2 instance runs systemd.](docs/architecture.svg)

## What happens during a failure?

| Failure | What responds | Measured so far |
| --- | --- | --- |
| The Gunicorn worker is killed | Gunicorn starts a new worker | 0.055 to 0.077 seconds in five local runs |
| The main process is killed | [systemd](deploy/self-healing-infra.service.example) waits 3 seconds, then restarts it | 3.215 seconds on an Ubuntu runner in GitHub Actions |
| The instance keeps failing `/health` | The [Auto Scaling Group](terraform/main.tf) replaces it | Not measured yet. It needs a run on AWS |

Each time stops at a successful HTTP response from the new process. [Recovery drills](docs/drills.md) has the method and the raw runs.

The load balancer checks `/health` every 10 seconds, so it can miss a fast restart. The systemd journal on the instance shows whether one happened.

## Try it without AWS

You need Python 3.11 or newer.

```bash
git clone https://github.com/sevenhiremath/self-healing-infrastructure.git
cd self-healing-infrastructure
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
python scripts/demo_restart.py
```

On Windows, activate the environment with `.venv\Scripts\Activate.ps1`.

![Recorded HTTP responses before and after a forced process exit. Health returned OK both times and the next counter value was 1.](docs/restart.svg)

The [experiment](scripts/demo_restart.py) kills its own Flask process and starts a fresh one. The counter goes back to 1 because it lives in process memory. Two instances behind the load balancer also keep separate counters.

The next two commands test the app and time how long Gunicorn takes to replace a killed worker. The second one needs Linux or WSL.

```bash
python -m unittest discover -s tests
python scripts/measure_worker_recovery.py
```

With Terraform 1.10.5 you can check the infrastructure code without an AWS account. The tests use a mock AWS provider.

```bash
terraform -chdir=terraform init -backend=false -lockfile=readonly
terraform -chdir=terraform validate
terraform -chdir=terraform test
```

GitHub Actions runs all of these checks except the restart experiment on every push. It also kills the main process of the installed systemd service.

## Deploy it on AWS

Follow the [runbook](docs/operations.md). It covers the inputs, reading the plan, watching a rollout, rolling back and cleaning up. A deployment costs money: a load balancer, two EC2 instances and their public IPv4 addresses.

## What I changed after reviewing the first version

| What I found | What I changed |
| --- | --- |
| EC2 installed its own copy of the app from a shell script, so local tests ran a different file | The launch template now ships the tracked app, dependency list and service unit |
| SSH access, my old IP address and a key name were written into the Terraform | You supply the AMI and the allowed address range. Access is through Session Manager |
| A new process ID counted as recovery | The drills also need a successful HTTP response |
| The dashboard didn't notify anyone | Alarms cover missing healthy instances and 5xx errors, and can send email |
| An update could leave old instances running | The group replaces instances one at a time and can be pinned to a known good version |

## Limits

- I haven't measured instance replacement, a rollout or a rollback on AWS.
- The load balancer uses plain HTTP and only accepts the address range you give it. Real customer data would need HTTPS.
- `/health` only shows that Flask can answer. Another route can be broken while it stays green.
- During an update one instance carries all the traffic. I haven't load tested that.

Before AWS I tried this with Nginx and a polling script on WSL. That is in the [Nginx lab](labs/nginx-backend/README.md).
