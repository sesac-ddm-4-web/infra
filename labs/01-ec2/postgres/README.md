# 0B · 같은 EC2에 PostgreSQL 연결

0A에서 띄운 Java 앱을 **Ctrl+C**로 멈춥니다. 아래 세 단계는 모두 **Amazon Linux 2023의 EC2 Session Manager 셸**에서 진행합니다.

## 1. PostgreSQL 설치와 시작

```bash
sudo dnf install -y postgresql16-server postgresql16 openssl
sudo test -s /var/lib/pgsql/data/PG_VERSION || sudo postgresql-setup --initdb --unit postgresql
sudo systemctl enable --now postgresql
sudo systemctl is-active postgresql
```

`active`가 나오면 DB가 실행 중입니다. 처음에는 데이터 디렉터리를 초기화하고, 다음 실행부터는 저장된 데이터를 사용합니다. `openssl`은 다음 단계의 앱 비밀번호 생성에 씁니다.

## 2. 앱 계정과 메시지 테이블 준비

EC2 셸에서 [DB 준비 스크립트](setup.sh)를 실행합니다.

```bash
cd "$HOME/sesac-day1"
sudo bash labs/01-ec2/postgres/setup.sh
```

`PostgreSQL setup complete.`가 나오면 준비가 끝난 것입니다. 앱 계정은 [메시지 테이블](schema.sql)을 조회하고 메시지를 추가할 수 있습니다. 스크립트는 같은 EC2의 `127.0.0.1:5432`에서 비밀번호 인증을 설정하고, 첫 실행에서 생성한 접속 정보를 루트만 읽을 수 있는 `/etc/sesac-api/api.env`에 저장합니다.

## 3. Spring 앱 서비스 시작

같은 저장소 루트에서 [서비스 설치 스크립트](../setup-service.sh)를 실행합니다.

```bash
sudo bash labs/01-ec2/setup-service.sh
```

이 스크립트는 0A에서 빌드한 JAR를 적용하고, 1~3단계에서도 사용할 [배포 스크립트](../ssm/deploy.sh)와 [systemd 서비스 설정](../ssm/sesac-api.service)을 설치합니다. 앱을 시작한 뒤 최대 30초 동안 `/health` 응답을 확인합니다. 이전 버전에서 대기 중 `Failed to connect to 127.0.0.1:8080`이 보여도 마지막에 `App is UP.`이 나오면 성공입니다.

명령이 실패로 끝나면 **같은 EC2 셸**에서 앱 로그를 확인합니다.

```bash
sudo journalctl -u sesac-api.service -b -n 60 --no-pager
```

`App is UP.`이 나오면 [README에서 0B 결과 확인](../README.md#0b-결과-확인)으로 돌아가 메시지 저장과 재시작을 확인합니다.
