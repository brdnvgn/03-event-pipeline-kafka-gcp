"""Consume events, aggregate counts by action, log rolling totals."""

from __future__ import annotations

import json
import logging
import os
import signal
import sys
import time
from collections import Counter

from kafka import KafkaConsumer
from kafka.errors import KafkaError

logging.basicConfig(
    level=os.getenv("LOG_LEVEL", "INFO"),
    format="%(asctime)s %(levelname)s [consumer] %(message)s",
)
log = logging.getLogger("consumer")

BOOTSTRAP = os.getenv("KAFKA_BOOTSTRAP_SERVERS", "kafka.kafka.svc.cluster.local:9092")
TOPIC = os.getenv("KAFKA_TOPIC", "events")
GROUP_ID = os.getenv("KAFKA_GROUP_ID", "events-workers")
STATS_EVERY_SEC = float(os.getenv("STATS_EVERY_SEC", "10"))

_running = True


def _stop(*_args: object) -> None:
    global _running
    _running = False


def transform(event: dict) -> dict:
    """Normalize payload: keep core fields, derive a simple category."""
    action = event.get("action", "unknown")
    category = "iot" if action == "sensor_reading" else "web"
    return {
        "event_id": event.get("event_id"),
        "user_id": event.get("user_id"),
        "action": action,
        "category": category,
        "device": event.get("device"),
        "ts": event.get("ts"),
    }


def main() -> int:
    signal.signal(signal.SIGTERM, _stop)
    signal.signal(signal.SIGINT, _stop)

    consumer = KafkaConsumer(
        TOPIC,
        bootstrap_servers=BOOTSTRAP.split(","),
        group_id=GROUP_ID,
        client_id=os.getenv("POD_NAME", "consumer"),
        auto_offset_reset="earliest",
        enable_auto_commit=True,
        value_deserializer=lambda v: json.loads(v.decode()),
        key_deserializer=lambda k: k.decode() if k is not None else None,
        consumer_timeout_ms=1000,
    )
    log.info("starting bootstrap=%s topic=%s group=%s", BOOTSTRAP, TOPIC, GROUP_ID)

    counts: Counter[str] = Counter()
    total = 0
    next_stats = time.monotonic() + STATS_EVERY_SEC

    try:
        while _running:
            try:
                polled = consumer.poll(timeout_ms=1000)
            except KafkaError as exc:
                log.error("poll failed: %s", exc)
                time.sleep(1)
                continue

            for _tp, messages in polled.items():
                for msg in messages:
                    if not isinstance(msg.value, dict):
                        log.warning("skip non-json message partition=%s", msg.partition)
                        continue
                    out = transform(msg.value)

                    counts[out["action"]] += 1
                    total += 1
                    log.info(
                        "consumed partition=%s offset=%s action=%s user=%s category=%s",
                        msg.partition,
                        msg.offset,
                        out["action"],
                        out["user_id"],
                        out["category"],
                    )

            now = time.monotonic()
            if now >= next_stats:
                log.info("stats total=%s by_action=%s", total, dict(counts))
                next_stats = now + STATS_EVERY_SEC
    finally:
        log.info("final stats total=%s by_action=%s", total, dict(counts))
        consumer.close()
        log.info("stopped")

    return 0


if __name__ == "__main__":
    sys.exit(main())
