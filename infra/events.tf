resource "aws_s3_bucket_notification" "uploads_notification" {
  bucket = aws_s3_bucket.uploads_bucket.id
  depends_on = [aws_sqs_queue_policy.bucket_send_message]
  queue {
    queue_arn     = aws_sqs_queue.uploads_queue.arn
    events        = ["s3:ObjectCreated:*"]
    filter_prefix = "uploads/"
    filter_suffix = ".zip"
  }
}
