import json
import os
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen
from pathlib import Path


BASE_DIR = Path(__file__).resolve().parent
config_path = BASE_DIR.parent / "connect"
CONNECT_URL = os.getenv("CONNECT_URL", "http://localhost:8083")

def wait_for_connector_running(
    connect_url: str,
    connector_name: str,
    wait_timeout: int = 60
) -> None:
    started_at = time.monotonic()

    while True:
        if time.monotonic() - started_at >= wait_timeout:
            raise RuntimeError(
                f"Коннектор {connector_name} не смог стартовать "
                f"за {wait_timeout} сек."
            )

        try:
            with urlopen(
                f"{connect_url}/connectors/{connector_name}/status",
                timeout=5
            ) as response:
                status = json.loads(
                    response.read().decode("utf-8")
                )

        except HTTPError as error:
            if error.code == 404:
                print(
                    f"Ждем {connector_name}: статус еще недоступен"
                )
                time.sleep(2)
                continue

            raise

        connector_state = status["connector"]["state"]
        task_states = [
            task["state"] for task in status["tasks"]
        ]

        if (
            connector_state == "RUNNING"
            and task_states
            and all(state == "RUNNING" for state in task_states)
        ):
            print(f"Коннектор {connector_name}: RUNNING")
            return

        if (
            connector_state == "FAILED"
            or any(state == "FAILED" for state in task_states)
        ):
            raise RuntimeError(
                f"Коннектор {connector_name} завершился с ошибкой"
            )

        print(
            f"Ждем {connector_name}: "
            f"connector={connector_state}, tasks={task_states}"
        )
        time.sleep(2)

def update_connector(
    connect_url: str,
    connector_name: str,
    connector_config: dict
) -> None:
    body = json.dumps(connector_config["config"]).encode("utf-8")

    request = Request(
        f"{connect_url}/connectors/{connector_name}/config",
        data=body,
        headers={"Content-Type": "application/json"},
        method="PUT",
    )

    try:
        with urlopen(request, timeout=10) as response:
            if response.status != 200:
                raise RuntimeError(
                    f"Не удалось обновить connector: HTTP {response.status}"
                )

    except HTTPError as error:
        error_body = error.read().decode("utf-8")
        raise RuntimeError(
            f"Kafka Connect вернул HTTP {error.code}: {error_body}"
        ) from error

def create_connector(connect_url: str, connector_config: dict) -> None:
    body = json.dumps(connector_config).encode("utf-8")

    request = Request(
        f"{connect_url}/connectors",
        data=body,
        headers={"Content-Type": "application/json"},
        method="POST",
    )

    try:
        with urlopen(request, timeout=10) as response:
            if response.status not in (200, 201):
                raise RuntimeError(
                    f"Не удалось создать connector: HTTP {response.status}"
                )

    except HTTPError as error:
        error_body = error.read().decode("utf-8")
        raise RuntimeError(
            f"Kafka Connect вернул HTTP {error.code}: {error_body}"
        ) from error


def connector_exists(connect_url: str, connector_name: str) -> bool:
    try:
        with urlopen(
            f"{connect_url}/connectors/{connector_name}",
            timeout=5
        ) as response:
            return response.status == 200

    except HTTPError as error:
        if error.code == 404:
            return False

        raise

def wait_for_connect(url: str, timeout: int = 60) -> None:
    started_at = time.monotonic()

    while True:
        try:
            with urlopen(f"{url}/connectors", timeout=5) as response:
                if response.status == 200:
                    print("Kafka Connect готов")
                    return

        except URLError:
            pass

        if time.monotonic() - started_at >= timeout:
            raise RuntimeError(
                f"Kafka Connect не стал доступен за {timeout} сек."
            )

        print("Ждем Kafka Connect...")
        time.sleep(2)

def load_connector(path: str) -> dict:
    text = Path(path).read_text(encoding="utf-8")
    rendered = os.path.expandvars(text)

    if "${" in rendered:
        raise ValueError(f"Не все переменные окружения подставлены в {path}")

    return json.loads(rendered)

wait_for_connect(CONNECT_URL)

for config_file in sorted(config_path.glob("*.json")):
    connector_config = load_connector(config_file)
    connector_name = connector_config.get("name", "unknown_connector")
    print(f"Загружаем конфигурацию коннектора: {connector_name}")

    if connector_exists(CONNECT_URL, connector_name):
        print(f"{connector_name}: уже зарегистрирован. Обновляем...")
        update_connector(CONNECT_URL, connector_name, connector_config)
        wait_for_connector_running(CONNECT_URL, connector_name)
        print(f"{connector_name}: обновлен")
    else:
        print(f"{connector_name}: не зарегистрирован. Регистрируем...")
        create_connector(CONNECT_URL, connector_config)
        wait_for_connector_running(CONNECT_URL, connector_name)
        print(f"{connector_name}: зарегистрирован")



