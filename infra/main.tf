
# ─────────────────────────────────────────────────────────────────────────────
# Remote backend — state stored in S3, locking via DynamoDB
# (Provisioned by the bootstrap/ folder)
# ─────────────────────────────────────────────────────────────────────────────
terraform {
  backend "s3" {
    bucket         = "tfstate-etl-spark-8vglqgpj"
    key            = "infra/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "tflock-etl-spark-8vglqgpj"
    encrypt        = true
  }
}

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

resource "random_string" "suffix" {
  length  = 8
  upper   = false
  special = false
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

resource "aws_s3_bucket" "pipeline" {
  bucket        = "${var.bucket_base_name}-${random_string.suffix.result}"
  force_destroy = true
}

resource "aws_s3_bucket_versioning" "pipeline" {
  bucket = aws_s3_bucket.pipeline.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "pipeline" {
  bucket = aws_s3_bucket.pipeline.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_object" "scripts_prefix_marker" {
  bucket       = aws_s3_bucket.pipeline.id
  key          = "scripts/.keep"
  content      = "scripts prefix"
  content_type = "text/plain"
}

resource "aws_s3_object" "temp_prefix_marker" {
  bucket       = aws_s3_bucket.pipeline.id
  key          = "temp/.keep"
  content      = "temp prefix"
  content_type = "text/plain"
}

resource "aws_s3_object" "output_prefix_marker" {
  bucket       = aws_s3_bucket.pipeline.id
  key          = "output/.keep"
  content      = "output prefix"
  content_type = "text/plain"
}

resource "local_file" "glue_script" {
  filename = "${path.module}/glue_test_script.py"
  content  = <<-EOT
import sys
from pyspark.context import SparkContext
from awsglue.context import GlueContext
from awsglue.job import Job
from awsglue.utils import getResolvedOptions

args = getResolvedOptions(sys.argv, ["JOB_NAME", "SOURCE_PREFIX", "OUTPUT_PREFIX"])
sc = SparkContext()
glueContext = GlueContext(sc)
spark = glueContext.spark_session
job = Job(glueContext)
job.init(args["JOB_NAME"], args)

source_path = args["SOURCE_PREFIX"]
output_path = args["OUTPUT_PREFIX"]

df = spark.read.format("csv").option("header", "true").load(source_path)
transformed = df.dropDuplicates()

transformed.write.mode("overwrite").parquet(output_path)

job.commit()
EOT
}

data "archive_file" "glue_script_zip" {
  type        = "zip"
  source_file = local_file.glue_script.filename
  output_path = "${path.module}/glue_test_script.zip"
}

resource "aws_s3_object" "glue_test_script" {
  bucket       = aws_s3_bucket.pipeline.id
  key          = "scripts/glue_test_script.zip"
  source       = data.archive_file.glue_script_zip.output_path
  content_type = "application/zip"
}

resource "aws_iam_role" "glue_job" {
  name = "${var.glue_role_base_name}-${random_string.suffix.result}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRole"
        Principal = {
          Service = "glue.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "glue_service_role" {
  role       = aws_iam_role.glue_job.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSGlueServiceRole"
}

resource "aws_iam_policy" "glue_s3_access" {
  name = "${var.glue_policy_base_name}-${random_string.suffix.result}"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "BucketList"
        Effect = "Allow"
        Action = [
          "s3:ListBucket"
        ]
        Resource = [
          aws_s3_bucket.pipeline.arn
        ]
      },
      {
        Sid    = "ObjectAccess"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = [
          "${aws_s3_bucket.pipeline.arn}/*"
        ]
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "glue_s3_access" {
  role       = aws_iam_role.glue_job.name
  policy_arn = aws_iam_policy.glue_s3_access.arn
}

resource "aws_glue_job" "pipeline" {
  name              = "${var.glue_job_base_name}-${random_string.suffix.result}"
  role_arn          = aws_iam_role.glue_job.arn
  glue_version      = "5.0"
  number_of_workers = 2
  worker_type       = "G.1X"
  timeout           = 60
  max_retries       = 0

  command {
    name            = "glueetl"
    python_version  = "3"
    script_location = "s3://${aws_s3_bucket.pipeline.bucket}/scripts/glue_test_script.zip"
  }

  default_arguments = {
    "--job-language"   = "python"
    "--SOURCE_PREFIX"  = "s3://${aws_s3_bucket.pipeline.bucket}/input/"
    "--OUTPUT_PREFIX"  = "s3://${aws_s3_bucket.pipeline.bucket}/output/"
    "--TempDir"        = "s3://${aws_s3_bucket.pipeline.bucket}/temp/"
    "--enable-metrics" = ""
  }

  depends_on = [
    aws_s3_object.glue_test_script,
    aws_iam_role_policy_attachment.glue_service_role,
    aws_iam_role_policy_attachment.glue_s3_access
  ]
}
