resource "aws_acm_certificate" "assets" {
  provider = aws.us_east_1

  domain_name               = var.domain_names[0]
  subject_alternative_names = slice(var.domain_names, 1, length(var.domain_names))
  validation_method         = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_acm_certificate_validation" "assets" {
  count    = var.serve_custom_domains ? 1 : 0
  provider = aws.us_east_1

  certificate_arn         = aws_acm_certificate.assets.arn
  validation_record_fqdns = [for option in aws_acm_certificate.assets.domain_validation_options : option.resource_record_name]

  timeouts {
    create = "15m"
  }
}
