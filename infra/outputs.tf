output "alb_dns" {
  description = "DNS target for the approved application hostname."
  value       = aws_lb.edge.dns_name
}

output "private_address" {
  description = "Private address reachable through the approved admin path."
  value       = aws_instance.app.private_ip
}

output "jump_address" {
  description = "Null unless SSH access was explicitly enabled."
  value       = try(aws_instance.bastion[0].public_ip, null)
}

output "release_key" {
  description = "Object key expected by the instance role and S3 gateway endpoint."
  value       = local.release
}

output "network" {
  description = "Subnet IDs indexed by the configured zone order."
  value = {
    vpc     = aws_vpc.main.id
    public  = { for k, subnet in aws_subnet.public : k => subnet.id }
    private = { for k, subnet in aws_subnet.private : k => subnet.id }
  }
}
