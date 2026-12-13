# 0B · EC2에 PostgreSQL 준비

Amazon Linux 2023 실습 인스턴스의 Session Manager 셸에서 실행합니다. 현재 디렉터리에 `schema.sql`과 `api.env.example`이 있어야 합니다. 새 DB에서 한 번만 진행하고, 이미 초기화된 서버를 재사용한다면 DB를 지우거나 다시 초기화하지 않습니다.

## 1. 설치하고 앱 계정 만들기

```bash
sudo dnf install -y postgresql16-server postgresql16
sudo postgresql-setup --initdb --unit postgresql
sudo systemctl enable --now postgresql
sudo systemctl is-active postgresql
sudo -u postgres psql
```

`is-active`는 `active`여야 합니다. 아래는 **`psql` 안에서** 실행합니다. `\password`가 묻는 실습 비밀번호는 Git·채팅·화면 공유에 남기지 않습니다.

```sql
SHOW listen_addresses;
SET password_encryption = 'scram-sha-256';
CREATE ROLE sesac_app LOGIN;
\password sesac_app
CREATE DATABASE sesac_lab;
\q
```

`listen_addresses`가 `localhost`인지 확인합니다. 모든 인터페이스를 뜻하는 `*`로 바꾸지 않고 보안 그룹의 `5432` 포트도 열지 않습니다.

## 2. 같은 서버에서만 연결할 수 있게 설정

**EC2 셸**에서 `hba_file`의 경로를 출력한 뒤 `sudoedit`로 열어, 일반 `127.0.0.1/32` 규칙보다 위에 실습 앱 전용 규칙을 넣습니다. PostgreSQL은 먼저 일치한 규칙을 사용합니다.

```bash
sudo -u postgres psql -Atqc 'show hba_file'
```

```text
host  sesac_lab  sesac_app  127.0.0.1/32  scram-sha-256
```

## 3. 테이블과 Spring 연결 설정 만들기

**EC2 셸 · 두 실습 파일이 있는 경로**에서 실행합니다.

```bash
sudo systemctl reload postgresql
sudo -u postgres psql -d sesac_lab -v ON_ERROR_STOP=1 -f - < schema.sql
sudo install -d -m 0700 /etc/sesac-api
sudo install -o root -g root -m 0600 api.env.example /etc/sesac-api/api.env
sudoedit /etc/sesac-api/api.env
```

`DB_PASSWORD`를 `\password`에서 정한 값으로 바꿉니다. 이 환경 파일은 systemd가 읽고, 브라우저와 GitHub에는 전달하지 않습니다. 잘 설정됐는지 `psql`에서 비밀번호를 직접 입력해 확인합니다. 행이 아직 없어서 조회 결과가 비어 있어도 명령 자체가 성공하면 됩니다.

```bash
psql -h 127.0.0.1 -U sesac_app -d sesac_lab -W \
  -c 'SELECT id, body FROM public.infra_messages LIMIT 1;'
```

[학생 실습 0B](../README.md#0b--같은-ec2의-postgresql-연결하기)로 돌아가 같은 EC2에서 Spring 서비스를 시작합니다.
