# 강사 준비 · 1회차 EC2, PostgreSQL, CI/CD

팀마다 Amazon Linux 2023 EC2와 비공개 S3 버킷을 준비합니다. 1·2단계는 배포용 SSH 계정, 3단계는 SSM 관리형 노드를 씁니다. 하나의 앱과 하나의 PostgreSQL을 계속 사용합니다.

### 도입. Vercel·Supabase 준비

- 수업용 공개 복제본에는 검토한 코드만 가져옵니다. 비공개 원본의 공개 전환은 하지 않고, 공개 전에 파일과 함께 게시할 Git 이력에도 비밀 값이나 내부 자료가 없는지 확인합니다.
- 교육용 Supabase 프로젝트에서 `supabase.sql`을 실행합니다. Vercel에 저장소 루트를 연결하고 `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`를 Production에 등록합니다. 실제 배포 화면에서 Network를 열고 데이터 응답 200과 예시 메시지 2건을 사전 확인합니다.
- 학생 배포가 계정 권한이나 Git 연동에서 막히면 준비한 강사 배포 주소로 실습을 이어갑니다. 화면 파일은 Vercel, 데이터 요청은 Supabase에서 응답한다는 것을 같은 방식으로 확인합니다.

### 0A. EC2 준비

AWS CLI v2, curl, SSM Agent와 Git을 확인하고 EC2에 **빌드 가능한 JDK 21**을 설치합니다. 아래 명령은 검토한 저장소 파일을 인스턴스로 전달하고 `labs/01-ec2`에 들어온 상태를 가정합니다.

```bash
sudo dnf install -y git java-21-amazon-corretto-devel
id sesac-api >/dev/null 2>&1 || sudo useradd --system --no-create-home --shell /sbin/nologin sesac-api
id sesac-deploy >/dev/null 2>&1 || sudo useradd --create-home --shell /bin/bash sesac-deploy
sudo install -d -m 0755 /opt/sesac-api /opt/sesac-api/releases
sudo install -d -m 0700 /etc/sesac-api
sudo install -m 0755 ssm/activate.sh /usr/local/sbin/sesac-api-activate
sudo install -m 0755 ssm/deploy.sh /usr/local/sbin/sesac-api-deploy
sudo install -m 0755 ssh/build-on-ec2.sh /usr/local/bin/sesac-api-build
sudo install -m 0644 ssm/sesac-api.service /etc/systemd/system/sesac-api.service
sudo systemctl daemon-reload
sudo systemctl enable sesac-api
```

`sesac-deploy`는 인스턴스의 배포용 공개 SSH 키만 `~/.ssh/authorized_keys`에 등록하고, `sudo visudo -f /etc/sudoers.d/sesac-deploy`로 아래 두 명령만 비밀번호 없이 허용합니다. 실행용 `sesac-api` 계정과 분리합니다.

```sudoers
sesac-deploy ALL=(root) NOPASSWD: /usr/local/sbin/sesac-api-activate, /usr/local/sbin/sesac-api-deploy
```

```bash
sudo -u sesac-deploy -H git clone https://github.com/sesac-ddm-4-web/infra.git /home/sesac-deploy/infra
```

팀 저장소를 사용하면 URL을 팀의 저장소로 바꿉니다. 브라우저 확인은 제한된 SSH 경로의 포트 포워딩 또는 Session Manager 포트 포워딩을 사용합니다. Session Manager 예시(로컬에 AWS CLI와 Session Manager 플러그인이 필요):

```bash
aws ssm start-session --target i-REPLACE_ME \
  --document-name AWS-StartPortForwardingSession \
  --parameters '{"portNumber":["8080"],"localPortNumber":["8080"]}'
```

두 번째 터미널 또는 브라우저에서 `http://localhost:8080`에 접속합니다. 8080과 PostgreSQL 5432를 보안 그룹에 외부 공개할 필요가 없습니다.

### 0B. PostgreSQL 준비

새 실습 인스턴스에서 한 번만 실행합니다. 이미 초기화된 PostgreSQL이면 초기화 명령은 건너뜁니다.

```bash
sudo dnf install -y postgresql16-server postgresql16
sudo postgresql-setup --initdb --unit postgresql
sudo systemctl enable --now postgresql
sudo -u postgres psql
```

`psql`에 아래를 입력합니다. `\password` 프롬프트에서 실습 DB의 비밀번호를 설정합니다.

```sql
SET password_encryption = 'scram-sha-256';
CREATE ROLE sesac_app LOGIN;
\password sesac_app
CREATE DATABASE sesac_lab;
\q
```

`sudo -u postgres psql -Atqc 'show hba_file'`로 설정 파일 경로를 확인하고, `sudoedit`로 **더 일반적인 loopback 규칙 위에** 아래 한 줄을 추가합니다. `SHOW listen_addresses;`로 DB가 loopback에서만 듣는지 확인합니다.

```text
host  sesac_lab  sesac_app  127.0.0.1/32  scram-sha-256
```

```bash
sudo systemctl reload postgresql
sudo -u postgres psql -d sesac_lab -v ON_ERROR_STOP=1 -f - < postgres/schema.sql
sudo install -o root -g root -m 0600 postgres/api.env.example /etc/sesac-api/api.env
sudoedit /etc/sesac-api/api.env
```

`api.env`의 `DB_PASSWORD`를 앞에서 설정한 값으로 바꿉니다. systemd는 이 파일을 읽어 앱에 환경 변수로 넘깁니다. DB 비밀번호는 저장소나 GitHub Actions에 넣을 필요가 없습니다. 앱이 시작되면 `/health`는 PostgreSQL 테이블도 확인합니다.

### 1·2. GitHub에서 SSH 실습 준비

GitHub **Settings → Environments**에 `day1-ec2-ssh`를 만들고 **main**만 배포하도록 허용합니다. 아래에는 실제 실습 값을 등록합니다.

| 위치 | 이름 | 값 |
|---|---|---|
| Repository variables | `EC2_SSH_HOST` | 실습 EC2 호스트 이름 또는 IPv4 |
| Environment secrets | `EC2_SSH_PRIVATE_KEY` | 팀 EC2 배포 계정용 개인 키 |
| Environment secrets | `EC2_SSH_KNOWN_HOSTS` | 강사가 EC2에서 확인한 SSH 호스트 공개 키의 known_hosts 행 |
| Repository variables | `AWS_S3_UPLOAD_ROLE_ARN` | 2B에서 지정 S3 키만 올릴 수 있는 GitHub OIDC 역할 |
| Repository variables | `AWS_REGION`, `S3_BUCKET` | 실습 리전, 비공개 버킷 |

표준 GitHub 호스팅 러너의 IP는 고정되지 않습니다. SSH는 허용한 출발지에서만 연결되도록 하고, 고정 출발지를 갖춘 러너를 쓰는 경우 SSH job의 `runs-on`을 해당 러너로 설정합니다. 그런 경로를 준비하지 못했다면 제한된 SSH 출발지에서 강사 시연으로 진행합니다. 공개 저장소의 PR을 권한 있는 자체 러너에서 실행하지 않습니다. [GitHub-hosted runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)

### 2B·3. S3와 SSM 역할 준비

1. S3 버킷은 비공개와 SSE-S3를 사용합니다. EC2에는 **AmazonSSMManagedInstanceCore** 및 [S3 읽기 정책](iam/ec2-read-release.json)을 붙이고, S3와 SSM의 연결을 확인합니다.
2. root만 읽을 수 있는 `/etc/sesac-api/deploy.conf`에 `S3_BUCKET='team-lab-bucket-name'`을 저장합니다. SSH와 SSM이 부르는 배포 스크립트는 여기에서 버킷을 읽습니다.
3. **Systems Manager → Documents → Create document → Command**에서 [deploy-document.json](ssm/deploy-document.json)을 등록합니다. SSM Agent는 `ENV_VAR` 보간이 지원되는 **3.3.2746.0 이상**을 사용합니다.
4. GitHub 환경 `day1-ec2`를 만들고 **main**만 대상이 되도록 합니다. IAM에는 GitHub OIDC 공급자 `token.actions.githubusercontent.com`, audience `sts.amazonaws.com`을 설정하고 [신뢰 정책](iam/oidc-trust.json)을 역할별로 적용합니다.
   - 2B 역할: `day1-ec2-ssh`에 연결하고 [S3 쓰기 정책](iam/ssh-upload-role-permissions.json)만 부여합니다.
   - 3단계 역할: `day1-ec2`에 연결하고 [S3 + SSM 정책](iam/github-role-permissions.json)을 부여합니다. 지정 문서와 해당 팀 EC2만 명령 대상으로 허용합니다.
   - OIDC `sub`는 저장소와 환경의 정확한 값을 씁니다. 일반 형태는 `repo:OWNER/REPO:environment:ENV`, 변경 불가 ID가 적용된 경우는 `repo:OWNER@OWNER_ID/REPO@REPO_ID:environment:ENV`입니다. [GitHub OIDC 문서](https://docs.github.com/en/actions/reference/security/oidc#immutable-subject-claims)
5. Repository variables에 `AWS_ROLE_ARN`(3단계 역할), `INSTANCE_ID`, `SSM_DOC`를 추가합니다. EC2의 배포 스크립트는 두 단계 모두 같은 `sesac-api-activate`로 이어지고, 재시작이 실패하면 이전 JAR로 복구를 시도합니다.

### 실습 단계 전환

Repository variable `EC2_DEPLOY_STAGE`가 비어 있거나 값이 일치하지 않으면 모든 배포를 건너뜁니다. 0단계가 끝나면 `1`, 1단계 실행이 끝나면 `2`, 2단계 실행과 v1 보관을 확인한 뒤 `3`으로 바꿉니다. 1·2는 수동 실행이고, 3에만 `main` 변경 자동 배포가 열립니다. 3단계 워크플로의 PR 검증 자체는 단계 변수와 관계없이 AWS 없이 실행됩니다. 수업이 끝나면 이 변수를 비우고 임시 SSH 접근을 정리합니다.

수업 전 조별 환경 하나에서 수동 배포, SSH, SCP·S3, SSM, 롤백을 검증합니다. 3단계에서는 SSH 배포가 더 필요하지 않다면 그 접근을 닫아도 SSM 배포가 계속 되는 것을 관찰할 수 있습니다.
