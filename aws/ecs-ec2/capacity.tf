# Where the tasks run. This is the only Terraform file in which this
# template differs from aws/ecs-fargate (scripts/check.sh checks it).

variable "instance_type" {
  description = "The EC2 instance type the tasks run on. Null: from size (small m7i.xlarge, medium m7i.2xlarge, large m7i.4xlarge). It must be x86_64 and hold the Foxtrail and DevLake tasks together."
  type        = string
  default     = null
}

variable "ami_id" {
  description = "The instances' AMI. Null: the newest ECS-optimized Amazon Linux 2023 x86_64 AMI, so an apply after AWS publishes a new one replaces the instance. Pin an id to choose when that happens."
  type        = string
  default     = null
}

locals {
  capacity      = "ec2"
  instance_type = var.instance_type
  ami_id        = var.ami_id
}
