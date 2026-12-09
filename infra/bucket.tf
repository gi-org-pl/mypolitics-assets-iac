# The bucket is private. Visitors get objects only through CloudFront (cdn.tf),
# and only the roles in var.uploaders can write.

data "aws_caller_identity" "current" {}

resource "aws_s3_bucket" "assets" {
  bucket = var.bucket_name

  # The assets are the only copy of uploaded photos and logos.
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_ownership_controls" "assets" {
  bucket = aws_s3_bucket.assets.id

  # Turns ACLs off: access is decided by the bucket policy alone.
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "assets" {
  bucket = aws_s3_bucket.assets.id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "assets" {
  bucket = aws_s3_bucket.assets.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "assets" {
  bucket = aws_s3_bucket.assets.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "assets" {
  bucket = aws_s3_bucket.assets.id

  # Versioning has to be on before the rules about old versions mean anything.
  depends_on = [aws_s3_bucket_versioning.assets]

  rule {
    id     = "expire-old-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = var.noncurrent_version_retention_days
    }

    expiration {
      expired_object_delete_marker = true
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

locals {
  uploader_prefixes = {
    for name, uploader in var.uploaders : name => {
      role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${uploader.role_name}"
      prefixes = uploader.prefixes
    }
  }
}

data "aws_iam_policy_document" "assets" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.assets.arn, "${aws_s3_bucket.assets.arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  # Only GetObject, without ListBucket: a request for a missing key gets 403,
  # and nobody can list the bucket through CloudFront.
  statement {
    sid       = "CloudFrontReadsObjects"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.assets.arn}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.assets.arn]
    }
  }

  dynamic "statement" {
    for_each = local.uploader_prefixes

    content {
      sid       = "UploaderObjects${replace(title(replace(statement.key, "/[^a-zA-Z0-9]+/", " ")), " ", "")}"
      actions   = ["s3:PutObject", "s3:GetObject", "s3:DeleteObject"]
      resources = [for prefix in statement.value.prefixes : "${aws_s3_bucket.assets.arn}/${prefix}*"]

      principals {
        type        = "AWS"
        identifiers = [statement.value.role_arn]
      }
    }
  }

  dynamic "statement" {
    for_each = local.uploader_prefixes

    content {
      sid       = "UploaderList${replace(title(replace(statement.key, "/[^a-zA-Z0-9]+/", " ")), " ", "")}"
      actions   = ["s3:ListBucket"]
      resources = [aws_s3_bucket.assets.arn]

      principals {
        type        = "AWS"
        identifiers = [statement.value.role_arn]
      }

      condition {
        test     = "StringLike"
        variable = "s3:prefix"
        values   = [for prefix in statement.value.prefixes : "${prefix}*"]
      }
    }
  }
}

resource "aws_s3_bucket_policy" "assets" {
  bucket = aws_s3_bucket.assets.id
  policy = data.aws_iam_policy_document.assets.json

  # A policy is refused while the public access block is still being set up.
  depends_on = [aws_s3_bucket_public_access_block.assets]
}
