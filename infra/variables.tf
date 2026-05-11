variable "aws_region" {
  type        = string
  description = "AWS region for deployment."
}

variable "bucket_base_name" {
  type        = string
  description = "Base name for the S3 bucket."
}

variable "glue_role_base_name" {
  type        = string
  description = "Base name for the Glue IAM role."
}

variable "glue_policy_base_name" {
  type        = string
  description = "Base name for the Glue S3 access policy."
}

variable "glue_job_base_name" {
  type        = string
  description = "Base name for the Glue job."
}
