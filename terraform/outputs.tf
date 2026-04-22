output "vpc_id" {
  value       = aws_vpc.honeypot.id
  description = "Honeypot VPC ID — attach EC2 honeypots here only"
}

output "public_subnet_id" {
  value       = aws_subnet.honeypot_public.id
  description = "Public subnet for honeypot instances"
}

output "honeypot_security_group_id" {
  value       = aws_security_group.honeypot_edge.id
  description = "Attach to honeypot EC2 ENIs"
}
