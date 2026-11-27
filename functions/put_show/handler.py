"""Consumer of show-writes.fifo: one SQS message = one PUT from the API.

The message is exactly what API Gateway sent (see infra/put_show.tf):
    body                         the client's JSON, unchanged
    attributes.MessageGroupId    show_id from the path
    messageAttributes.season     season number from the path (string)
    messageAttributes.episode    episode number from the path (string)
"""

import json
import os

import boto3
from aws_lambda_powertools import Logger
from aws_lambda_powertools.event_handler.exceptions import BadRequestError
from aws_lambda_powertools.utilities.batch import (
    SqsFifoPartialProcessor,
    process_partial_response,
)
from aws_lambda_powertools.utilities.data_classes.sqs_event import SQSRecord
from shows.keys import episode_sk, show_pk
from shows.models import EpisodeResponse, InvalidItem
from shows.params import parse_number

table = boto3.resource("dynamodb").Table(os.environ["TABLE_NAME"])
logger = Logger()

# FIFO: when a message fails, the later messages of the SAME show are returned
# to the queue too, so they can't overtake it. skip_group_on_error=True keeps
# processing the other shows in the batch instead of failing everything after.
processor = SqsFifoPartialProcessor(skip_group_on_error=True)


def _attribute(record: SQSRecord, name: str) -> str:
    attribute = record.message_attributes[name]
    if attribute is None:
        # Only the episode route exists, and its template always sets both:
        # a missing attribute is a bug in the template, not client input.
        raise KeyError(f"message attribute {name!r} missing")
    return attribute.string_value


def _episode_item(record: SQSRecord) -> dict:
    """The DynamoDB item for one message.

    Raises BadRequestError (bad season/episode in the path), InvalidItem (bad
    body fields) or ValueError from json (body isn't JSON) for client input.
    """
    show_id = record.attributes.message_group_id
    season = parse_number(_attribute(record, "season"), "season")
    episode = parse_number(_attribute(record, "episode"), "episode")
    model = EpisodeResponse.from_request(record.json_body, season, episode)
    return {
        "pk": show_pk(show_id),
        "sk": episode_sk(season, episode),
        **model.to_item(),
    }


def record_handler(record: SQSRecord) -> None:
    try:
        item = _episode_item(record)
    except (BadRequestError, InvalidItem, json.JSONDecodeError) as e:
        # Bad client input: retrying can't fix it, so drop it (return = success → SQS deletes it).
        # The client already got a 202, so this log line is the only trace of the lost write.
        logger.warning(
            "dropping invalid write",
            extra={
                "message_id": record.message_id,
                "show_id": record.attributes.message_group_id,
                "reason": str(e),
            },
        )
        return

    table.put_item(Item=item)


@logger.inject_lambda_context
def lambda_handler(event, context):
    return process_partial_response(
        event=event,
        record_handler=record_handler,
        processor=processor,
        context=context,
    )
