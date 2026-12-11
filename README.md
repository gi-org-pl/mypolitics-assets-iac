# mypolitics-assets-iac

OpenTofu configuration of the storage for public assets of myPolitics and Sejmownik - quiz logos, photos of
candidates and politicians, party logos - served at `assets.mypolitics.pl` and `files.mypolitics.pl`, from the organization's AWS account
(`eu-central-1`). `files.mypolitics.pl` is the older host that the existing quiz images already point at.

## What it manages

| File | Contents |
| --- | --- |
| `infra/bucket.tf` | The private S3 bucket: no ACLs, public access blocked, versioning with old versions kept for 30 days, and the bucket policy - CloudFront may read, the roles in `uploaders` may write under their prefixes, nothing over plain HTTP |
| `infra/cdn.tf` | The CloudFront distribution that serves the bucket read-only through an origin access control, its cache and response headers (CORS, default `Cache-Control`, `nosniff`, HSTS) |
| `infra/certificate.tf` | The ACM certificate for the host names, in `us-east-1` as CloudFront requires |
| `infra/variables.tf` | Everything that is meant to change: host names, CORS origins, the default `Cache-Control`, the uploaders |
| `infra/main.tf` | Provider, state backend and state encryption |

Not managed here:

- **The state bucket, the state key and the workflow roles.** The state is `s3://mypolitics-infra/mypolitics-assets/terraform.tfstate`, encrypted with the KMS key `alias/mypolitics-assets-iac-state-key`. The roles `mypolitics-assets-iac-github-plan` and `mypolitics-assets-iac-github-apply` are assumed through GitHub OIDC. All of them are in [aws-iac](https://github.com/gi-org-pl/aws-iac).
- **DNS.** The records of `mypolitics.pl` are in [cloudflare-iac](https://github.com/gi-org-pl/cloudflare-iac): the CNAME of each host name to the distribution (`tofu output distribution_domain_name`) and the certificate's validation records (`tofu output certificate_validation_records`, DNS only).
- **The uploaders' roles.** A role that uploads is created where its user is defined - in aws-iac for a GitHub workflow - and listed in `uploaders` here.
- **The objects.** Nothing here uploads, renames or deletes assets.

## Layout of the bucket

```text
assets/library/<id>.<hash>.<ext>      shared assets: party logos, photos of politicians, flags, symbols
assets/library/manifest/...           the list of the shared assets, one JSON file per kind and an index
assets/user/...                       reserved for files uploaded by users; nothing is written there yet
mypolitics/...                        files of myPolitics only, such as the education materials in mypolitics/edu/
sejmownik/...                         files of Sejmownik only
mypolitics-3/, mypolitics2/, icons/   the old quiz images, read-only
```

An object is public at `https://assets.mypolitics.pl/<key>` as soon as it is uploaded, so the bucket holds only
what may be public.

**Shared assets.** An asset that more than one quiz or both apps may use - a party logo, a photo of a politician -
goes into `assets/library/`, not under a product. The library is flat:

- `<id>` is lowercase words joined with `-`, and its first word is the kind: `party-pis-logo`,
  `person-jan-kowalski`, `flag-pl`. A new kind needs no new prefix.
- `<hash>` is the first 8 hexadecimal characters of the SHA-256 of the file. A file is never overwritten: a changed
  logo is a new file under a new key, and the quizzes that use the old one keep showing it.
- Files are uploaded with `Cache-Control: public, max-age=31536000, immutable`, and with `If-None-Match: *`, so an
  existing key is never replaced. Only the manifest is overwritten, with `Cache-Control: public, max-age=300`.
- Every asset has an entry in the manifest with its file, MIME type, width and height, name,
  source, author and licence.

The library is maintained in [mypolitics-asset-library](https://github.com/gi-org-pl/mypolitics-asset-library): its
workflows upload the files and publish the manifest with the role `mypolitics-asset-library-github-upload`, which
may put, get and list under `assets/library/` and cannot delete. Nothing else writes there.

**Files of users.** `assets/user/` is kept free for uploads by users, which will get their own uploader when they
exist.

**Product prefixes.** Files that belong to one product only and are not shared assets stay under the product's
own prefix, and everything under it is up to that product. A new product gets a new prefix and an uploader for it.

**Old quiz images.** The images copied from DigitalOcean (see [Moving the old assets](#moving-the-old-assets)) keep
their original keys, so that their existing addresses stay valid. No uploader may write them; a picture that is
needed again goes into the library under a new key.

## Caching

CloudFront caches by path and ignores query strings, cookies and headers. An object that was uploaded with a
`Cache-Control` header keeps it; any other object is sent with `public, max-age=86400` (`default_cache_control`).

- Upload files whose content never changes under a new key (for example with a hash in the name) and with
  `Cache-Control: public, max-age=31536000, immutable`.
- Overwriting a key reaches visitors only after the cache expires, or after an invalidation of that path
  (`aws cloudfront create-invalidation --distribution-id "$(tofu output -raw distribution_id)" --paths '/<key>'`).

## How changes are applied

1. Open a pull request. The `plan` workflow plans it with the read-only role `mypolitics-assets-iac-github-plan` and
   comments the plan. A pull request cannot be merged without a passing plan.
2. Merge it. The `apply` workflow applies the same plan from the `aws` environment, which allows only `main`, with
   `mypolitics-assets-iac-github-apply`.
3. Every night the `drift` workflow fails if someone changed the resources by hand.

Neither role can change IAM, the state bucket or the state key. The configuration creates no IAM resources: write
access is granted by the bucket policy.

## First setup

1. In aws-iac: the state key `alias/mypolitics-assets-iac-state-key`, and the roles `mypolitics-assets-iac-github-plan`
   (pull requests and drift; reads the resources below and the state, writes the state lock) and
   `mypolitics-assets-iac-github-apply` (the `aws` environment; manages the S3 bucket `mypolitics-assets`, its
   CloudFront distribution, origin access control and response headers policy, and ACM certificates in
   `us-east-1`), both limited to `repo:gi-org-pl/mypolitics-assets-iac`.
2. Merge the first pull request. It creates the bucket, the distribution and the certificate, which waits for
   validation. The assets are already served at `https://<distribution_domain_name>/<key>`.
3. In cloudflare-iac: the records from `tofu output certificate_validation_records` (DNS only), and CNAMEs of
   `assets.mypolitics.pl` and `files.mypolitics.pl` to `tofu output distribution_domain_name`. The current
   `files` record, which points at a DigitalOcean Space, is replaced - copy the objects first (see below).
4. Once ACM shows the certificate as issued, set `serve_custom_domains` to `true` in a pull request. CloudFront then
   answers on both host names with that certificate.

## Moving the old assets

The quiz images of myPolitics point at `files.mypolitics.pl/<key>` (and at older DigitalOcean and S3 addresses
that mypolitics-app maps to it). Their objects are in the DigitalOcean Space `orlow`. They have to be copied into
the bucket under the same keys before the `files` CNAME moves to CloudFront; the copy is not part of this
configuration.

## Common changes

**Let a workflow or a service upload** - create its role (aws-iac for GitHub workflows), then add it here:

```hcl
# infra/variables.tf, default of `uploaders`
sejmownik-photos = {
  role_name = "sejmownik-github-assets"
  prefixes  = ["sejmownik/"]
  actions   = ["put", "get", "list"]
}
```

The role may then put and read objects under `sejmownik/` and list that prefix, and nothing else; `actions` takes `put`, `get`, `delete` and `list`. It needs no IAM policy of
its own for this bucket. The role has to exist before the plan is applied: S3 refuses a policy that names a role it
cannot find.

**Serve on another host name** - add it to `domain_names` and its CNAME to cloudflare-iac. The certificate is
replaced, and the apply waits up to 15 minutes for the validation record of the new name, so add that record to
cloudflare-iac first if it is known, or rerun the apply after adding it.

**Let a site read the assets from JavaScript** - nothing to do: `cors_allowed_origins` is `*`, because the assets
are public and are read without credentials. Replace it with a list of origins if that ever changes.

## Running OpenTofu locally

```bash
aws sso login --profile <your admin profile>
export AWS_PROFILE=<your admin profile>
cd infra
tofu init
tofu plan
```

Apply only through the `apply` workflow.
