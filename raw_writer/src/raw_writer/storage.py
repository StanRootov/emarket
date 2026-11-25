import pyarrow.parquet as pq
import pyarrow as pa
import boto3
import io
from botocore.client import Config
from botocore.exceptions import ClientError

RAW_SCHEMA = pa.schema([
    pa.field("topic", pa.string(), nullable=False),
    pa.field("partition", pa.int64(), nullable=False),
    pa.field("offset", pa.int64(), nullable=False),
    pa.field("kafka_timestamp_ms", pa.int64(), nullable=False),
    pa.field("ingested_at", pa.timestamp("us", tz="UTC"), nullable=False),
    pa.field("source_schema", pa.string(), nullable=False),
    pa.field("source_table", pa.string(), nullable=False),
    pa.field("operation", pa.string(), nullable=True),
    pa.field("key_json", pa.string(), nullable=True),
    pa.field("value_json", pa.string(), nullable=True)
])

def create_s3_client(endpoint, access_key, secret_key):
    s3_client = boto3.client(
        's3',
        endpoint_url=endpoint,
        aws_access_key_id=access_key,
        aws_secret_access_key=secret_key,
        config=Config(signature_version='s3v4')
    )
    return s3_client

def serialize_parquet(records):
    table = pa.Table.from_pylist(records, schema=RAW_SCHEMA)
    # Записываем таблицу в буфер в памяти
    buffer = io.BytesIO()
    pq.write_table(
                    table,
                    buffer,
                    compression="snappy",
                    use_deprecated_int96_timestamps=True,
                )
    buffer.seek(0)  # Обязательно возвращаем курсор в начало буфера перед чтением

    return buffer

def upload_parquet(s3_client, bucket, object_key, buffer):
    s3_client.upload_fileobj(
                                Fileobj=buffer,
                                Bucket=bucket,
                                Key=object_key
                            )

def verify_uploaded_object(s3_client, bucket, object_key):
    full_s3_uri = f"s3://{bucket}/{object_key}"
    try:
        response = s3_client.head_object(Bucket=bucket, Key=object_key)

        size_bytes = response["ContentLength"]
        if size_bytes > 0:
            print(
                    f"Uploaded:\n"
                    f"Полный путь: {full_s3_uri}\n"
                    f"Имя (Key): {object_key}\n"
                    f"Размер: {size_bytes} байт"
                )
        else:
            raise RuntimeError(f"Объект: {full_s3_uri} найден, но пуст")

    except ClientError as e:
        if e.response["Error"]["Code"] == "404":
            raise RuntimeError(
                f"Объект {full_s3_uri} не найден после загрузки"
            ) from e

        raise
