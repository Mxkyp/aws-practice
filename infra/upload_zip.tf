resource "aws_iam_role" "upload_zip" {
  name = "upload-zip"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "upload_zip_logs" {
  role       = aws_iam_role.upload_zip.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "upload_zip_fetch_s3" {
  name = "fetch-zip"
  role = aws_iam_role.upload_zip.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["s3:getObject"]
      Resource = "${aws_s3_bucket.uploads_bucket.arn}/uploads/*"
    }]
  })
}


resource "aws_iam_role_policy" "upload_report_s3" {
  name = "upload-report"
  role = aws_iam_role.upload_zip.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["s3:putObject"]
      Resource = "${aws_s3_bucket.uploads_bucket.arn}/reports/*"
    }]
  })
}

resource "aws_iam_role_policy" "read_sqs" {
  name = "upload-read-sqs"
  role = aws_iam_role.upload_zip.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes"]
      Resource = aws_sqs_queue.uploads_queue.arn
    }]
  })
}

resource "aws_lambda_event_source_mapping" "upload_zip" {
  depends_on = [aws_iam_role_policy.read_sqs]

  event_source_arn        = aws_sqs_queue.uploads_queue.arn
  function_name           = aws_lambda_function.upload_zip.arn
  batch_size              = 1
  function_response_types = ["ReportBatchItemFailures"]
}

resource "aws_lambda_function" "upload_zip" {
  function_name                  = "upload_zip"
  role                           = aws_iam_role.upload_zip.arn
  runtime                        = "python3.12"
  reserved_concurrent_executions = 1
  handler                        = "handler.lambda_handler"

  environment {
    variables = { BUCKET_NAME = aws_s3_bucket.uploads_bucket.id }
  }

  s3_bucket = aws_s3_bucket.some_bucket.id
  s3_key    = aws_s3_object.placeholder.key

  lifecycle {
    ignore_changes = [s3_bucket, s3_key, s3_object_version, source_code_hash]
  }
}
