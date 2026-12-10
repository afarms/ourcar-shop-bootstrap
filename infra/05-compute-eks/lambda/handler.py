"""Keep pending SQS records unacknowledged until the real handler is deployed."""


def handler(event, _context):
    return {
        "batchItemFailures": [
            {"itemIdentifier": record["messageId"]} for record in event["Records"]
        ]
    }
