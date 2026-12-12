variable "aws_region" {
  description = "Region of the bucket and of the state"
  type        = string
  default     = "eu-central-1"
}

variable "app_name" {
  description = "Name of the CloudFront origin access control and response headers policy"
  type        = string
  default     = "mypolitics-assets"
}

variable "github_repository" {
  description = "Repository whose workflows plan and apply this configuration"
  type        = string
  default     = "gi-org-pl/mypolitics-assets-iac"
}

variable "bucket_name" {
  description = "Name of the S3 bucket with the assets; bucket names are global, so it has to be free in every AWS account"
  type        = string
  default     = "mypolitics-assets"
}

variable "domain_names" {
  description = "Host names the assets are served on; the first one is the certificate's main name"
  type        = list(string)
  default     = ["assets.mypolitics.pl", "files.mypolitics.pl"]

  validation {
    condition     = length(var.domain_names) > 0
    error_message = "Give at least one host name."
  }
}

variable "serve_custom_domains" {
  description = "Whether CloudFront answers on domain_names. Turn it on once the certificate's validation records are in cloudflare-iac (see the README); until then the assets are served only on the distribution's own *.cloudfront.net name"
  type        = bool
  default     = true
}

variable "cors_allowed_origins" {
  description = "Origins that may read the assets from JavaScript (fetch, canvas); plain <img> tags need no CORS"
  type        = list(string)
  default     = ["*"]
}

variable "default_cache_control" {
  description = "Cache-Control sent with objects that were uploaded without their own"
  type        = string
  default     = "public, max-age=86400"
}

variable "noncurrent_version_retention_days" {
  description = "How long an overwritten or deleted object can still be restored"
  type        = number
  default     = 30
}

variable "uploaders" {
  description = <<-EOT
    IAM roles of this AWS account that may write to the bucket, by a name of our choice.
    Each role may do only the listed actions ("put", "get", "delete", "list") and only under its prefixes, which end with "/".
    The roles themselves are created where their user is defined (aws-iac for GitHub workflows).
    Example: { sejmownik-photos = { role_name = "sejmownik-github-assets", prefixes = ["sejmownik/"], actions = ["put", "get", "list"] } }
  EOT
  type = map(object({
    role_name = string
    prefixes  = list(string)
    actions   = list(string)
  }))
  default = {
    asset-library = {
      role_name = "mypolitics-asset-library-github-upload"
      prefixes  = ["assets/library/"]
      actions   = ["put", "get", "list"]
    }
  }

  validation {
    condition = alltrue(flatten([
      for uploader in values(var.uploaders) : [
        for prefix in uploader.prefixes : can(regex("^([a-z0-9][a-z0-9-]*/)+$", prefix))
      ]
    ]))
    error_message = "Every prefix must be plain lowercase path segments of letters, digits and \"-\", each ending with \"/\", with no wildcards, for example \"sejmownik/\" or \"mypolitics/logos/\"."
  }

  validation {
    condition = alltrue([
      for uploader in values(var.uploaders) : length(uploader.actions) > 0 && alltrue([for action in uploader.actions : contains(["put", "get", "delete", "list"], action)])
    ])
    error_message = "Every uploader needs at least one action, each one of \"put\", \"get\", \"delete\" or \"list\"."
  }

  validation {
    condition     = alltrue([for uploader in values(var.uploaders) : length(uploader.prefixes) > 0])
    error_message = "Every uploader needs at least one prefix."
  }
}
