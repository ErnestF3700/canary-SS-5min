terraform {
  required_version = ">= 1.6.0"
  required_providers {
    aws     = { source = "hashicorp/aws", version = ">= 5.0" }
    random  = { source = "hashicorp/random", version = ">= 3.5" }
    archive = { source = "hashicorp/archive", version = ">= 2.4" }
  }
}

provider "aws" {
  region = var.aws_region
}

########################
# Zmienne
########################

# Wstaw tu najnowszy wspierany runtime, np. "syn-nodejs-puppeteer-<najnowszy>"


########################
# S3 na kod i artefakty (zrzuty ekranu)
########################
resource "random_id" "suffix" { byte_length = 3 }

locals {
  bucket_name = "cw-synthetics-${random_id.suffix.hex}"
}

resource "aws_s3_bucket" "synthetics" {
  bucket        = local.bucket_name
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "synthetics" {
  bucket                  = aws_s3_bucket.synthetics.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "synthetics" {
  bucket = aws_s3_bucket.synthetics.id
  versioning_configuration { status = "Enabled" }
}

# Pakowanie skryptu JS do ZIP
data "archive_file" "canary_zip" {
  type        = "zip"
  output_path = "${path.module}/build/canary.zip"
  source {
    filename = "index.js"
    content  = templatefile("${path.module}/canary.js.tftpl", { url = var.target_url })
  }
}

resource "aws_s3_object" "canary_zip" {
  bucket = aws_s3_bucket.synthetics.id
  key    = "code/${var.canary_name}.zip"
  source = data.archive_file.canary_zip.output_path
  etag   = filemd5(data.archive_file.canary_zip.output_path)
}

########################
# IAM rola dla canary
########################
data "aws_iam_policy_document" "assume" {
  statement {
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com", "synthetics.amazonaws.com"]
    }
    actions = ["sts:AssumeRole"]
  }
}

resource "aws_iam_role" "canary" {
  name               = "${var.canary_name}-role"
  assume_role_policy = data.aws_iam_policy_document.assume.json
}

data "aws_iam_policy_document" "canary_policy" {
  # zapis zrzutów ekranu / artefaktów do S3 i odczyt paczki z kodem
  statement {
    sid     = "S3ArtifactsWrite"
    effect  = "Allow"
    actions = ["s3:PutObject", "s3:AbortMultipartUpload", "s3:ListBucket", "s3:GetBucketLocation"]
    resources = [
      aws_s3_bucket.synthetics.arn,
      "${aws_s3_bucket.synthetics.arn}/*"
    ]
  }
  statement {
    sid       = "ReadCodeZip"
    effect    = "Allow"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_object.canary_zip.arn}"]
  }
  # CloudWatch Logs + metryki (standard w Synthetics)
  statement {
    sid       = "CWLogs"
    effect    = "Allow"
    actions   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:aws:logs:*:*:*"]
  }
  statement {
    sid       = "CWMetrics"
    effect    = "Allow"
    actions   = ["cloudwatch:PutMetricData"]
    resources = ["*"]
  }
  # (opcjonalnie) X-Ray
  statement {
    sid       = "XRay"
    effect    = "Allow"
    actions   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "canary_policy" {
  name   = "${var.canary_name}-inline"
  role   = aws_iam_role.canary.id
  policy = data.aws_iam_policy_document.canary_policy.json
}

########################
# Canary (co 5 minut)
########################
resource "aws_synthetics_canary" "this" {
  name                 = var.canary_name
  artifact_s3_location = "s3://${aws_s3_bucket.synthetics.bucket}/artifacts/"
  execution_role_arn   = aws_iam_role.canary.arn

  # handler to funkcja exports.handler z index.js
  handler         = "index.handler"
  runtime_version = var.runtime_version

  # Skąd wziąć ZIP ze skryptem JS
  s3_bucket  = aws_s3_bucket.synthetics.bucket
  s3_key     = aws_s3_object.canary_zip.key
  s3_version = aws_s3_object.canary_zip.version_id

  # Odpal od razu i trzymaj artefakty 30 dni
  start_canary             = true
  success_retention_period = 30
  failure_retention_period = 30

  # co 5 minut
  schedule {
    expression = "rate(5 minutes)"
  }

  run_config {
    timeout_in_seconds = 60
    memory_in_mb       = 960
    active_tracing     = false
  }

  depends_on = [aws_iam_role_policy.canary_policy]
  tags       = { Name = var.canary_name }
}

output "artifact_bucket" { value = aws_s3_bucket.synthetics.bucket }
output "canary_name" { value = aws_synthetics_canary.this.name }
