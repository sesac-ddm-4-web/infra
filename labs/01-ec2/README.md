# 1회차 · 내 AWS 환경에서 EC2 배포

AWS 콘솔과 GitHub 웹에서 실습합니다. [도입](#도입--브라우저가-데이터를-읽는-곳)부터 이 README를 순서대로 따라갑니다. **필수 설정** 링크를 만나면 해당 절차를 완료한 뒤, 그 문서 끝의 **이어서 진행** 링크로 돌아옵니다. 0A에서 만든 EC2와 0B에서 연결한 PostgreSQL을 끝까지 사용합니다.

| 단계 | 하는 일 | 확인할 결과 |
|---|---|---|
| [0A](#0a--ec2에서-직접-빌드하고-실행하기) | EC2에 접속해 GitHub에서 SSH로 소스를 받고 빌드·실행 | 브라우저에 화면이 열림 |
| [0B](#0b--같은-ec2에-postgresql-연결하기) | [PostgreSQL과 앱 서비스 준비](postgres/README.md) | 앱을 재시작해도 메시지가 남음 |
| [1](#1--actions에서-내-ec2에-빌드-지시하기) | [GitHub와 EC2 연결](automation.md#1--github와-ec2-연결) 후 SSH로 빌드 지시 | 빌드 로그에 EC2의 Gradle 실행이 보임 |
| [2A](#2a--actions에서-빌드하고-scp로-전달하기) | 1의 연결로 Actions에서 빌드·SCP 전송 | 전송 뒤 앱이 응답함 |
| [2B](#2b--s3로-jar-전달하기) | [비공개 S3 버킷과 권한 설정](automation.md#2b--비공개-s3-버킷과-권한-설정) 후 JAR 전달 | S3에 v1 JAR가 생기고 EC2가 내려받음 |
| [3](#3--run-command로-배포하고-롤백하기) | [Run Command 연결](automation.md#3--run-command-연결) 후 v2 배포와 v1 롤백 | 인사말은 돌아가고 메시지는 남음 |

강사가 안내한 원본을 [GitHub Import](https://github.com/new/import)로 가져와 **내 공개 실습 저장소**를 만듭니다. 기본 브랜치 `main`에 `backend/`, `frontend/`, `labs/01-ec2/`, `.github/workflows/`가 있어야 합니다. GitHub의 **Settings → Actions → General**에서 Actions를 허용하고 배정된 AWS 계정·리전·서브넷을 확인합니다.

### 도입 · 브라우저가 데이터를 읽는 곳

이 단계는 GitHub·Supabase·Vercel의 **웹 화면**에서 진행합니다. 학생이 Vercel CLI를 설치하거나 빌드 명령을 직접 실행할 필요는 없습니다.

1. **Supabase Dashboard** → **SQL Editor**에서 [supabase.sql](supabase.sql)을 실행합니다. 공개해도 되는 예시 데이터만 쓰고, **RLS(Row Level Security: 어떤 행을 읽거나 쓸 수 있는지를 제어하는 정책)**로 비로그인 사용자의 읽기만 허용합니다. **Connect**에서 Project URL과 `sb_publishable_`로 시작하는 Publishable key를 확인합니다. 공개 키는 **Settings → API Keys**에서도 확인할 수 있습니다.
2. **Vercel Dashboard** → **Add New → Project**에서 공개 실습용 GitHub 저장소를 가져옵니다. Vercel Hobby는 GitHub 조직의 비공개 저장소를 배포할 수 없으므로, 수업에서는 강사가 안내한 공개 실습용 복제본을 사용합니다. 원본을 공개로 전환하지 않습니다. **Root Directory는 저장소 루트**, **Framework Preset은 Other**로 둡니다. 빌드 명령과 출력 폴더는 루트의 [`vercel.json`](../../vercel.json)이 지정합니다.
3. **Vercel의 프로젝트 생성 화면 → Environment Variables**에 아래 값을 입력하고 **Deploy**를 누릅니다. 기존 프로젝트라면 **Settings → Environment Variables**에서 **Production**에 저장하고, **Deployments**에서 Production 배포를 **Redeploy**합니다. 저장만으로 기존 배포에 반영되지는 않습니다.

   | 환경 변수 이름 | Vercel에 입력할 값 |
   |---|---|
   | `SUPABASE_URL` | Supabase의 Project URL (`https://…`, `/rest/v1`을 붙이지 않음) |
   | `SUPABASE_PUBLISHABLE_KEY` | Supabase의 Publishable key (`sb_publishable_…`) |

   [`frontend/config.js`](../../frontend/config.js)는 빈 값 그대로 둡니다. Vercel은 [빌드 스크립트](build-vercel.mjs)로 두 값을 `dist/config.js`에 넣습니다. **브라우저에 전달되는 공개 설정**이므로 Vercel에 입력해도 비밀이 되지 않습니다. `sb_secret_` 키, `service_role` 키, DB 비밀번호는 이 실습에 사용하지 않습니다.

4. **브라우저**에서 배포 주소를 열고 개발자 도구 **Network**에 들어갑니다. **실습 메시지 불러오기**를 누르면 Vercel의 Document·JS 응답과 Supabase의 `/rest/v1/infra_messages` 요청을 구분해 볼 수 있습니다. 데이터 요청이 **200**이고 공개 예시 메시지 **2건**이 보이면 성공입니다.
5. 빌드가 실패하면 Vercel 빌드 로그에서 환경 변수 이름과 형식을 확인합니다. 화면은 열리는데 데이터 요청이 없으면 최신 Production 배포가 맞는지 확인하고, 요청이 401·403이면 공개 키·테이블 권한·RLS를 점검합니다.

### 0A · EC2에서 직접 빌드하고 실행하기

1. **AWS 콘솔 → EC2 → Instances → Launch instances**에서 인스턴스를 만듭니다.

   | 항목 | 설정 |
   |---|---|
   | AMI / 유형 | Amazon Linux 2023 (x86_64), 안내받은 인스턴스 유형 |
   | Key pair | Proceed without a key pair |
   | 네트워크 | 지정 공개 서브넷, 공인 IPv4 자동 할당 켜기 |
   | 보안 그룹 | Custom TCP 8080 → My IP. 22와 5432는 닫아 둡니다. |
   | 스토리지 | 안내받은 크기, Delete on termination 켜기 |
   | Advanced details → IAM instance profile | Session Manager용으로 안내받은 EC2 역할. 직접 구성할 경우 IAM에서 AWS service → EC2를 선택하고 `AmazonSSMManagedInstanceCore`를 붙입니다. |

2. 상태 검사 통과 후 **Connect → Session Manager → Connect**로 접속합니다. **Session Manager**는 AWS 콘솔에서 EC2 터미널을 여는 기능입니다. 인스턴스 ID와 공인 IPv4를 기록합니다.
3. **EC2의 Session Manager 셸**에서 Git, JDK 21(Java 개발 도구), SSH 클라이언트를 설치합니다. `javac 21…`이 출력되면 설치가 끝난 것입니다. **SSH**는 암호화된 연결로 원격 시스템에 접속하는 방법입니다. 여기서는 EC2가 GitHub에서 소스를 받을 때 사용합니다.

   ```bash
   sudo dnf install -y git java-21-amazon-corretto-devel openssh-clients
   git --version
   javac -version
   ```

4. **같은 EC2 셸**에서 GitHub에 접속할 키를 만듭니다. 저장 경로는 **Enter**를 눌러 기본값을 사용합니다. 암호를 설정하면 나중에 GitHub에 연결할 때 입력합니다. 같은 경로에 키가 이미 있다면 덮어쓰기 질문에 `n`을 입력하고 기존 공개 키를 확인합니다.

   ```bash
   ssh-keygen -t ed25519 -C "sesac-day1-ec2"
   cat ~/.ssh/id_ed25519.pub
   ```

   **GitHub 웹 → 내 계정 Settings → SSH and GPG keys → New SSH key**에서 **Title**에 `sesac-day1-ec2`를 입력하고, **Key type**은 **Authentication Key**로 둡니다. **Key**에 `ssh-ed25519`로 시작하는 공개 키 한 줄을 붙여넣고 **Add SSH key**를 누릅니다. 개인 키 `~/.ssh/id_ed25519`는 EC2에 보관합니다.

5. **같은 EC2 셸**에서 `ssh -T git@github.com`으로 인증을 확인합니다. 첫 연결에 표시되는 지문(서버 키의 식별값)을 [GitHub 공식 SSH 키 지문](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/githubs-ssh-key-fingerprints)과 대조한 뒤 `yes`를 입력합니다. `Hi <내 GitHub 사용자명>! You've successfully authenticated`가 보이면 성공입니다.

6. **같은 EC2 셸**에서 `OWNER/REPO`를 내 저장소로 바꾸고 실행합니다. Gradle은 Java 소스를 빌드해 **JAR**라는 실행용 파일을 만듭니다.

   ```bash
   git clone -b main git@github.com:OWNER/REPO.git "$HOME/sesac-day1"
   cd "$HOME/sesac-day1/backend"
   ./gradlew --no-daemon --max-workers=2 bootJar && java -jar build/libs/app.jar
   ```

   이미 복제했다면 `git clone` 대신 `git -C "$HOME/sesac-day1" pull --ff-only`를 실행합니다. 이전에 HTTPS로 복제했다면 먼저 `git -C "$HOME/sesac-day1" remote set-url origin git@github.com:OWNER/REPO.git`으로 주소를 바꿉니다. 세션을 열어 둔 채 **브라우저**에서 `http://<공인-IPv4>:8080`을 엽니다. 화면이 열리고 `/health`에 `{"status":"UP"}`이 나오면 성공입니다. 메시지 버튼의 DB 연결 안내는 0B에서 해결합니다.

Session Manager가 열리지 않으면 IAM 역할 연결과 서브넷의 HTTPS 송신을 확인합니다. GitHub SSH 연결이 시간 초과되면 EC2의 TCP 22 **송신**을 확인하고, `Permission denied (publickey)`이면 내 GitHub 계정에 등록한 공개 키를 확인합니다. 앱 주소가 열리지 않으면 두 번째 **EC2 셸**에서 `curl -fsS http://127.0.0.1:8080/health`를 실행합니다. 내부 응답이 정상이라면 공인 IPv4와 보안 그룹의 8080 **My IP**를 확인합니다.

### 0B · 같은 EC2에 PostgreSQL 연결하기

**필수 설정** · [0B의 PostgreSQL 실습 안내](postgres/README.md)를 엽니다. 안내에 따라 0A 앱을 멈추고 PostgreSQL 설치 → 앱 계정·테이블 준비 → Spring 서비스 시작까지 진행합니다. **systemd**는 리눅스에서 서비스를 관리하는 도구입니다.

#### 0B 결과 확인

`App is UP.`이 나오면 **브라우저**의 앱에 메시지 한 건을 저장합니다. 같은 **EC2 셸**에서 `sudo systemctl restart sesac-api`를 실행하고, 새로고침한 뒤 같은 메시지가 보이는지 확인합니다. 메시지가 남으면 [1단계](#1--actions에서-내-ec2에-빌드-지시하기)로 넘어갑니다.

### 1 · Actions에서 내 EC2에 빌드 지시하기

**필수 설정** · [`automation.md`의 1단계](automation.md#1--github와-ec2-연결)에서 EC2의 SSH 준비 스크립트를 실행하고 GitHub에 키와 공인 IPv4를 등록합니다.

#### 1 배포 실행

**GitHub → Actions → 1 · SSH + EC2 빌드 → Run workflow → main**을 실행합니다. **러너**는 워크플로를 실행하는 컴퓨터입니다. 러너가 EC2에 SSH로 지시하면 EC2가 Gradle로 빌드하고 서비스를 재시작합니다. 로그의 `App is UP.`과 브라우저에 남아 있는 메시지를 확인합니다. [실행 설정 파일](../../.github/workflows/deploy-01-ssh-build.yml)

### 2A · Actions에서 빌드하고 SCP로 전달하기

[1단계](#1--actions에서-내-ec2에-빌드-지시하기)에서 등록한 SSH 키와 GitHub 환경을 사용합니다. `EC2_DEPLOY_STAGE`를 `2`로 바꿉니다. **Actions → 2 · Actions 빌드 + SCP / S3 + SSH → Run workflow → main**에서 `transfer=scp`를 선택합니다. **SCP**는 SSH 연결로 파일을 복사하는 방법입니다. Actions의 `build`에서 JAR를 만들고, `2A · Copy the JAR directly with SCP`에서 복사한 뒤 `App is UP.`이 나오는지 확인합니다. [2A·2B 실행 설정 파일](../../.github/workflows/deploy-02-jar-ssh.yml)

### 2B · S3로 JAR 전달하기

**필수 설정** · [`automation.md`의 2B](automation.md#2b--비공개-s3-버킷과-권한-설정)에서 비공개 버킷과 S3 읽기·쓰기 권한을 준비하고, 실습용 AWS 액세스 키를 GitHub에 등록합니다. **S3**는 파일을 객체로 보관하는 AWS 서비스입니다.

#### 2B 배포 실행

1. `EC2_DEPLOY_STAGE=2`를 확인합니다. **Actions → 2 · Actions 빌드 + SCP / S3 + SSH → Run workflow → main**에서 `transfer=s3`를 선택합니다. Actions가 JAR를 올리고, EC2가 SSH 지시를 받아 S3에서 내려받습니다.
2. **S3 → 버킷 → Objects**에 `releases/v1/app.jar`가 생기고, Actions에 다운로드 로그와 `App is UP.`이 나오면 성공입니다. 이 JAR는 3단계 롤백에 사용합니다. 성공을 확인한 뒤 **EC2 보안 그룹에서 실습용 TCP 22 인바운드를 삭제**합니다.

### 3 · Run Command로 배포하고 롤백하기

**필수 설정** · [2B에서 v1 JAR를 보관](#2b-배포-실행)한 뒤 [`automation.md`의 3단계](automation.md#3--run-command-연결)에서 Run Command 문서와 실행 권한을 설정합니다. 새 GitHub 변수를 추가할 때 SSH에 사용한 변수와 비밀도 정리합니다. **Run Command**는 AWS Systems Manager가 EC2에 원격 명령을 실행하도록 지시하는 기능입니다.

#### 3 배포와 롤백 실행

1. `EC2_DEPLOY_STAGE`를 `3`으로 바꿉니다.
2. **GitHub 웹의 내 실습 저장소**에서 [DemoController.java](../../backend/src/main/java/kr/ssac/infra/DemoController.java)의 인사말을 `Hello, SESAC! v1`에서 `Hello, SESAC! v2`로 바꿉니다. 새 브랜치에서 변경 검토 요청(PR)을 열고, **Checks**의 테스트·빌드가 통과하면 내 실습 저장소의 `main`에 반영합니다.
3. **Actions → 3 · CI + S3 / SSM EC2 배포**의 main 실행이 성공하면 앱을 새로고침합니다. **v2 인사말**을 확인하고 메시지를 한 건 추가합니다.
4. 같은 워크플로의 **Run workflow → main**에서 **`rollback_v1`**에 체크하고 실행합니다. 화면에 **v1 인사말**이 돌아오고 **0B와 v2에서 쓴 메시지가 모두 남으면** 성공입니다. [배포·롤백 실행 설정 파일](../../.github/workflows/deploy-ec2.yml)

배포가 건너뛰어졌으면 `main`과 `EC2_DEPLOY_STAGE`를 확인합니다. Run Command가 실패하면 **AWS 콘솔 → Systems Manager → Run Command → Command history**의 **Output**을 엽니다. 앱이 응답하지 않으면 **EC2 셸**에서 아래 로그를 확인합니다.

```bash
sudo journalctl -u sesac-api -n 30 --no-pager
```

### 관찰 · 앱을 재시작하는 동안 요청은 어떻게 될까?

무중단 배포는 앱을 교체하는 동안에도 사용자 요청을 처리하는 방식입니다. **EC2의 두 번째 Session Manager 셸**에서 아래 조회를 시작하고, 첫 번째 셸에서 `sudo systemctl restart sesac-api`를 실행합니다.

```bash
for attempt in {1..30}; do
  curl -fsS --max-time 2 http://127.0.0.1:8080/health || printf '요청 실패'
  printf '\n'
  sleep 1
done
```

재시작 중 요청 실패와 기동 후의 UP을 구분합니다. 중단이 조회 간격보다 짧으면 실패가 보이지 않을 수 있습니다. 3회차에서는 기존 앱이 응답하는 동안 새 앱을 준비하고 요청을 넘기는 흐름을 관찰합니다.

### 실습 종료 · 내가 만든 리소스 정리하기

1. **GitHub**에서 실행 종료를 확인한 뒤 실습용 Actions 변수 `EC2_DEPLOY_STAGE`, `AWS_REGION`, `S3_BUCKET`, `SSM_DOC`, `INSTANCE_ID`와 `day1-ec2` 환경을 삭제합니다. 계정의 **SSH and GPG keys**에서 0A 실습용으로 새로 등록한 `sesac-day1-ec2` 키도 삭제합니다.
2. **AWS 콘솔**에서 내 인스턴스 ID를 대조한 뒤 종료합니다. 상태가 `Terminated`이고 불필요한 볼륨과 보안 그룹이 남지 않았는지 확인합니다.
3. **IAM → Users → 실습 사용자 → Security credentials**에서 실습용 **액세스 키를 삭제**합니다. 직접 만든 실습 사용자와 Run Command 문서를 삭제하고, 2B에서 만든 S3 버킷을 비운 뒤 삭제합니다. 직접 만든 EC2 역할도 정리합니다. 배정 자원의 회수는 강사 안내를 따릅니다.
