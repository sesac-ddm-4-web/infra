# 1회차 · 내 AWS 환경에서 EC2 배포

AWS 콘솔과 GitHub 웹에서 각자 실습합니다. AWS 콘솔 안에서 여는 **CloudShell**은 빌드 명령을 실행할 브라우저 터미널이고, **Session Manager**는 EC2 안에서 명령을 실행할 브라우저 터미널입니다. 0A에서 만든 EC2와 0B에서 만든 PostgreSQL을 롤백까지 사용합니다.

| 순서 | 실행할 일 | 확인할 점 |
|---|---|---|
| 도입 | Vercel 페이지에서 Supabase 메시지 조회 | 정적 파일과 데이터의 요청 주소가 다르다. |
| 0A | EC2와 S3 만들기 → CloudShell 빌드 → EC2에서 수동 실행 | 앱 상태와 빌드에 기록한 커밋이 일치한다. |
| 0B | 같은 EC2에 PostgreSQL 설치 → Spring을 서비스로 실행 | 앱을 다시 시작해도 메시지가 남는다. |
| 1 | GitHub Actions → SSH → EC2에서 코드 가져와 빌드 | Gradle은 EC2에서 실행된다. |
| 2A·2B | GitHub Actions에서 JAR 빌드 → SCP로 복사하거나 S3에서 받기 | 같은 JAR를 두 경로로 전달한다. |
| 3 | S3 → Systems Manager Run Command로 배포 지시 → 롤백 | 앱 버전을 되돌려도 메시지가 남는다. |

시작 전에 **배정된 실습 AWS 계정·리전·서브넷**을 확인합니다. GitHub에서는 수업용 공개 원본을 가져와 **내가 관리하는 공개 실습 저장소**를 만듭니다. 강사가 안내한 원본을 [GitHub Import](https://github.com/new/import)에 넣고, 내 저장소의 기본 브랜치 `main`에 `backend/`, `frontend/`, `labs/01-ec2/`, `.github/workflows/`가 있는지 확인합니다. **Settings → Actions → General**에서 워크플로가 허용되어 있어야 합니다. 세 가지 AWS 배포 워크플로는 실습 중 내 저장소에서 실행합니다.

### 도입 · 브라우저가 데이터를 읽는 곳

이 단계는 GitHub·Supabase·Vercel의 **웹 화면**에서 진행합니다. 학생이 Vercel CLI를 설치하거나 빌드 명령을 직접 실행할 필요는 없습니다.

1. **Supabase Dashboard** → **SQL Editor**에서 [supabase.sql](supabase.sql)을 실행합니다. 공개해도 되는 예시 데이터만 쓰고, **RLS(Row Level Security: 어떤 행을 읽거나 쓸 수 있는지를 제어하는 정책)**로 비로그인 사용자의 읽기만 허용합니다. **Connect**에서 Project URL과 `sb_publishable_`로 시작하는 Publishable key를 확인합니다. 공개 키는 **Settings → API Keys**에서도 확인할 수 있습니다.
2. **Vercel Dashboard** → **Add New → Project**에서 공개 실습용 GitHub 저장소를 가져옵니다. Vercel Hobby는 GitHub 조직의 비공개 저장소를 배포할 수 없으므로, 수업에서는 강사가 안내한 공개 실습용 복제본을 사용합니다. 원본을 공개로 전환하지 않습니다. **Root Directory는 저장소 루트**, **Framework Preset은 Other**로 둡니다. 빌드 명령과 출력 폴더는 루트의 [`vercel.json`](../../vercel.json)이 지정합니다.
3. **Vercel의 프로젝트 생성 화면 → Environment Variables**에 아래 값을 입력하고 **Deploy**를 누릅니다. 기존 프로젝트라면 **Settings → Environment Variables**에서 **Production**에 저장하고, **Deployments**에서 Production 배포를 **Redeploy**합니다. 저장만으로 기존 배포에 반영되지는 않습니다.

   | 환경 변수 이름 | Vercel에 입력할 값 |
   |---|---|
   | `SUPABASE_URL` | Supabase의 Project URL (`https://…`, `/rest/v1`을 붙이지 않음) |
   | `SUPABASE_PUBLISHABLE_KEY` | Supabase의 Publishable key (`sb_publishable_…`) |

   `frontend/config.js`는 빈 값 그대로 둡니다. Vercel이 빌드할 때 두 값으로 `dist/config.js`를 생성합니다. **브라우저에 전달되는 공개 설정**이므로 Vercel에 입력해도 비밀이 되지 않습니다. `sb_secret_` 키, `service_role` 키, DB 비밀번호는 이 실습에 사용하지 않습니다.

4. **브라우저**에서 배포 주소를 열고 개발자 도구 **Network**에 들어갑니다. **실습 메시지 불러오기**를 누르면 Vercel의 Document·JS 응답과 Supabase의 `/rest/v1/infra_messages` 요청을 구분해 볼 수 있습니다. 데이터 요청이 **200**이고 공개 예시 메시지 **2건**이 보이면 성공입니다.
5. 빌드가 실패하면 Vercel 빌드 로그에서 환경 변수 이름과 형식을 확인합니다. 화면은 열리는데 데이터 요청이 없으면 최신 Production 배포가 맞는지 확인하고, 요청이 401·403이면 공개 키·테이블 권한·RLS를 점검합니다.

### 0A · AWS 콘솔에서 EC2와 S3를 만들고 JAR 실행하기

#### 1. S3 버킷과 EC2 역할 만들기

1. **S3 → Buckets → Create bucket**에서 실습 리전을 선택합니다. 버킷은 파일을 보관하는 공간입니다. `sesac-day1-student07-abc123`처럼 소문자 영문·숫자·하이픈으로 전 세계에서 유일한 이름을 정하고 기록합니다. 역할이 이미 배정된 계정에서는 안내받은 이름으로 버킷을 만듭니다. **Block all public access**를 켜고 **SSE-S3** 기본 암호화와 버전 관리 **Disable**을 확인합니다.
2. **IAM → Roles → Create role → AWS service → EC2**를 선택합니다. EC2가 AWS에 어떤 요청을 할 수 있는지 정하는 역할입니다. `AmazonSSMManagedInstanceCore`를 선택하고 `sesac-day1-ec2-student07`처럼 이름을 정합니다. 역할 상세의 **Add permissions → Create inline policy → JSON**에 [S3 읽기 정책](iam/ec2-read-release.json)을 붙여 넣고 `<BUCKET>`을 내 버킷 이름으로 바꿉니다. 역할이 이미 배정된 계정에서는 해당 계정에서 안내받은 EC2 역할을 사용합니다.

#### 2. 내 EC2 인스턴스 시작하기

**EC2 → Instances → Launch instances**에서 설정합니다. AMI는 운영체제 이미지이고, 보안 그룹은 인스턴스의 네트워크 연결을 제어하는 규칙입니다.

| 항목 | 설정 |
|---|---|
| Name | `sesac-day1-내실습ID` |
| AMI / 인스턴스 유형 | Amazon Linux 2023 (x86_64), 안내받은 유형 |
| Key pair | **Proceed without a key pair**. 브라우저 접속은 Session Manager 사용 |
| Network settings | 지정 VPC·공개 서브넷, **Auto-assign public IP: Enable** |
| Firewall | 새 보안 그룹. 인바운드는 **Custom TCP 8080 → My IP** 한 줄. 22와 5432는 닫아 둠 |
| Storage | 안내받은 루트 디스크 크기, **Delete on termination** 활성화 |
| Advanced details | **IAM instance profile**에서 앞서 준비한 EC2 역할 선택 |

인스턴스가 `Running`으로 바뀌면 **인스턴스 ID, Public IPv4 address, 보안 그룹 이름**을 기록합니다. 상태 검사 통과 후 **Connect → Session Manager → Connect**로 접속합니다. 관리형 노드 등록에 몇 분 걸릴 수 있습니다. EC2 세션이 열리지 않으면 리전·인스턴스 프로파일 및 서브넷의 아웃바운드 HTTPS 연결부터 확인합니다. [EC2 시작](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-launch-instance-wizard.html) · [Session Manager 콘솔 접속](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-sessions-start.html)

#### 3. CloudShell에서 빌드하고 S3에 올리기

**AWS 콘솔의 CloudShell**에서 실행합니다. URL과 버킷을 본인의 값으로 바꿉니다. JAR는 Java 실행에 필요한 앱 파일을 묶은 파일이고, SHA는 Git 커밋의 식별자입니다.

```bash
REPO_URL='https://github.com/내아이디/내실습저장소.git'
BUCKET='내-S3-버킷-이름'
sudo dnf install -y git java-21-amazon-corretto-devel
git clone --branch main "$REPO_URL" ~/sesac-day1
cd ~/sesac-day1
SHA=$(git rev-parse HEAD)
JAR_URI="s3://$BUCKET/manual/$SHA/app.jar"
printf '%s\n' "$SHA" > backend/src/main/resources/version.txt
export GRADLE_USER_HOME=/tmp/sesac-day1-gradle
(cd backend && ./gradlew --no-daemon --max-workers=2 test bootJar) \
  && aws s3 cp backend/build/libs/app.jar "$JAR_URI" \
  && printf '기대 버전: %s\n' "$SHA"
```

`BUILD SUCCESSFUL`과 `upload:`를 확인합니다. 전체 SHA를 복사하고 **S3 → 내 버킷 → Objects**에서 `manual/<sha>/app.jar`가 생겼는지 확인합니다. `AccessDenied`가 나오면 계정·버킷 이름과 현재 실습 사용자에게 `manual/` 쓰기 권한이 있는지 확인합니다.

#### 4. Session Manager에서 JAR를 내려받아 실행하기

**EC2의 Session Manager 셸**에서 실행합니다. 같은 버킷과 CloudShell에서 기록한 전체 SHA를 넣으세요.

```bash
BUCKET='내-S3-버킷-이름'
SHA='빌드에서-기록한-40자리-SHA'
JAR_URI="s3://$BUCKET/manual/$SHA/app.jar"
sudo dnf install -y git java-21-amazon-corretto-devel
aws s3 cp "$JAR_URI" "$HOME/app-manual.jar" \
  && java -jar "$HOME/app-manual.jar"
```

세션을 열어 둔 채 다른 **브라우저 탭**에서 `http://<Public-IPv4>:8080`, `/health`, `/version`을 확인합니다. `/health`가 `{"status":"UP"}`, `/version`이 기록한 전체 SHA이면 성공입니다. 화면에서 메시지를 불러오면 아직 DB 연결 전이라는 안내가 나옵니다.

외부 주소에서 응답이 없으면 **두 번째 Session Manager 셸**에서 `curl -fsS http://127.0.0.1:8080/health`로 앱부터 확인합니다. EC2 내부에서 성공하면 브라우저 주소의 `http://`와 `:8080`, 현재 공인 IP가 보안 그룹에 등록됐는지 확인합니다. 브라우저에는 수업용 예시 데이터만 입력합니다.

### 0B · 같은 EC2의 PostgreSQL 연결하기

`java -jar`를 실행한 Session Manager에서 **Ctrl+C**로 Java를 멈춥니다. 같은 셸에서 내 실습 저장소의 파일을 가져옵니다.

```bash
REPO_URL='https://github.com/내아이디/내실습저장소.git'
git clone --branch main "$REPO_URL" "$HOME/sesac-day1"
cd "$HOME/sesac-day1/labs/01-ec2/postgres"
```

같은 EC2에서 [PostgreSQL 설치와 데이터베이스 준비](postgres/README.md)를 진행합니다. Spring은 같은 인스턴스의 `127.0.0.1:5432`로 연결합니다.

**같은 EC2 셸**에서 앱을 systemd 서비스로 등록합니다. systemd는 리눅스에서 서비스의 시작과 재시작을 관리합니다. `SHA`에는 0A에서 실행한 JAR의 전체 커밋을 넣습니다.

```bash
cd "$HOME/sesac-day1/labs/01-ec2"
id sesac-api >/dev/null 2>&1 || sudo useradd --system --no-create-home --shell /sbin/nologin sesac-api
sudo install -d -m 0755 /opt/sesac-api/releases
sudo install -m 0755 ssm/activate.sh /usr/local/sbin/sesac-api-activate
sudo install -m 0755 ssm/deploy.sh /usr/local/sbin/sesac-api-deploy
sudo install -m 0644 ssm/sesac-api.service /etc/systemd/system/sesac-api.service
sudo systemctl daemon-reload
sudo systemctl enable sesac-api
SHA='0A에서-확인한-40자리-SHA'
sudo /usr/local/sbin/sesac-api-activate "$SHA" < "$HOME/app-manual.jar"
```

`Running release:`와 전체 SHA가 나오면 브라우저에서 **실습 메시지 불러오기**를 누르고 실습 메시지를 하나 저장합니다. **EC2 셸**에서 `sudo systemctl restart sesac-api`를 실행한 뒤 브라우저를 새로고침하고 같은 메시지가 남는지 확인합니다. 필요하면 `sudo journalctl -u sesac-api -n 30 --no-pager`에서 앱 로그를 확인합니다.

### 1 · Actions에서 내 EC2에 빌드 지시하기

[개인 CI/CD 설정](automation.md#1--ssh와-github-환경-연결)을 완료합니다. GitHub Actions의 **러너**는 워크플로를 실행하는 컴퓨터입니다. 이 단계에서 러너는 Session Manager로 SSH 연결을 만들고, 빌드와 앱 재시작은 EC2에서 진행됩니다.

1. **내 GitHub 저장소 → Settings → Secrets and variables → Actions → Variables**에서 `EC2_DEPLOY_STAGE`를 `1`로 설정합니다.
2. **Actions → 1 · SSH + EC2 빌드 → Run workflow → Branch: main**에서 실행합니다.
3. 로그에서 EC2가 Git 커밋을 받아 Gradle을 실행하고 `Running release: <sha>`를 출력했는지 확인합니다. 브라우저의 `/version`과 0B 메시지도 확인합니다.

### 2 · 같은 JAR를 SCP와 S3로 전달하기

1. 1단계가 끝난 뒤 `EC2_DEPLOY_STAGE`를 `2`로 변경합니다. **Actions → 2 · Actions 빌드 + SCP / S3 + SSH → Run workflow → Branch: main**에서 `transfer=both`를 고릅니다.
2. `build` job에서 러너가 JAR를 한 번 만들었는지 확인합니다. `deploy` job의 **2A**에서 SCP(SSH를 이용한 파일 복사), **2B**에서 S3 업로드와 EC2의 다운로드를 확인합니다.
3. **S3 → 내 버킷 → Objects → releases**에서 `releases/<sha>/app.jar`를 확인합니다. 브라우저의 `/version`이 같은 SHA인지 확인하고, 그 값을 **롤백할 v1 전체 SHA**로 기록합니다.

같은 SHA로 2B를 다시 실행하면 S3 객체는 그대로 남습니다. 로그에 `Reusing the existing JAR`가 나올 수 있습니다.

### 3 · Run Command로 배포하고 롤백하기

1. [Run Command 및 GitHub 설정](automation.md#3--run-command와-github-환경-연결)을 완료한 뒤 `EC2_DEPLOY_STAGE`를 `3`으로 변경합니다.
2. **GitHub 웹의 내 실습 저장소**에서 `backend/src/main/java/kr/ssac/infra/DemoController.java`의 `Hello, SESAC! v1`을 `Hello, SESAC! v2`로 바꿉니다. 새 브랜치에서 PR을 만들고, **Checks**에서 테스트·빌드가 통과한 뒤 내 실습 저장소의 `main`에 반영합니다.
3. **Actions → 3 · CI + S3 / SSM EC2 배포**의 main 실행에서 v2 전체 SHA와 **CommandId**를 확인합니다. **AWS 콘솔 → Systems Manager → Run Command → Command history**에서 그 ID와 내 인스턴스의 `Success`를 확인합니다. 브라우저에서 v2 인사말과 SHA를 확인하고 v2 메시지를 추가합니다.
4. 같은 워크플로의 **Run workflow → Branch: main**에서 `rollback_sha`에 2B의 v1 전체 SHA를 넣습니다. Run Command가 성공하고, 화면은 v1 인사말과 SHA로 돌아가며, **0B와 v2에서 쓴 메시지가 모두 남으면** 성공입니다.

워크플로의 `deploy`가 건너뛰어졌으면 `EC2_DEPLOY_STAGE`, 브랜치 `main`, GitHub 환경의 브랜치 제한을 확인합니다. AWS 자격 증명에서 실패하면 역할 ARN과 OIDC 신뢰 정책의 저장소·환경 이름을 확인합니다. Run Command가 실패하면 해당 인스턴스의 **Output**과 EC2에서 아래 결과를 확인합니다.

```bash
systemctl status sesac-api --no-pager
sudo journalctl -u sesac-api -n 30 --no-pager
curl -fsS http://127.0.0.1:8080/health
curl -fsS http://127.0.0.1:8080/version
```

### 실습 종료 · 내가 만든 리소스 정리하기

1. GitHub의 `EC2_DEPLOY_STAGE`를 삭제하고 진행 중인 배포가 끝났는지 확인합니다. `day1-ec2-ssh` 환경에서 실습용 SSH 비밀 두 개를 삭제합니다.
2. Session Manager 연결을 닫습니다. **EC2 → Instances**에서 기록한 내 인스턴스 ID를 대조하고 **Instance state → Terminate instance**를 선택합니다. 상태가 `Terminated`인지 확인하고 **Volumes**에서 실습용 디스크가 남아 있는지 확인합니다. 연결이 해제된 실습용 보안 그룹도 삭제합니다.
3. **S3 → 내 버킷 → Empty → Delete** 순서로 수동·자동 배포 JAR와 버킷을 정리합니다.
4. **Systems Manager → Documents → Owned by me**에서 내 배포 문서를 삭제합니다. IAM에서 내가 만든 실습 역할을 삭제합니다. 수업에서 공용으로 배정한 역할이나 OIDC 공급자는 그대로 둡니다.
