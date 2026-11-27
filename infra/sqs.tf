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
