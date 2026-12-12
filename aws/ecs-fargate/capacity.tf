# Where the tasks run. This is the only Terraform file in which this
# template differs from aws/ecs-ec2 (scripts/check.sh checks it).

locals {
  capacity      = "fargate"
  instance_type = null
  ami_id        = null
}
