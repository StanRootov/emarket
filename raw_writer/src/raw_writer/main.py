from .config import load_config
from .consumer import create_consumer, read_one_message

def main():
    config = load_config()

    settings = {
                'bootstrap.servers': config.bootstrap_servers,
                'group.id': config.group_id,
                'auto.offset.reset': config.auto_offset_reset,  # Start from beginning if no offset exists
                'enable.auto.commit': config.enable_auto_commit        # Automatically commit offsets periodically
            }
    try:
        consumer = create_consumer(settings)

        print("Consumer created")

        consumer.subscribe(config.topics)

        print("Subscribed to:")
        for i in config.topics:
            print(i)

        result = read_one_message(consumer)

        print(result)
    finally:
        consumer.close()

if __name__ == '__main__':
    main()
