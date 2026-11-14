import os
from dataclasses import dataclass, field
from dotenv import load_dotenv


@dataclass(frozen=True)
class KafkaSettings:
    bootstrap_servers: str
    group_id: str
    auto_offset_reset: str
    topics: list[str] = field(default_factory=list)
    enable_auto_commit: bool = False


def load_config() -> KafkaSettings:
    load_dotenv()

    raw_topics = os.getenv("KAFKA_TOPICS", "")
    topics_list = [t.strip() for t in raw_topics.split(",") if t.strip()]

    return KafkaSettings(
        bootstrap_servers=os.getenv("KAFKA_BOOTSTRAP_SERVERS", "localhost:9092"),
        group_id=os.getenv("KAFKA_GROUP", "emarket-raw-writer-v1"),
        auto_offset_reset=os.getenv("KAFKA_AUTO_OFFSET_RESET", "earliest"),
        topics=topics_list,
        enable_auto_commit=os.getenv("KAFKA_ENABLE_AUTO_COMMIT", "False").lower()
        in ("true", "1", "yes"),
    )
