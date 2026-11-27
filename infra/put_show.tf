resource "aws_iam_role" "put_show_api" {
  name = "put-show-api"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "apigateway.amazonaws.com" } # API Gateway, not Lambda
    }]
  })
}

resource "aws_iam_role_policy" "put_show_api_send" {
  name = "send-show-writes"
  role = aws_iam_role.put_show_api.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow",
      Action   = "sqs:SendMessage"
      Resource = aws_sqs_queue.show_writes.arn # the ARN, not the URL
  }] })
}

resource "aws_api_gateway_method" "put_episode" {
  rest_api_id   = aws_api_gateway_rest_api.shows.id
  resource_id   = aws_api_gateway_resource.episode.id
  http_method   = "PUT"
  authorization = "NONE"
}

data "aws_caller_identity" "current" {}

resource "aws_api_gateway_integration" "put_episode" {
  rest_api_id             = aws_api_gateway_rest_api.shows.id
  resource_id             = aws_api_gateway_resource.episode.id
  http_method             = aws_api_gateway_method.put_episode.http_method
  type                    = "AWS"
  integration_http_method = "POST"
  uri                     = "arn:aws:apigateway:us-east-1:sqs:path/${data.aws_caller_identity.current.account_id}/${aws_sqs_queue.show_writes.name}"
  credentials             = aws_iam_role.put_show_api.arn

  request_parameters = {
    "integration.request.header.Content-Type" = "'application/x-www-form-urlencoded'"
  }
  passthrough_behavior = "NEVER"
  # The body goes to SQS unchanged; the path values travel next to it:
  # show_id as the FIFO group (one write per show at a time), season and
  # episode as message attributes. The writer tells the item kind from which
  # attributes are present (show: none, season: season, episode: both).
  # join("&") only keeps this readable: the template is one form-encoded line.
  request_templates = {
    "application/json" = join("&", [
      "Action=SendMessage",
      "MessageBody=$util.urlEncode($input.body)",
      "MessageGroupId=$util.urlEncode($input.params('show_id'))",
      # Content-based dedup hashes only the body, so the same body PUT to E01
      # and E02 would be dropped as a duplicate. One ID per request instead;
      # PUT is idempotent, so a repeated write is harmless.
      "MessageDeduplicationId=$context.requestId",
      "MessageAttribute.1.Name=season",
      "MessageAttribute.1.Value.DataType=String",
      "MessageAttribute.1.Value.StringValue=$util.urlEncode($input.params('season'))",
      "MessageAttribute.2.Name=episode",
      "MessageAttribute.2.Value.DataType=String",
      "MessageAttribute.2.Value.StringValue=$util.urlEncode($input.params('episode'))",
    ])
  }
}

# Non-proxy integration: API Gateway, not the backend, picks the status code.
# Method responses declare which codes the route can return.
resource "aws_api_gateway_method_response" "put_episode_202" {
  rest_api_id = aws_api_gateway_rest_api.shows.id
  resource_id = aws_api_gateway_resource.episode.id
  http_method = aws_api_gateway_method.put_episode.http_method
  status_code = "202"
}

resource "aws_api_gateway_method_response" "put_episode_500" {
  rest_api_id = aws_api_gateway_rest_api.shows.id
  resource_id = aws_api_gateway_resource.episode.id
  http_method = aws_api_gateway_method.put_episode.http_method
  status_code = "500"
}

# Integration responses map SQS's HTTP status to one of those codes.
# Referencing the method response's status_code makes Terraform create it first.
resource "aws_api_gateway_integration_response" "put_episode_202" {
  rest_api_id        = aws_api_gateway_rest_api.shows.id
  resource_id        = aws_api_gateway_resource.episode.id
  http_method        = aws_api_gateway_method.put_episode.http_method
  status_code        = aws_api_gateway_method_response.put_episode_202.status_code
  selection_pattern  = "2\\d{2}" # SQS answered 2xx
  response_templates = { "application/json" = "{\"status\": \"accepted\"}" }
  depends_on         = [aws_api_gateway_integration.put_episode]
}

# No selection_pattern = the default: anything else (e.g. SQS 403 from a wrong
# role) becomes 500, never a misleading 202.
resource "aws_api_gateway_integration_response" "put_episode_500" {
  rest_api_id = aws_api_gateway_rest_api.shows.id
  resource_id = aws_api_gateway_resource.episode.id
  http_method = aws_api_gateway_method.put_episode.http_method
  status_code = aws_api_gateway_method_response.put_episode_500.status_code
  depends_on  = [aws_api_gateway_integration.put_episode]
}

# --- put_show Lambda: SQS → DynamoDB (the queue's consumer) -----------------

# Lambda polls the queue as the put_show role and calls the function with
# batches; it deletes the messages the handler didn't report as failed.
resource "aws_lambda_event_source_mapping" "put_show" {
  event_source_arn        = aws_sqs_queue.show_writes.arn
  function_name           = aws_lambda_function.put_show.arn
  batch_size              = 10                          # the maximum for FIFO queues
  function_response_types = ["ReportBatchItemFailures"] # honour the handler's batchItemFailures
}

resource "aws_iam_role" "put_show" {
  name = "put-show"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "put_show_logs" {
  role       = aws_iam_role.put_show.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "put_show_write" {
  name = "write-shows"
  role = aws_iam_role.put_show.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",    # Lambda polls the queue as this role
          "sqs:DeleteMessage",     # … and deletes a batch after success
          "sqs:GetQueueAttributes" # … and reads queue settings
        ]
        Resource = aws_sqs_queue.show_writes.arn
      },
      {
        Effect   = "Allow"
        Action   = ["dynamodb:PutItem"] # PUT replaces the whole item
        Resource = aws_dynamodb_table.shows.arn
      },
    ]
  })
}

resource "aws_lambda_function" "put_show" {
  function_name = "put_show"
  role          = aws_iam_role.put_show.arn
  runtime       = "python3.12"
  handler       = "handler.lambda_handler"
  # Raise the queue's visibility_timeout_seconds (≥ 6 × this) BEFORE raising
  # this: Lambda only checks the rule when the event source mapping is created.
  timeout = 30

  environment {
    variables = { TABLE_NAME = aws_dynamodb_table.shows.name }
  }

  s3_bucket = aws_s3_bucket.some_bucket.id
  s3_key    = aws_s3_object.placeholder.key

  lifecycle {
    ignore_changes = [s3_bucket, s3_key, s3_object_version, source_code_hash]
  }
}

