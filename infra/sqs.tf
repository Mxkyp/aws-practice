resource "aws_sqs_queue" "show_writes" {
    name                        = "show-writes.fifo"
    fifo_queue                  = true
    content_based_deduplication = true
}
