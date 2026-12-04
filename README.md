# What happens when my Flask service crashes?

I started with a Flask app and a systemd unit. Then I put two copies behind an AWS load balancer. The question I wanted to answer was simple. If one copy stops responding, what brings it back, and how do I know a request actually worked?

This is a student infrastructure lab. The fastest way to review it is to run the worker drill, read the launch template, then walk through the rollback in the runbook.

## What runs where

```mermaid
flowchart TD
  Client["My allowed IPv4 range"] -->|HTTP| ALB["Application Load Balancer"]
  ALB -->|port 5000| A["EC2 in zone A"]
  ALB -->|port 5000| B["EC2 in zone B"]
  ASG["Auto Scaling Group"] --> A
  ASG --> B
  ALB --> CW["CloudWatch"]
  CW --> SNS["SNS email"]
```

The group starts with two instances across two zones. Gunicorn serves the app. The load balancer checks `/health`. The root route returns a greeting. The counter is local to each worker and starts over when that worker exits.

```mermaid
flowchart TD
  F["Which component failed?"] --> W["Worker exits"]
  F --> M["Gunicorn main process exits"]
  F --> H["Instance stays unhealthy"]
  W --> G["Gunicorn starts a worker"]
  M --> S["systemd restarts the service"]
  H --> R["Auto Scaling replaces the instance"]
  G --> L["Probe local HTTP"]
  S --> L
  R --> T["Check target health and group capacity"]
```

## Try it without AWS

Use Linux with Python 3.11 or newer. On Windows I would use WSL for the process drills.

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
python -m unittest discover -s tests
python scripts/measure_worker_recovery.py
```

To try the infrastructure checks, install Terraform 1.10.5 and run these commands from the repo root. Init downloads the provider pinned in the lock file. The tests use a mock AWS provider.

```bash
terraform -chdir=terraform fmt -check -recursive
terraform -chdir=terraform init -backend=false -lockfile=readonly
terraform -chdir=terraform validate
terraform -chdir=terraform test
```

## What changed after reviewing the first version

| What I found | What I changed | What still needs evidence |
| --- | --- | --- |
| EC2 installed its own copy of the app from a shell script. Local tests exercised another file. | The launch template embeds the tracked app, dependency list and service unit together. | Boot still depends on package mirrors and the chosen AMI. |
| SSH, an old client IP and a key name were baked into Terraform. | The operator supplies a trusted CIDR and regional AMI. The instance uses Session Manager, encrypted storage and metadata tokens. | A live account must grant an operator session access. HTTP is only for this restricted demo. |
| A new process ID counted as recovery. | The drills require a replacement process and a successful HTTP probe. | Instance replacement and client impact through the ALB require a separate experiment. |
| The dashboard had no notifications and its CPU graph had no group dimension. | CPU is scoped to the group. Alarms distinguish missing healthy capacity, target errors and load balancer errors. | Email delivery requires a confirmed subscription and a delivery test. |
| Both capacity limits were two. Updating the template could leave old instances running. | The group scales within a small cap and rolls through numbered template versions. An operator can pin a known good version. | One remaining instance must carry traffic during a two instance refresh. |
| No automated checks ran before an infrastructure change. | CI checks the app, recovery behavior and Terraform without AWS credentials. Releases use a reviewed Terraform plan. | An approved AWS drill would test the actual rollout and rollback. |

## Where to look

| Question | File |
| --- | --- |
| What ran and what did it measure? | [Recovery drills](docs/drills.md) |
| How do I release, investigate, roll back and clean up? | [Operations](docs/operations.md) |
| What questions should I be able to answer at a whiteboard? | [Interview practice](docs/interview.md) |
| What exactly boots on EC2? | [Launch template and group](terraform/main.tf), [bootstrap](terraform/user-data.sh), [service unit](deploy/self-healing-infra.service.example) |
| What did I try before AWS? | [Original WSL Nginx lab](labs/nginx-backend/README.md) |

## Why I kept this small

Public subnets let the instances download packages and reach Systems Manager without a NAT gateway. The application port only accepts the load balancer security group. Public IPv4 addresses still cost money. The demo listener accepts HTTP from the supplied client range. I would add a verified domain and HTTPS before handling customer data.

I kept the existing ALB and two instances because they make it possible to study process recovery and instance replacement separately. A database would hide the counter reset that makes the worker drill easy to understand. For a real service, whether a counter can reset would be a product decision.

For a hiring conversation I would start by showing one failed process and one successful request after recovery. That gives us something concrete to discuss before talking about the AWS behavior I still need to test.
