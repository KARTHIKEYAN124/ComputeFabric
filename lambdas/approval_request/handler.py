import os

from app.common.config import client, setting


def handler(event, context):
    url = os.environ["APPROVAL_URL"] + "#token=" + setting("approval/token")
    client("sns").publish(
        TopicArn=os.environ["ALERTS"],
        Subject="ComputeFabric capacity approval",
        Message=f"Workers are at capacity. Confirming on the linked page raises the maximum to {os.environ['CEILING']} and may incur costs. Keep this link private.\n{url}",
    )
