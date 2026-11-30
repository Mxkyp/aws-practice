resource "aws_sqs_queue" "show_writes" {
  name                        = "show-writes.fifo"
  fifo_queue                  = true
  content_based_deduplication = true
  visibility_timeout_seconds  = 180 # AWS: at least 6 × the put_show Lambda's timeout (30 s)

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.show_writes_dlq.arn
    maxReceiveCount     = 5 # 5 failed attempts → moved to the DLQ
  })
}

# SQS moves messages here itself (redrive); the consumer needs no permission on it.
resource "aws_sqs_queue" "show_writes_dlq" {
  name                      = "show-writes-dlq.fifo" # a FIFO queue's DLQ must be FIFO too
  fifo_queue                = true
  message_retention_seconds = 1209600 # 14 days, the maximum. FIFO resets the enqueue timestamp on redrive
}

resource "aws_sqs_queue" "uploads_queue" {
  name                        = "uploads-queue"
  visibility_timeout_seconds  = 180 

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.uploads_queue_dlq.arn
    maxReceiveCount     = 5 
  })
}

resource "aws_sqs_queue" "uploads_queue_dlq" {
  name                      = "uploads-queue-dlq"
  message_retention_seconds = 1209600 
}

resource "aws_sqs_queue_policy" "bucket_send_message" {
  queue_url = aws_sqs_queue.uploads_queue.id
  
  policy = jsonencode({
    Version = "2012-10-17" 
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "s3.amazonaws.com"
      }
      Action   = "SQS:SendMessage"
      Resource = aws_sqs_queue.uploads_queue.arn
      Condition = {
        ArnLike = {
          "aws:SourceArn" = aws_s3_bucket.uploads_bucket.arn
        }
      }
    }]
  })

}
