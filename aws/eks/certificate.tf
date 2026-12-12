# The ACM certificate for public_url's host, validated by DNS, unless you
# gave certificate_arn. With route53_zone_id, Terraform writes the
# validation record and waits for the certificate; otherwise add the record
# from output certificate_validation_record and ACM issues it within minutes.

resource "aws_acm_certificate" "this" {
  count = var.certificate_arn == null ? 1 : 0

  domain_name       = local.host
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

locals {
  validation_option = one([
    for o in flatten(aws_acm_certificate.this[*].domain_validation_options) : o
    if o.domain_name == local.host
  ])
}

resource "aws_route53_record" "certificate_validation" {
  count = var.certificate_arn == null && var.route53_zone_id != null ? 1 : 0

  zone_id         = var.route53_zone_id
  name            = local.validation_option.resource_record_name
  type            = local.validation_option.resource_record_type
  records         = [local.validation_option.resource_record_value]
  ttl             = 300
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "this" {
  count = var.certificate_arn == null && var.route53_zone_id != null ? 1 : 0

  certificate_arn         = aws_acm_certificate.this[0].arn
  validation_record_fqdns = [aws_route53_record.certificate_validation[0].fqdn]
}

locals {
  certificate_arn = (
    var.certificate_arn != null ? var.certificate_arn :
    var.route53_zone_id != null ? aws_acm_certificate_validation.this[0].certificate_arn :
    aws_acm_certificate.this[0].arn
  )
}
