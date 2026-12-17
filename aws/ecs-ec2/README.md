# Foxtrail on Amazon ECS with EC2 instances

[aws/ecs-fargate](../ecs-fargate/) with the tasks on EC2 instances that Terraform creates and scales, instead of Fargate. Pick it when you must run on EC2: Savings Plans or Reserved Instances you already pay for, or a policy against Fargate. At on-demand prices it costs more than Fargate, because each instance is bigger than the two tasks it holds.

This page covers only what differs from aws/ecs-fargate. Everything else, the install steps included, is the same.

## What it creates

Everything [aws/ecs-fargate creates](../ecs-fargate/README.md#what-it-creates), plus an Auto Scaling group of ECS-optimized Amazon Linux 2023 instances (x86_64) in the private subnets, used through an ECS capacity provider with managed scaling. Both tasks fit on one instance; the group may start a second one while it replaces the first. The instances accept no inbound connections (no SSH: use Session Manager), require IMDSv2, and keep the tasks away from their metadata. Each task keeps its own network interface and security group, as on Fargate.

### Per size

| Size | Instance (one) | Foxtrail and code search task | Delivery collector task | PostgreSQL (RDS, gp3) | `/data` | About per month |
| --- | --- | --- | --- | --- | --- | --- |
| `small` | m7i.xlarge: 4 vCPU, 16 GiB | 2 vCPU, 8 GiB | 0.5 vCPU, 2 GiB | db.t4g.medium, 50 GiB, one zone | EFS, grows as needed | $301 |
| `medium` | m7i.2xlarge: 8 vCPU, 32 GiB | 4 vCPU, 16 GiB | 1 vCPU, 4 GiB | db.m7g.large, 100 GiB, standby in a second zone | EFS | $709 |
| `large` | m7i.4xlarge: 16 vCPU, 64 GiB | 8 vCPU, 32 GiB | 2 vCPU, 8 GiB | db.m7g.xlarge, 200 GiB, standby in a second zone | EFS | $1,348 |

Every instance has a 50 GiB encrypted gp3 root volume for images and logs. The costs are the [aws/ecs-fargate prices](../ecs-fargate/README.md#per-size) with the Fargate line replaced by the instance (m7i.xlarge $0.2016 an hour, m7i.2xlarge $0.4032, m7i.4xlarge $0.8064) and its root volume ($0.08 per GB-month): $151, $298 and $593 a month, from [EC2 on-demand pricing](https://aws.amazon.com/ec2/pricing/on-demand/), us-east-1, December 2026. A one-year or three-year Savings Plan or Reserved Instance lowers that line; ECS itself adds no charge.

## Install

Follow [steps 1 to 5 of aws/ecs-fargate](../ecs-fargate/README.md#1-fill-in-the-values) in this folder (`cd foxtrail-deploy-templates/aws/ecs-ec2`). `instance_type` in `terraform.tfvars` picks another instance type (below).

## Instance types

Each size's instance is the smallest m7i that holds both tasks, with room for the ECS agent and the system (ECS registers a little less memory than the instance has):

| Size | Both tasks need | Instance has | Room left |
| --- | --- | --- | --- |
| `small` | 2.5 vCPU, 10 GiB | m7i.xlarge: 4 vCPU, 16 GiB | 1.5 vCPU, about 5.5 GiB |
| `medium` | 5 vCPU, 20 GiB | m7i.2xlarge: 8 vCPU, 32 GiB | 3 vCPU, about 11 GiB |
| `large` | 10 vCPU, 40 GiB | m7i.4xlarge: 16 vCPU, 64 GiB | 6 vCPU, about 23 GiB |

The next smaller m7i has too few vCPUs or too little memory. Each task takes its own network interface: [m7i.xlarge and m7i.2xlarge take three tasks, m7i.4xlarge seven](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/eni-trunking-supported-instance-types.html), enough for both tasks and the optional Collector.

`instance_type` overrides the choice. Pick an x86_64 type (the Foxtrail image is amd64 only) with at least the vCPUs and memory in the "Both tasks need" column, and at least three tasks per instance. When you raise a task with `foxtrail_memory` or the like, check it still fits, or the task waits for an instance that never comes.

The instances use the newest ECS-optimized Amazon Linux 2023 AMI, read at each plan. AWS patches the AMI, not your running instance, so apply now and then. An apply after AWS publishes a new AMI replaces the instance: the new one starts first, then ECS moves the tasks to it, with Foxtrail's usual short outage. To choose when, pin `ami_id` and change it yourself.

For a shell on an instance (Session Manager, no SSH):

```sh
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$(terraform output -raw autoscaling_group_name)" \
  --query 'AutoScalingGroups[0].Instances[].InstanceId' --output text
aws ssm start-session --target <instance id>
```

## Change size later

Set `size` in `terraform.tfvars` and run `terraform apply`. The new instance type replaces the instance (the new one starts first); the rest is as in [aws/ecs-fargate](../ecs-fargate/README.md#change-size-later).

## Upgrade, day to day, backups and delete

As in [aws/ecs-fargate](../ecs-fargate/README.md#upgrade). On delete, the Auto Scaling group terminates the instance after ECS has stopped the tasks, which takes a few minutes.
