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
      Resource = aws_sqs_queue.show_writes.arn   # the ARN, not the URL
  }]})
}
