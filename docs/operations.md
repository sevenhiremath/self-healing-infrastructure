# Running the AWS lab

I use the local tests to check my changes. The steps here are for a future, approved AWS lab in a disposable account. A real deployment costs money. The listener uses HTTP, so I would only send synthetic requests from my own network.

## Before a release

1. Use one operator and one working directory for this stack. Use short lived AWS credentials. From the repository root, run the commands below. Match the returned account ID and region to the ones you intend to use.
2. Set the AMI to an Amazon Linux 2023 x86_64 image owned by Amazon in this region. The image must support Python 3.11, systemd and the SSM agent. Record the exact ID. Use your current public IPv4 address with a /32 as the client CIDR. Use a test mailbox for alerts.
3. Keep local Terraform state on an encrypted volume with restricted access. Before changing an existing stack, back up its state in encrypted storage and record the commit and numbered launch template version serving healthy requests. A new clone has no local state. Recover the original state before touching that stack. For a team, move state to a versioned, encrypted backend with access control and locking before sharing ownership.
4. If upgrading from the original project, expect removal of SSH access, a narrower ALB rule, a new template and replacement of application instances. The in memory counters will reset. Existing instances can still use the old launch template until refreshed. Verify the approved client CIDR before changing the listener rules. If the plan replaces the VPC, ALB or group unexpectedly, stop and check the state and resource addresses.

```bash
cd terraform
umask 077
export AWS_REGION=ap-south-1
aws sts get-caller-identity
aws ssm get-parameter \
  --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query Parameter.Value --output text
terraform init -lockfile=readonly
```

Put the reviewed inputs in a private `terraform.tfvars` in this directory. Replace all three examples before planning.

```hcl
ami_id      = "ami-0123456789abcdef0"
client_cidr = "192.0.2.10/32"
alert_email = "operator@example.invalid"
```

```bash
terraform plan -out=release.tfplan
terraform show -no-color release.tfplan
```

Read the requested changes and counts. Treat saved plans like state because they can include input values and the rendered bootstrap. For an approved paid lab, apply the reviewed plan with `terraform apply release.tfplan`. The first release has no previous version to roll back to. For later releases, keep the previous healthy template, AMI and package versions available.

## Check a rollout

From the same directory and AWS account, use these reads during a release or incident.

```bash
GROUP=$(terraform output -raw asg_name)
TG=$(terraform output -raw target_group_arn)
URL=$(terraform output -raw service_url)
aws autoscaling describe-instance-refreshes --auto-scaling-group-name "$GROUP" --max-records 5 \
  --query 'InstanceRefreshes[].{Id:InstanceRefreshId,State:Status,Progress:PercentageComplete,Reason:StatusReason}'
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$GROUP" \
  --query 'AutoScalingGroups[0].{Desired:DesiredCapacity,Max:MaxSize,Members:Instances[].[InstanceId,AvailabilityZone,LifecycleState,LaunchTemplate.Version]}'
aws elbv2 describe-target-health --target-group-arn "$TG" \
  --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State,TargetHealth.Reason]'
curl --fail --max-time 5 "$URL/health"
aws cloudwatch describe-alarms --alarm-name-prefix lab- \
  --query 'MetricAlarms[].[AlarmName,StateValue,StateReason]'
```

After first creation, check that both instances are in service, the targets are healthy across both zones, and the response body is `OK`. Confirm the SNS email subscription in the mailbox. If email was omitted, the alarms can change state without anyone receiving a message. An approved SNS test publish checks delivery. An actual alarm transition checks the path from the metric to the inbox.

For an update, also wait for the specific refresh to reach `Successful`, compare every instance version with `terraform output -raw launch_template_version`, and make repeated requests from the allowed client. Terraform finishing alone says nothing about what the last host is serving. A group of two with a 50 percent minimum may have just one healthy member during replacement. A slow boot, a bad AMI or a second failure can affect requests.

## Rolling back a bad application version

1. Save the failing refresh ID, target reasons, affected version and UTC time. Find a reviewed, hardened version that was **observed healthy** in the release record. The original template predates the hardened service and access controls. If the first hardened release fails and there is no safe version to pin, fix forward or tear down the disposable lab. Confirm it belongs to this same launch template and still references a usable AMI and instance profile. Do not assume the previous integer was ever deployed.
2. If a refresh is still running, an authorized operator can stop further rollout with `aws autoscaling cancel-instance-refresh --auto-scaling-group-name "$GROUP"`. Poll the refresh read above until cancellation completes. A cancelled refresh can leave a mix of versions. [AWS cancellation behavior](https://docs.aws.amazon.com/autoscaling/ec2/userguide/cancel-instance-refresh.html)
3. Set `release_version` in the private variable file to the known healthy number. Run `terraform plan -out=rollback.tfplan` and inspect it. Verify that the group points to the intended numeric version. Apply the reviewed plan only in the approved lab. Follow the new refresh until the targets, instance versions and HTTP checks agree.
4. Keep the pin while fixing the repository. Remove the pin only when the fix is tested and the next plan selects the intended new version. A template pin restores boot inputs. It cannot undo a subnet change, an IAM change or lost application data. For an infrastructure regression, review a separate corrective plan. Restoring an old state file against changed live resources can make the incident worse.

## When an alarm fires

| What I see | What I check first | What I do with the result |
| --- | --- | --- |
| Healthy hosts reaches zero | Check target health reasons, the last refresh and scaling activities. Query `/health` from the allowed CIDR. Missing health metrics also trigger this alarm. | Compare old and new template versions. If new hosts fail but old ones serve, stop the rollout and roll back. If all hosts fail together, inspect boot, routing and the shared listener before replacing more hosts. |
| ALB 5xx count rises | Compare target health with `HTTPCode_ELB_5XX_Count` and consult target reason codes. | If there are no registered targets, check group attachment and startup. For target timeouts check the port, the application unit and request duration. If every target is unhealthy the ALB can still send requests to them. [AWS target health checks](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/target-group-health-checks.html) |
| Target 5xx count rises while health stays green | Reproduce the failing route with synthetic data. Check the application journal near the first error. | A working health route can coexist with a failing application route. Compare the failing release with the last healthy one and rerun both requests after mitigation. |
| CPU stays high | Compare request volume, group CPU, desired capacity, actual member count, warmup and scaling activities. | If capacity is at the configured maximum, inspect slow requests and burst credits before changing the cap. The 35 percent target leaves room for a single busy worker on two vCPUs. Scaling on CPU alone can miss an application waiting on its dependencies. |
| Alert email is silent | Check alarm history, topic, region, subscription confirmation and mailbox filtering. | If the metric never breached, inspect its dimensions and evaluation window. If the alarm moved to ALARM, test the notification path separately. |
| Only my browser times out | Check whether the current public client IP matches the approved CIDR. Check target health from AWS independently. | Update the narrow CIDR through a reviewed plan if it changed. Keep port 5000 private to the ALB. |

For a failing instance, set `INSTANCE` to its ID from target health. The EC2 system log can show boot failures even when the application never starts. Session Manager requires a registered, connected agent, outbound connectivity and an authorized operator. Collect logs early because an ASG replacement discards local journals.

```bash
aws autoscaling describe-scaling-activities --auto-scaling-group-name "$GROUP" --max-records 10 \
  --query 'Activities[].[StartTime,StatusCode,Description,StatusMessage]'
aws ec2 get-console-output --instance-id "$INSTANCE" --latest --query Output --output text
aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$INSTANCE" \
  --query 'InstanceInformationList[].[InstanceId,PingStatus]'
aws ssm start-session --target "$INSTANCE"
```

Run these inside the session.

```bash
sudo cloud-init status --long
sudo tail -n 80 /var/log/cloud-init-output.log
sudo systemctl status self-healing-infra.service --no-pager
sudo journalctl -u self-healing-infra.service --since '15 minutes ago' --no-pager
curl --fail --max-time 2 http://127.0.0.1:5000/health
```

If local HTTP succeeds while the target fails, check the health path, port and both security groups. If SSM never connects, inspect the instance profile, agent, DNS, route to the internet and HTTPS egress. Avoid opening SSH just to mask a broken bootstrap.

## Evidence from a future AWS drill

In a disposable, paid lab, first confirm both targets are healthy, no refresh is running and the group can replace a member. From the allowed client, probe the ALB once a second and save UTC times, response codes and timeouts. Record the old instance ID and zone. With approval, terminate that one group member **without decrementing desired capacity**. Watch the group activity, target health and probes until a new ID is healthy and the group is back at desired capacity. Stop after one injection if the other target is unhealthy.

Record elapsed time to the first successful request after an observed failure, the time to full healthy capacity, the number of failed probes and the sampling interval separately. If every probe succeeds, record that observation and leave outage duration unknown. Keep the raw UTC observations and exit status. Record actor, change, symptoms, mitigation, follow up and remaining uncertainty in the incident note. Local worker recovery numbers describe a different failure.

## Cost and cleanup

For an estimate, select the actual region and planned run hours. Count two EC2 instances at baseline and up to the configured maximum under load. Include root EBS volumes, the ALB hourly charge and capacity units, public IPv4 addresses on the instances and load balancer, data transfer, CloudWatch and SNS. Include possible T3 surplus credit charges in unlimited mode during sustained CPU use. A capacity limit bounds one part of the bill. An idle group still has running instances and an ALB. Record a teardown time before starting. [AWS Pricing Calculator](https://calculator.aws/) · [ALB pricing](https://aws.amazon.com/elasticloadbalancing/pricing/) · [Public IPv4 pricing](https://aws.amazon.com/vpc/pricing/)

1. Save any drill evidence needed from the instances. Record the account, region, group name, instance IDs and ALB ARN for verification.
2. From the original state directory run `terraform plan -destroy -out=cleanup.tfplan`. Read `terraform show cleanup.tfplan`. Check that every proposed deletion belongs to the disposable lab. An approved operator can then run `terraform apply cleanup.tfplan`.
3. Run `terraform state list`. Verify in AWS that the group and ALB are gone, instances terminate, associated volumes disappear, and the topic and lab alarms are removed. If cleanup stops, keep the state, inspect the dependency error, generate a fresh destroy plan and finish cleanup. Check billing later for charges posted after teardown.
