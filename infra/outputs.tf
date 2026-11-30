output "lambda_bucket_name" {
  description = "Name of the S3 bucket used to store function code."

  value = aws_s3_bucket.some_bucket.id
}

output "get_show_function_name" {
  value = aws_lambda_function.get_show.function_name
}

output "table_name" {
  description = "DynamoDB table the API reads and writes; tests use it to set up their own items."
  value       = aws_dynamodb_table.shows.name
}

output "show_writes_queue_url" {
  description = "FIFO queue for show writes (PUT now, ZIP ingest later). The host is sqs.us-east-1.amazonaws.com even on the emulator."
  value       = aws_sqs_queue.show_writes.url
}

output "uploads_queue_url" {
  description = "queue for zip inputs and reports. "
  value       = aws_sqs_queue.uploads_queue.url
}

output "api_invoke_url" {
  description = "Stage URL on aws-emulator (api id + stage in the path; *.execute-api hosts don't resolve locally)"
  value       = "https://127.0.0.1:9297/_aws/execute-api/${aws_api_gateway_rest_api.shows.id}/${aws_api_gateway_deployment.shows.stage_name}"
}

