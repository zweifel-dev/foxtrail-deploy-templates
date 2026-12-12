# The VM: Ubuntu 24.04, IMDSv2 only, no SSH (Session Manager instead),
# 80 and 443 open to allowed_cidrs, an Elastic IP, and a data disk with
# daily snapshots.

resource "aws_security_group" "vm" {
  name        = "${var.name}-vm"
  description = "Foxtrail VM: HTTP and HTTPS in, no SSH"
  vpc_id      = local.vpc_id
}

locals {
  # One rule per port and address range.
  ingress = { for pair in setproduct([80, 443], var.allowed_cidrs) : "${pair[0]} ${pair[1]}" => pair }
}

resource "aws_vpc_security_group_ingress_rule" "vm" {
  for_each = local.ingress

  security_group_id = aws_security_group.vm.id
  description       = each.value[0] == 80 ? "HTTP (Let's Encrypt and the redirect to HTTPS)" : "HTTPS"
  ip_protocol       = "tcp"
  from_port         = each.value[0]
  to_port           = each.value[0]
  cidr_ipv4         = each.value[1]
}

resource "aws_vpc_security_group_egress_rule" "vm" {
  security_group_id = aws_security_group.vm.id
  description       = "Out: GitHub, the license server, images, packages, AWS APIs, the database"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

# The VM's identity: Session Manager, and reading only this template's secrets.
resource "aws_iam_role" "vm" {
  name = "${var.name}-vm"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.vm.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "secrets" {
  name = "read-foxtrail-secrets"
  role = aws_iam_role.vm.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "secretsmanager:GetSecretValue"
      Resource = local.readable_secret_arns
    }]
  })
}

resource "aws_iam_instance_profile" "vm" {
  name = "${var.name}-vm"
  role = aws_iam_role.vm.name
}

# The data disk, in the VM's zone. The tag is what the snapshot policy targets.
resource "aws_ebs_volume" "data" {
  availability_zone = local.availability_zone
  size              = local.data_volume_gb
  type              = "gp3"
  encrypted         = true

  tags = {
    Name             = "${var.name}-data"
    FoxtrailSnapshot = var.name
  }
}

locals {
  bootstrap_env = {
    AWS_REGION            = var.region
    TEMPLATES_REF         = var.templates_ref
    FOXTRAIL_HOST         = local.host
    FOXTRAIL_TLS          = var.tls
    GITHUB_APP_ID         = var.github_app_id
    ADMIN_EMAIL           = var.initial_admin_email
    DATA_VOLUME_ID        = aws_ebs_volume.data.id
    LICENSE_KEY_SECRET    = aws_secretsmanager_secret.license_key.arn
    GITHUB_APP_KEY_SECRET = aws_secretsmanager_secret.github_app_key.arn
    DATABASE_HOST         = local.managed_db ? aws_db_instance.this[0].address : ""
    DATABASE_ADMIN_USER   = local.managed_db ? var.database_admin_user : ""
    DATABASE_ADMIN_SECRET = local.managed_db ? aws_secretsmanager_secret.database_admin[0].arn : ""
  }

  user_data = "#cloud-config\n${yamlencode({
    write_files = [
      {
        path        = "/etc/foxtrail/bootstrap.env"
        permissions = "0600"
        content     = join("", [for k, v in local.bootstrap_env : "${k}='${replace(v, "'", "'\\''")}'\n"])
      },
      {
        path        = "/usr/local/sbin/foxtrail-bootstrap"
        permissions = "0755"
        content     = file("${path.module}/bootstrap.sh")
      },
      {
        path        = "/etc/systemd/system/foxtrail-bootstrap.service"
        permissions = "0644"
        content     = <<-UNIT
          [Unit]
          Description=Foxtrail: data disk, templates, secrets, install.sh
          Wants=network-online.target
          After=network-online.target

          # exec, not oneshot: boot does not wait while it waits for the secrets.
          [Service]
          Type=exec
          ExecStart=/usr/local/sbin/foxtrail-bootstrap
          Restart=on-failure
          RestartSec=60

          [Install]
          WantedBy=multi-user.target
        UNIT
      },
      {
        # Docker starts only with the data disk mounted.
        path        = "/etc/systemd/system/docker.service.d/foxtrail-data-disk.conf"
        permissions = "0644"
        content     = "[Unit]\nRequiresMountsFor=/var/lib/docker\n"
      },
    ]
    runcmd = [
      ["systemctl", "daemon-reload"],
      ["systemctl", "enable", "foxtrail-bootstrap.service"],
      ["systemctl", "start", "--no-block", "foxtrail-bootstrap.service"],
    ]
  })}"
}

resource "aws_instance" "vm" {
  ami                         = data.aws_ssm_parameter.ubuntu.insecure_value
  instance_type               = local.instance_type
  subnet_id                   = local.subnet_id
  vpc_security_group_ids      = [aws_security_group.vm.id]
  iam_instance_profile        = aws_iam_instance_profile.vm.name
  associate_public_ip_address = true
  disable_api_termination     = var.deletion_protection
  user_data                   = local.user_data

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.root_volume_gb
    encrypted             = true
    delete_on_termination = true
    # Snapshotted daily too: it holds /opt/foxtrail/compose/.env (the
    # session secret, DevLake's encryption secret) and the nightly dumps.
    tags = { Name = "${var.name}-root", FoxtrailSnapshot = var.name }
  }

  tags = { Name = var.name }

  lifecycle {
    # A newer Ubuntu image, or changed first-boot settings, do not replace
    # the VM: upgrade in place (README.md, "Upgrade").
    ignore_changes = [ami, user_data]

    precondition {
      condition     = var.create_network || one(data.aws_subnet.existing[*].vpc_id) == var.vpc_id
      error_message = "subnet_id is not in vpc_id."
    }
  }

  depends_on = [aws_route.internet, aws_iam_role_policy.secrets, aws_iam_role_policy_attachment.ssm]
}

resource "aws_volume_attachment" "data" {
  device_name = "/dev/sdf"
  volume_id   = aws_ebs_volume.data.id
  instance_id = aws_instance.vm.id

  # The disk is mounted: stop the VM rather than pull it out from under Docker.
  stop_instance_before_detaching = true
}

resource "aws_eip" "vm" {
  domain   = "vpc"
  instance = aws_instance.vm.id
  tags     = { Name = var.name }

  depends_on = [aws_internet_gateway.this]
}

# Daily snapshots of the data disk and the system disk (both tagged),
# snapshot_retention kept.
resource "aws_iam_role" "snapshots" {
  name = "${var.name}-snapshots"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "dlm.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "snapshots" {
  role       = aws_iam_role.snapshots.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSDataLifecycleManagerServiceRole"
}

resource "aws_dlm_lifecycle_policy" "data" {
  description        = "Foxtrail ${var.name} daily snapshots of the VM disks"
  execution_role_arn = aws_iam_role.snapshots.arn
  state              = "ENABLED"

  policy_details {
    resource_types = ["VOLUME"]
    target_tags    = { FoxtrailSnapshot = var.name }

    schedule {
      name      = "daily"
      copy_tags = true

      create_rule {
        interval      = 24
        interval_unit = "HOURS"
        times         = [var.snapshot_time]
      }

      retain_rule {
        count = var.snapshot_retention
      }

      tags_to_add = { SnapshotCreator = "dlm-${var.name}" }
    }
  }
}
