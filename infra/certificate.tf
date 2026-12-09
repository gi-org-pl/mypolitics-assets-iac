# The certificate for var.domain_names. Its DNS validation records go into
# gi-org-pl/cloudflare-iac, which manages every record of our zones; copy them
# from `tofu output certificate_validation_records`. ACM keeps the same record
# for a host name in this account, so a certificate that is replaced later, for
# example when a host name is added, reuses the records that already exist.
resource "aws_acm_certificate" "assets" {
  provider = aws.us_east_1

  domain_name               = var.domain_names[0]
  subject_alternative_names = slice(var.domain_names, 1, length(var.domain_names))
  validation_method         = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

# Waits until ACM has seen the records. Only created once serve_custom_domains is
# on, so that the first apply does not hang on records that do not exist yet.
resource "aws_acm_certificate_validation" "assets" {
  count    = var.serve_custom_domains ? 1 : 0
  provider = aws.us_east_1

  certificate_arn         = aws_acm_certificate.assets.arn
  validation_record_fqdns = [for option in aws_acm_certificate.assets.domain_validation_options : option.resource_record_name]

  timeouts {
    create = "15m"
  }
}
