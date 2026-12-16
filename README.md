# Self healing infrastructure on AWS

What happens if Flask crashes while the EC2 instance is still healthy?

I built a small service to test two ways to recover. **systemd restarts the process** on the same machine. If the target stays unhealthy, **EC2 Auto Scaling replaces the instance**. A counter makes it easy to see what a restart loses.

[Run the local experiment](#try-it-locally) · [Inspect the Terraform](terraform/main.tf) · [Measure a systemd restart](#measure-process-recovery)

![HTTP on port 80 enters an Application Load Balancer, which forwards to Flask on port 5000 across two public subnets in separate availability zones. Each EC2 instance runs systemd.](docs/architecture.svg)

## What happens during a failure?

| Failure | What responds | How to verify it |
| --- | --- | --- |
| Flask exits | [systemd](terraform/user-data.sh) waits 3 seconds before attempting a restart. | Check the new PID and request `/health` directly on that host. |
| Flask hangs but the process stays alive | The [load balancer](terraform/main.tf) checks `/health` every 10 seconds with a 5 second timeout. Two consecutive failures mark the target unhealthy. | Inspect target health. A successful request through the load balancer could have reached the other instance. |
| An instance stays unhealthy | The Auto Scaling Group uses ELB health and maintains two instances. New instances get a 120 second grace period. | Compare instance IDs and check scaling activity, then confirm the replacement passes health checks. |

A fast restart can happen between probes. A flat healthy host count on the [CloudWatch dashboard](terraform/monitoring.tf) can miss a crash. The systemd journal on that host tells you whether Flask restarted.

## Try it locally

Both processes returned `200 OK`. The first counted up to 2. The next started again at 1 because the counter lives in process memory. Two healthy instances behind the load balancer also have independent counters.

![Recorded HTTP responses before and after a forced process exit. Health returned OK both times and the next counter value was 1.](docs/restart.svg)

Python 3 and pip are required.

```bash
git clone https://github.com/sevenhiremath/self-healing-infrastructure.git
cd self-healing-infrastructure
python3 -m venv .venv
source .venv/bin/activate
python -m pip install flask
python scripts/demo_restart.py
```

The [experiment](scripts/demo_restart.py) starts the real Flask app on a temporary loopback port, makes HTTP requests, kills its own child process and starts a fresh one. It exits with an error if any response differs from the expected status or body. The script handles the restart itself. Testing automatic recovery requires systemd or AWS.

For manual requests, run `python app.py` and visit [the health endpoint](http://127.0.0.1:5000/health) or [the counter](http://127.0.0.1:5000/counter).

On Windows, activate the environment with `.venv\Scripts\Activate.ps1`.

## Measure process recovery

On a Linux machine where the service is already installed and running using the [example unit](deploy/self-healing-infra.service.example) or the EC2 startup script:

```bash
bash scripts/measure_systemd_recovery.sh self-healing-infra.service
```

The script kills the application's main process, waits for a new active process and writes a result to `docs/failure-tests.csv`. Run it only on your test service.

This measures process recovery. Check HTTP readiness separately with `curl -fsS http://127.0.0.1:5000/health` on the instance. The configured delay alone cannot tell you how long users waited.

## Review the AWS deployment

You need Terraform and AWS credentials configured locally. The default region is `ap-south-1`.

Before deploying, edit [main.tf](terraform/main.tf). The AMI ID, SSH key name and SSH source address are values from my environment. Use an Amazon Linux 2023 AMI in your region, your own key and an appropriate SSH address.

```bash
cd terraform
terraform init
terraform plan
```

Review the plan before running `terraform apply`. Deployment creates paid AWS resources, including an ALB and two EC2 instances. When you finish experimenting, review and run `terraform destroy` to remove them.

[outputs.tf](terraform/outputs.tf) exposes the load balancer address, service URL, availability zones and Auto Scaling Group name. The EC2 security group allows application traffic from the ALB security group.

The [launch script](terraform/user-data.sh) writes its own Flask application on the instance. Changes to the local [app.py](app.py) alone will not reach EC2.

## Limits of this lab

The service uses plain HTTP and Flask’s development server. The health check only tests whether Flask can answer. The group has a fixed capacity of two, so it replaces unhealthy machines without scaling out under load. The dashboard shows metrics only. I haven't published an AWS recovery time or uptime measurement.

For an earlier routing experiment, see the [Nginx and backend polling lab](labs/nginx-backend/).
