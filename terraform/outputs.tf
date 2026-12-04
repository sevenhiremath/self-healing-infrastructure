output "alb_dns_name" {
  description = "DNS name of the Application Load Balancer"
  value       = aws_lb.app.dns_name
}

output "service_url" {
  description = "Flask service URL through the ALB"
  value       = "http://${aws_lb.app.dns_name}"
}

output "availability_zones" {
  description = "Availability zones used by the application"
  value = [
    aws_subnet.public_a.availability_zone,
    aws_subnet.public_b.availability_zone
  ]
}

output "asg_name" {
  description = "Auto Scaling Group name"
  value       = aws_autoscaling_group.app.name
}

output "launch_template_version" {
  value = aws_autoscaling_group.app.launch_template[0].version
}
output "target_group_arn" {
  value = aws_lb_target_group.app.arn
}
