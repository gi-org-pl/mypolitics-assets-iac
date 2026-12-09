# CloudFront serves the bucket read-only. It signs its requests to S3 with an
# origin access control, so the bucket itself never has to be public.

resource "aws_cloudfront_origin_access_control" "assets" {
  name                              = var.app_name
  description                       = "Lets CloudFront read the assets bucket"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# Caches by path only (no cookies, headers or query strings), honours the
# objects' Cache-Control, and compresses with gzip and Brotli.
data "aws_cloudfront_cache_policy" "caching_optimized" {
  name = "Managed-CachingOptimized"
}

resource "aws_cloudfront_response_headers_policy" "assets" {
  name    = var.app_name
  comment = "CORS, a default Cache-Control and security headers for the assets"

  cors_config {
    access_control_allow_credentials = false
    access_control_max_age_sec       = 86400
    origin_override                  = true

    access_control_allow_headers {
      items = ["*"]
    }

    access_control_allow_methods {
      items = ["GET", "HEAD"]
    }

    access_control_allow_origins {
      items = var.cors_allowed_origins
    }
  }

  # override = false: an object uploaded with its own Cache-Control keeps it,
  # for example "public, max-age=31536000, immutable" for content-hashed keys.
  custom_headers_config {
    items {
      header   = "Cache-Control"
      value    = var.default_cache_control
      override = false
    }
  }

  security_headers_config {
    content_type_options {
      override = true
    }

    strict_transport_security {
      access_control_max_age_sec = 31536000
      override                   = true
    }
  }
}

resource "aws_cloudfront_distribution" "assets" {
  enabled         = true
  comment         = "Public assets of myPolitics and Sejmownik"
  is_ipv6_enabled = true
  http_version    = "http2and3"
  # Edge locations in Europe and North America only, the cheapest class
  price_class = "PriceClass_100"
  aliases     = var.serve_custom_domains ? var.domain_names : []

  origin {
    origin_id                = "assets-bucket"
    domain_name              = aws_s3_bucket.assets.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.assets.id
  }

  default_cache_behavior {
    target_origin_id           = "assets-bucket"
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = data.aws_cloudfront_cache_policy.caching_optimized.id
    response_headers_policy_id = aws_cloudfront_response_headers_policy.assets.id
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = !var.serve_custom_domains
    acm_certificate_arn            = var.serve_custom_domains ? aws_acm_certificate_validation.assets[0].certificate_arn : null
    ssl_support_method             = var.serve_custom_domains ? "sni-only" : null
    # CloudFront's own certificate always allows TLSv1; ours does not
    minimum_protocol_version = var.serve_custom_domains ? "TLSv1.2_2021" : "TLSv1"
  }
}
