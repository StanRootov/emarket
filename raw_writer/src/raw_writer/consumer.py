import time
from confluent_kafka import Consumer, KafkaError, TopicPartition

def create_consumer(settings) -> Consumer:
    return Consumer(settings)

def read_one_message(consumer):
    msg = consumer.poll(timeout=1.0)

    if msg is not None and msg.error():
        raise RuntimeError(f"Ошибка консьюмера: {msg.error()}")

    return msg

def read_batch(consumer, max_batch_size, max_batch_wait_time):
    batch = []
    batch_size = 0
    last_msg_time = time.monotonic()
    msg = None

    while batch_size < max_batch_size:
        msg = consumer.poll(timeout=5.0)

        if msg is None:
            if time.monotonic() - last_msg_time > max_batch_wait_time:
                break
            else:
                continue

        if msg.error():
            if msg.error().code() == KafkaError._PARTITION_EOF:
                continue
            raise RuntimeError(f"Ошибка консьюмера: {msg.error()}")
        else:
            batch.append(msg)
            batch_size+=1

    return batch

def build_commit_offsets(msg_batch) -> list[TopicPartition]:
    max_offsets: dict[tuple[str, int], int] = {}

    for msg in msg_batch:
        key = (msg.topic(), msg.partition())
        max_offsets[key] = max(msg.offset(), max_offsets.get(key, -1))

    return [
        TopicPartition(topic=topic, partition=partition, offset=max_offset + 1)
        for (topic, partition), max_offset in max_offsets.items()
    ]


