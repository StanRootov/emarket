from confluent_kafka import Consumer, KafkaError

def create_consumer(settings) -> Consumer:
    return Consumer(settings)

def read_one_message(consumer):
    msg = consumer.poll(timeout=1.0)

    error = ""
    result = []

    if msg is None:
        error = 'timeout'
    if msg.error():
        # Ошибка или достижение конца партиции
        if msg.error().code() == KafkaError._PARTITION_EOF:
            error = "partition EOF"
        else:
            error = "Ошибка консьюмера: {msg.error()}"

    # 4. Обработка данных (Kafka хранит все в байтах, поэтому декодируем)
    key = msg.key().decode('utf-8') if msg.key() else None
    value = msg.value().decode('utf-8') if msg.value() else None

    result.append({
                    "key": key,
                    "value": value,
                    "partition": msg.partition(),
                    "offset": msg.offset(),
                    "error": error
                })

    return result

