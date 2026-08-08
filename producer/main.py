"""Emit synthetic click / IoT-style JSON events to Kafka."""

from __future__ import annotations

import json
import logging
import os
import random
import signal
import sys
import time
import uuid
from datetime import datetime, timezone

from kafka import KafkaProducer
from kafka.errors import KafkaError

logging.basicConfig(
    level=os.getenv("LOG_LEVEL", "INFO"),
    format="%(asctime)s %(levelname)s [producer] %(message)s",
)
log = logging.getLogger("producer")

BOOTSTRAP = os.getenv("KAFKA_BOOTSTRAP_SERVERS", "kafka.kafka.svc.cluster.local:9092")
TOPIC = os.getenv("KAFKA_TOPIC", "events")
INTERVAL_SEC = float(os.getenv("PRODUCE_INTERVAL_SEC", "1.0"))
ACTIONS = ("click", "page_view", "add_to_cart", "purchase", "sensor_reading")
DEVICES = ("web", "ios", "android", "iot")

_running = True


def _stop(*_args: object) -> None:
    global _running
    _running = False


def make_event() -> dict:
    action = random.choice(ACTIONS)
    event = {
        "event_id": str(uuid.uuid4()),
        "user_id": f"user-{random.randint(1, 20)}",
        "action": action,
        "device": random.choice(DEVICES),
        "ts": datetime.now(timezone.utc).isoformat(),
    }
    if action == "sensor_reading":
        event["value"] = round(random.uniform(10.0, 40.0), 2)
        event["unit"] = "celsius"
    else:
        event["path"] = random.choice(["/", "/products", "/cart", "/checkout"])
    return event


def main() -> int:
    signal.signal(signal.SIGTERM, _stop)
    signal.signal(signal.SIGINT, _stop)

    producer = KafkaProducer(
        bootstrap_servers=BOOTSTRAP.split(","),
        client_id=os.getenv("POD_NAME", "producer"),
        acks="all",
        linger_ms=50,
        value_serializer=lambda v: json.dumps(v).encode(),
        key_serializer=lambda k: k.encode() if k is not None else None,
    )
    log.info("starting bootstrap=%s topic=%s interval=%ss", BOOTSTRAP, TOPIC, INTERVAL_SEC)

    while _running:
        event = make_event()
        try:
            future = producer.send(TOPIC, key=event["user_id"], value=event)
            meta = future.get(timeout=10)
            log.info(
                "sent topic=%s partition=%s offset=%s key=%s action=%s",
                meta.topic,
                meta.partition,
                meta.offset,
                event["user_id"],
                event["action"],
            )
        except KafkaError as exc:
            log.error("send failed: %s", exc)
        time.sleep(INTERVAL_SEC)

    producer.flush(10)
    producer.close()
    log.info("stopped")
    return 0


if __name__ == "__main__":
    sys.exit(main())
