import signal
from datetime import datetime, timezone
from .config import load_config
from .consumer import create_consumer, read_batch, build_commit_offsets
from .raw_record import build_raw_record
from .storage import create_s3_client, serialize_parquet, upload_parquet, verify_uploaded_object

stop_requested = False

def handle_shutdown_signal(signum, _frame):
    global stop_requested
    signal_name = signal.Signals(signum).name
    print(f"\nПолучен сигнал {signal_name}. Завершаем текущий батч и останавливаемся...")
    stop_requested = True

def process_batch(consumer, msg_batch, s3_client, bucket):
    raw_records = [build_raw_record(msg) for msg in msg_batch]

    group_records = {}

    for record in raw_records:
        raw_kafka_date = datetime.fromtimestamp(record["kafka_timestamp_ms"] / 1000, tz=timezone.utc)
        kafka_date = raw_kafka_date.strftime("%Y-%m-%d")
        kafka_hour = raw_kafka_date.strftime("%H")
        key = (record["topic"], record["source_schema"], record["source_table"], record["partition"], kafka_date, kafka_hour)

        if key not in group_records:
            group_records[key] = []

        group_records[key].append(record)

    for key, record_list in group_records.items():
        offsets = [record["offset"] for record in record_list]
        min_offset = min(offsets)
        max_offset = max(offsets)
        schema = key[1]
        table = key[2]
        partition = key[3]
        kafka_date = key[4]
        kafka_hour = key[5]

        object_key = (
                        f"cdc/{schema}/{table}/"
                        f"dt={kafka_date}_"
                        f"hour={kafka_hour}_"
                        f"partition={partition}_"
                        f"offsets={min_offset}-{max_offset}.parquet"
                    )
        buffer = serialize_parquet(records = record_list)

        upload_parquet(
            s3_client = s3_client,
            bucket = bucket,
            object_key = object_key,
            buffer = buffer)

        verify_uploaded_object(
            s3_client=s3_client,
            bucket=bucket,
            object_key=object_key)

    commit_offsets = build_commit_offsets(msg_batch = msg_batch)

    if commit_offsets:
        # raise RuntimeError("DEMO: Симулируем ошибку коммита в Kafka после успешной загрузки в MinIO")
        commit_result = consumer.commit(offsets=commit_offsets, asynchronous=False)

        if commit_result:
            for tp in commit_result:
                if tp.error is not None:
                    raise RuntimeError(
                                        f"Ошибка коммита для топика={tp.topic}, партиция={tp.partition}, "
                                        f"offset={tp.offset}: {tp.error} (код: {tp.error.code()})"
                                    )
                else:
                    print(f"Успешно: {tp.topic}[{tp.partition}] -> {tp.offset}")

def main():
    # Регистрируем обработчик для SIGINT (Ctrl+C) и SIGTERM (docker stop / k8s)
    signal.signal(signal.SIGTERM, handle_shutdown_signal)
    signal.signal(signal.SIGINT, handle_shutdown_signal)

    config = load_config()

    kafka_settings = {
                'bootstrap.servers': config.kafka.bootstrap_servers,
                'group.id': config.kafka.group_id,
                'auto.offset.reset': config.kafka.auto_offset_reset,  # Start from beginning if no offset exists
                'enable.auto.commit': config.kafka.enable_auto_commit        # Automatically commit offsets periodically
            }
    # MinIO settings
    bucket = config.minio.bucket

    consumer = create_consumer(settings = kafka_settings)
    print("Consumer created")

    try:
        consumer.subscribe(config.kafka.topics)

        s3_client = create_s3_client(
            endpoint=config.minio.endpoint,
            access_key=config.minio.access_key,
            secret_key=config.minio.secret_key,
        )
        # пока не придет сигнал остановки
        while not stop_requested:
            msg_batch = read_batch(
                consumer = consumer,
                max_batch_size = config.max_batch_size,
                max_batch_wait_time = config.max_batch_wait_time)

            if msg_batch is None or len(msg_batch) == 0:
                continue

            process_batch(consumer = consumer,
                          msg_batch = msg_batch,
                          s3_client = s3_client,
                          bucket = bucket)

    finally:
        consumer.close()
        print("Consumer closed")

if __name__ == '__main__':
    main()
