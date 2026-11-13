from .config import config

def main():

    print("Kafka bootstrap servers: ", config.bootstrap_servers)
    print("Kafka group: ", config.group_id)
    print("Topics:")
    for i in config.topics:
        print(i)
    print("Auto commit: ", config.enable_auto_commit)
    print("Offset reset: ", config.auto_offset_reset)

if __name__ == '__main__':
    main()
