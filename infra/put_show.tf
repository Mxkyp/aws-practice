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
  request_templates = {
    "application/json" = "Action=SendMessage&MessageGroupId=$util.urlEncode($input.params('show_id'))&MessageBody=$util.urlEncode($input.body)"
  }
}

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

