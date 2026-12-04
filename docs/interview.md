# Questions I would practise before an interview

I would open the code when answering these. For any question about timing, I would show a drill result and say where it ran.

### 1. What problem did you find by reading the history?

Commit `5e7ca5b` started with a Flask app. By `32cb9a7`, the EC2 setup script contained its own copy of that app. I could change a route, test it locally, then boot an instance that still served the old code. The launch template now reads the tracked app, dependency list and service file. A change to one of those files changes the rendered instance setup.

**Follow up. Would rebuilding next month produce exactly the same machine?** I can pin the AMI and the Python package versions. Boot still needs working package repositories and the OS packages they serve. A tested machine image would be the next step if that dependency caused slow or unreliable replacements.

### 2. What happens if you kill a worker, the main service process or an entire instance?

Gunicorn can replace its worker while its main process stays alive. If the main process exits, systemd starts the service again. If the machine keeps failing load balancer health checks, the Auto Scaling Group can replace it. I would look for a new worker PID, a new service PID or a new instance ID depending on the fault.

**Follow up. When does the recovery clock stop?** I want a successful HTTP response after the fault and evidence that the expected component recovered. A new PID alone can belong to a process that is still starting. A response through the load balancer can come from the other healthy instance.

### 3. Could the health check pass while users see a bug?

Yes. This app's `/health` handler returns `OK`. It can still work when another route returns a 500 or gives the wrong answer. I would request the affected route, compare its response with the expected one and check the target error count.

**Follow up. Would you make the health route query a shared database?** I would first decide what replacement could fix. A shared database outage could make every instance fail its health check at once. I would monitor that dependency separately and decide how the app should behave while it is down.

### 4. Why can instances have public IPs if the app should only accept the load balancer?

They need outbound access during setup. Public addressing avoids the cost of a NAT gateway for this lab. The app security group allows port 5000 from the load balancer security group. The listener also restricts incoming clients by IPv4 range.

**Follow up. Would you put customer traffic through this listener?** It uses HTTP. Anyone who can observe the connection could read the traffic. Before accepting customer data I would add a certificate for a domain I control, enforce HTTPS and review the trust boundary between the listener and the instances.

### 5. What does the instance metadata setting protect?

The launch template requires an IMDSv2 token. That removes the simple metadata request that works with IMDSv1. The service also runs as a restricted systemd user. I would keep the instance role small because code running on a host can still have access to its role credentials.

**Follow up. Does encrypting the root disk protect a response sent over HTTP?** Disk encryption protects stored data. Transport encryption needs its own configuration.

### 6. Why ignore desired capacity in Terraform?

Terraform starts the group with two instances. The target tracking policy can change the running count as CPU demand changes. If a routine apply forced the count back to two, it could remove capacity while the service was busy. Terraform still sets the minimum and maximum.

**Follow up. What if latency rises but CPU stays low?** More CPU capacity may do little for a slow network call or a blocked worker. I would compare request volume, target response time, errors and CPU before changing the target. The configured CPU target is a starting guess.

### 7. A rollout starts with two healthy instances. What risk did you accept?

The refresh allows half the desired capacity to remain healthy and caps the healthy percentage at 100. With two instances this permits one replacement at a time without planning an extra instance. During that step the remaining instance has to serve the traffic. I have not load tested how much traffic it can handle alone.

**Follow up. How would you undo a broken release?** I would look up the last known good numbered launch template version, set `release_version` to it and inspect the plan. After the approved change I would watch the refresh, target health and a real route. I would keep the pin until a corrected version was ready. A green Terraform apply alone cannot tell me whether a rollout has finished.

### 8. Why use separate load balancer and target error alarms?

They tell me where the failing response came from. If targets generated the errors, I would check the affected route and service logs. If the load balancer generated them, I would check its error code, target health, listener routing and connectivity. Either signal can occur while CPU looks normal.

**Follow up. Why treat missing data differently?** An idle app can have no error samples. Missing target health for a group expected to be running deserves investigation. I would also confirm the email subscription before relying on it for alerts.

### 9. What happens to the counter after a restart or when the group scales?

It lives in worker memory. A restart resets it and two instances can return different values. That makes it a simple way to discuss state loss. I would clarify what the number is used for before adding storage. A billing counter would need durable writes and a way to recognise retried requests.

**Follow up. Can you promise zero lost requests?** An in flight request can fail when a process exits. I would need a traffic generator that records every request and its outcome to quantify that.

### 10. What could still fail after all the pull request checks pass?

A mocked provider can check the planned configuration without credentials. It cannot tell me whether a chosen AMI exists in my region, an account has the required permissions, package downloads succeed at boot or an alarm reaches my inbox. A local process drill exercises a different part of the design. I would identify the exact check that passed before making a claim.

**Follow up. What evidence would you collect in an approved AWS exercise?** I would record the commit, template version, baseline healthy targets, fault time, target state changes, responses through the load balancer and the time the group regained redundancy. Service availability and restored redundancy can have different timestamps.

### 11. Does the instance cap put a hard limit on the bill?

It limits the requested group size. The load balancer, its usage, public IPv4 addresses, EBS, monitoring and data transfer can still cost money. For a short lab I would estimate the planned hours in the chosen region, decide who will tear it down and verify that the resources disappeared afterwards.

**Follow up. Why keep two instances in a learning project?** Two let me study the difference between one target failing and the whole service failing. I can run the process drills locally when that distinction is irrelevant.

### 12. The site is reachable again. What do you put in the incident note?

I would record what the user saw, when it started, how I detected it, what I changed and how I checked recovery. I would keep guesses separate from observations. For example, a healthy response proves one request worked. Checking both targets and the active release version answers a different question.

**Follow up. What would you say if asked how much production experience this represents?** This is a student lab. I can show the design, run the tests, explain what they cover and work through a failure with you. I would describe a customer incident only if I had actually worked on one.

### 13. Why start CPU tracking at 35 percent?

The instance has two virtual CPUs and the app runs one synchronous worker. One busy worker can occupy a core while the average across both cores still looks modest. I picked 35 percent as an initial setting to test. A real tuning exercise would measure request latency and throughput as well as CPU. Burstable CPU credits and time spent waiting on I/O both complicate that comparison.
