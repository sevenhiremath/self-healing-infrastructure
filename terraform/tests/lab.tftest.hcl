# All IDs in this file are fixtures. No AWS credentials are needed.
mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["ap-south-1a", "ap-south-1b"] }
  }

  mock_resource "aws_vpc" {
    defaults = { id = "vpc-0123456789abcdef0" }
  }

  mock_resource "aws_lb" {
    defaults = { arn = "arn:aws:elasticloadbalancing:ap-south-1:123456789012:loadbalancer/app/lab/0123456789abcdef" }
  }

  mock_resource "aws_lb_target_group" {
    defaults = { arn = "arn:aws:elasticloadbalancing:ap-south-1:123456789012:targetgroup/lab/0123456789abcdef" }
  }

  mock_resource "aws_launch_template" {
    defaults = { id = "lt-0123456789abcdef0", latest_version = 9 }
  }

  mock_resource "aws_sns_topic" {
    defaults = { arn = "arn:aws:sns:ap-south-1:123456789012:self-healing-infra-alerts" }
  }
}

variables {
  ami_id      = "ami-0123456789abcdef0"
  client_cidr = "192.0.2.4/32"
}

# Mock apply resolves references between fake resources without contacting AWS.
run "review_default_release" {
  command = apply

  assert {
    condition = (
      toset(one(aws_security_group.alb.ingress).cidr_blocks) == toset([var.client_cidr]) &&
      one(aws_security_group.app.ingress).security_groups == toset([aws_security_group.alb.id]) &&
      try(length(one(aws_security_group.app.ingress).cidr_blocks), 0) == 0 &&
      one(aws_security_group.app.ingress).from_port == 5000 &&
      one(aws_security_group.app.ingress).to_port == 5000
    )
    error_message = "The ALB must restrict clients and instances must only accept application traffic from the ALB."
  }

  assert {
    condition = (
      aws_launch_template.app.metadata_options[0].http_tokens == "required" &&
      tobool(one(one(aws_launch_template.app.block_device_mappings).ebs).encrypted)
    )
    error_message = "Instances must require metadata tokens and use encrypted storage."
  }

  assert {
    condition = (
      alltrue([for file_path in ["../app.py", "../requirements.txt", "../deploy/self-healing-infra.service.example"] :
        strcontains(base64decode(aws_launch_template.app.user_data), filebase64("${path.module}/${file_path}"))
      ]) && length(base64decode(aws_launch_template.app.user_data)) <= 16384
    )
    error_message = "The launch payload must fit EC2 user data and include the reviewed application, requirements and unit."
  }

  assert {
    condition = (
      output.launch_template_version == "9" &&
      length(toset(output.availability_zones)) == 2 &&
      aws_autoscaling_group.app.health_check_type == "ELB" &&
      aws_lb_target_group.app.health_check[0].path == "/health" &&
      aws_autoscaling_group.app.min_size == 2 &&
      aws_autoscaling_group.app.max_size == 3 &&
      aws_autoscaling_policy.cpu.autoscaling_group_name == aws_autoscaling_group.app.name
    )
    error_message = "A normal release must use a numbered template, two zones, application health checks and bounded scaling."
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.availability.treat_missing_data == "breaching" &&
      aws_cloudwatch_metric_alarm.availability.alarm_actions == toset([aws_sns_topic.alerts.arn]) &&
      length(aws_sns_topic_subscription.email) == 0
    )
    error_message = "Missing health metrics must trigger the availability alarm. Delivery requires an explicit recipient."
  }
}

run "roll_back_and_notify" {
  command = plan
  variables {
    release_version = 4
    alert_email     = "operator@example.invalid"
  }
  assert {
    condition = (
      output.launch_template_version == "4" &&
      aws_autoscaling_group.app.instance_refresh[0].strategy == "Rolling" &&
      one(aws_sns_topic_subscription.email).endpoint == "operator@example.invalid"
    )
    error_message = "Rollback must select the requested version for rolling refresh and preserve alert routing."
  }
}

run "reject_public_http" {
  command = plan
  variables {
    client_cidr = "0.0.0.0/0"
  }
  expect_failures = [var.client_cidr]
}

run "reject_unbounded_scaling" {
  command = plan
  variables {
    max_instances = 20
  }
  expect_failures = [var.max_instances]
}

run "reject_fractional_release" {
  command = plan
  variables {
    release_version = 1.5
  }
  expect_failures = [var.release_version]
}
