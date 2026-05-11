output "s3_bucket_id" {
  value = aws_s3_bucket.pipeline.id
}

output "s3_bucket_arn" {
  value = aws_s3_bucket.pipeline.arn
}

output "s3_bucket_regional_domain_name" {
  value = aws_s3_bucket.pipeline.bucket_regional_domain_name
}

output "glue_test_script_s3_uri" {
  value = "s3://${aws_s3_bucket.pipeline.bucket}/${aws_s3_object.glue_test_script.key}"
}

output "glue_job_id" {
  value = aws_glue_job.pipeline.id
}

output "glue_job_arn" {
  value = aws_glue_job.pipeline.arn
}

output "glue_iam_role_arn" {
  value = aws_iam_role.glue_job.arn
}

output "glue_iam_role_name" {
  value = aws_iam_role.glue_job.name
}

output "glue_s3_policy_arn" {
  value = aws_iam_policy.glue_s3_access.arn
}

output "random_suffix" {
  value = random_string.suffix.result
}
