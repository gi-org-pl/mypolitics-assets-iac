output "bucket_name" {
  description = "The S3 bucket the uploaders write to"
  value       = aws_s3_bucket.assets.bucket
}

output "distribution_id" {
  description = "ID of the CloudFront distribution, for cache invalidations"
  value       = aws_cloudfront_distribution.assets.id
}

output "distribution_domain_name" {
  description = "Target of the CNAME records of var.domain_names in cloudflare-iac"
  value       = aws_cloudfront_distribution.assets.domain_name
}

output "base_url" {
  description = "Address the apps read the assets from; an object's URL is this plus its key"
  value       = var.serve_custom_domains ? "https://${var.domain_names[0]}" : "https://${aws_cloudfront_distribution.assets.domain_name}"
}

output "certificate_validation_records" {
  description = "DNS records for cloudflare-iac that prove to ACM that we own var.domain_names (DNS only, not proxied)"

  value = {
    for option in aws_acm_certificate.assets.domain_validation_options : option.domain_name => {
      name  = option.resource_record_name
      type  = option.resource_record_type
      value = option.resource_record_value
    }
  }
}
