from unittest.mock import MagicMock

import pytest

from app.worker import worker
from lambdas.approve import handler as approve
from lambdas.fast_task import handler as fast
from lambdas.reaper import handler as reaper


def test_invalid_link(monkeypatch):
    monkeypatch.setattr(approve, "setting", lambda _: "expected")
    assert approve.handler({}, None)["statusCode"] == 403


def test_raise_and_record(monkeypatch):
    db = MagicMock()
    service = MagicMock()
    service.describe_auto_scaling_groups.return_value = {
        "AutoScalingGroups": [{"MaxSize": 4}]
    }
    monkeypatch.setenv("CEILING", "10")
    monkeypatch.setattr(approve, "database", db)
    monkeypatch.setattr(approve, "client", lambda _: service)
    monkeypatch.setattr(approve, "setting", lambda _: "value")
    event = {
        "queryStringParameters": {"token": "value"},
        "requestContext": {"http": {"sourceIp": "127.0.0.1"}},
    }
    assert approve.handler(event, None)["statusCode"] == 200
    service.update_auto_scaling_group.assert_called_once_with(
        AutoScalingGroupName="value", MaxSize=10
    )
    assert db.return_value.__enter__.return_value.execute.call_args.args[1] == (
        4,
        10,
        "127.0.0.1",
    )


def test_reaper_keeps_message_on_notification_error(monkeypatch):
    service = MagicMock()
    db = MagicMock()
    db.return_value.__enter__.return_value.rowcount = 1
    service.receive_message.return_value = {
        "Messages": [{"Body": '{"task_id":"example"}', "ReceiptHandle": "a"}]
    }
    service.publish.side_effect = RuntimeError()
    monkeypatch.setattr(reaper, "database", db)
    monkeypatch.setattr(reaper, "setting", str)
    monkeypatch.setattr(reaper, "client", lambda _: service)
    monkeypatch.setenv("ALERTS", "topic")
    with pytest.raises(RuntimeError):
        reaper.handler({}, None)
    service.delete_message.assert_not_called()


def test_skip_done(monkeypatch):
    db = MagicMock()
    db.return_value.__enter__.return_value.execute.return_value.fetchone.side_effect = [
        None,
        {"status": "done"},
    ]
    sqs = MagicMock()
    monkeypatch.setattr(worker, "connect", db)
    monkeypatch.setattr(worker, "client", lambda _: sqs)
    worker.process({"Body": '{"task_id":"example"}', "ReceiptHandle": "r"}, "w", "url")
    sqs.delete_message.assert_called_once_with(QueueUrl="url", ReceiptHandle="r")


def test_fast_lane_failure_retried(monkeypatch):
    db = MagicMock()
    db.return_value.__enter__.return_value.fetchone.return_value = (
        {"samples": 100, "fail": True},
    )
    monkeypatch.setattr(fast, "database", db)
    with pytest.raises(ValueError):
        fast.handler({"Records": [{"body": '{"task_id":"example"}'}]}, None)
    assert (
        "retry_count"
        in db.return_value.__enter__.return_value.execute.call_args.args[0]
    )
