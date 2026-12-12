# The certificate for public_url's host, validated through DNS, unless
# certificate_arn is given. With route53_zone_id, Terraform writes the
# validation record and the host's alias record; otherwise you add them
# (README steps 2 and 5). The HTTPS listener waits until the certificate is
# issued.

resource "aws_acm_certificate" "this" {
  count = var.certificate_arn == null ? 1 : 0

  domain_name       = local.host
  validation_method = "DNS"
  tags              = merge(var.tags, { Name = local.host })

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "certificate_validation" {
  for_each = var.certificate_arn == null && var.route53_zone_id != null ? {
    for option in aws_acm_certificate.this[0].domain_validation_options : option.domain_name => option
  } : {}

  zone_id         = var.route53_zone_id
  name            = each.value.resource_record_name
  type            = each.value.resource_record_type
  records         = [each.value.resource_record_value]
  ttl             = 300
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "this" {
  count = var.certificate_arn == null ? 1 : 0

  certificate_arn         = aws_acm_certificate.this[0].arn
  validation_record_fqdns = var.route53_zone_id != null ? [for record in aws_route53_record.certificate_validation : record.fqdn] : null
}

resource "aws_route53_record" "host" {
  count = var.route53_zone_id != null ? 1 : 0

  zone_id = var.route53_zone_id
  name    = local.host
  type    = "A"

  alias {
    name                   = module.foxtrail.alb_dns_name
    zone_id                = module.foxtrail.alb_zone_id
    evaluate_target_health = false
  }
}

locals {
  certificate_arn = var.certificate_arn != null ? var.certificate_arn : aws_acm_certificate_validation.this[0].certificate_arn
}
