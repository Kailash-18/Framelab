output "alb_dns" {
  description = "DNS target for the approved application hostname."
  value       = aws_lb.edge.dns_name
}

output "app_group" {
  value = aws_autoscaling_group.app.name
}

output "jump_address" {
  description = "Null unless SSH access was explicitly enabled."
  value       = try(aws_instance.bastion[0].public_ip, null)
}

output "network" {
  description = "Subnet IDs indexed by the configured zone order."
  value = {
    vpc     = aws_vpc.main.id
    public  = { for k, subnet in aws_subnet.public : k => subnet.id }
    private = { for k, subnet in aws_subnet.private : k => subnet.id }
  }
}

output "jenkins_controller_instance_id" {
  description = "Private controller instance ID for Systems Manager port forwarding. Null unless enabled."
  value       = try(aws_instance.jenkins_controller[0].id, null)
}

output "jenkins_controller_private_ip" {
  description = "Private controller address used by its private inbound agent. Null unless enabled."
  value       = try(aws_instance.jenkins_controller[0].private_ip, null)
}

output "jenkins_agent_instance_id" {
  description = "Private build agent instance ID. Null unless enabled."
  value       = try(aws_instance.jenkins_agent[0].id, null)
}
