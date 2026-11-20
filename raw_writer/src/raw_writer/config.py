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
@dataclass(frozen=True)
class MinioSettings:
    endpoint: str
    access_key: str
    secret_key: str
    bucket: str
@dataclass(frozen=True)
class AppSettings:
    kafka: KafkaSettings
    minio: MinioSettings
    max_batch_size: int
    max_batch_wait_time: int


def load_config() -> AppSettings:
    load_dotenv()

    raw_topics = os.getenv("KAFKA_TOPICS", "")
    topics_list = [t.strip() for t in raw_topics.split(",") if t.strip()]

    kafka_settings = KafkaSettings(
        bootstrap_servers=os.getenv("KAFKA_BOOTSTRAP_SERVERS", "localhost:9092"),
        group_id=os.getenv("KAFKA_GROUP", "emarket-raw-writer-v1"),
        auto_offset_reset=os.getenv("KAFKA_AUTO_OFFSET_RESET", "earliest"),
        topics=topics_list,
        enable_auto_commit=os.getenv("KAFKA_ENABLE_AUTO_COMMIT", "False").lower()
        in ("true", "1", "yes"),
    )

    minio_settings = MinioSettings(
        endpoint=os.getenv("MINIO_ENDPOINT", "http://localhost:9000"),
        access_key=os.getenv("MINIO_ROOT_USER"),
        secret_key=os.getenv("MINIO_ROOT_PASSWORD"),
        bucket=os.getenv("MINIO_BUCKET", "emarket-raw")
    )

    return AppSettings(
        kafka=kafka_settings,
        minio=minio_settings,
        max_batch_size=int(os.getenv("MAX_BATCH_SIZE", "1000")),
        max_batch_wait_time=int(os.getenv("MAX_BATCH_WAIT_TIME", "5"))
    )
