# 내 EC2에 GitHub Actions 연결하기

0A·0B에서 만든 **내 EC2와 PostgreSQL**을 사용합니다. AWS 관련 리소스는 AWS 콘솔, 저장소 설정은 GitHub 웹, EC2 명령은 **Connect → Session Manager**에서 실행합니다.

## 1 · SSH와 GitHub 환경 연결

### EC2 배포 계정 설정

SSH는 원격 서버에 접속하는 프로토콜입니다. Actions는 **Session Manager가 연 연결 안에서 SSH**를 사용합니다. EC2 보안 그룹에 인바운드 22를 추가할 필요는 없습니다.

**EC2의 Session Manager 셸**에서 URL을 본인의 값으로 바꿉니다. `sesac-deploy`는 배포 명령을 실행하고 `sesac-api`는 앱을 실행합니다.

```bash
REPO_URL='https://github.com/내아이디/내실습저장소.git'
cd "$HOME/sesac-day1/labs/01-ec2"
id sesac-deploy >/dev/null 2>&1 || sudo useradd --create-home --shell /bin/bash sesac-deploy
sudo install -m 0755 ssh/build-on-ec2.sh /usr/local/bin/sesac-api-build
sudo -u sesac-deploy -H git clone --branch main "$REPO_URL" /home/sesac-deploy/infra
sudo systemctl enable --now sshd
sudo systemctl is-active sshd
sudo visudo -f /etc/sudoers.d/sesac-deploy
```

`sshd`가 `active`여야 합니다. 편집기에 JAR를 적용하는 스크립트만 허용하는 규칙을 넣고 저장합니다.

```sudoers
sesac-deploy ALL=(root) NOPASSWD: /usr/local/sbin/sesac-api-activate
```

AWS 콘솔의 브라우저 터미널인 **CloudShell**에서 실습용 SSH 키를 만들고 공개 키 한 줄을 복사합니다. 개인 키는 이 환경에서만 확인합니다.

```bash
KEY_DIR=$(mktemp -d)
ssh-keygen -q -t ed25519 -N '' -C sesac-day1-actions -f "$KEY_DIR/key"
cat "$KEY_DIR/key.pub"
```

**EC2의 Session Manager 셸**에서 아래 명령을 실행하고, CloudShell에서 복사한 **공개 키 한 줄**을 붙여넣고 Enter를 누릅니다.

```bash
read -r -p 'CloudShell에서 복사한 공개 키: ' DEPLOY_PUBLIC_KEY
```

같은 셸에서 실습 인스턴스 ID를 넣고 키를 등록합니다. 마지막 출력은 EC2의 SSH 호스트 공개 키입니다.

```bash
INSTANCE_ID='내-EC2-인스턴스-ID'
sudo install -d -o sesac-deploy -g sesac-deploy -m 0700 /home/sesac-deploy/.ssh
sudo install -o sesac-deploy -g sesac-deploy -m 0600 \
  /dev/null /home/sesac-deploy/.ssh/authorized_keys
printf '%s\n' "$DEPLOY_PUBLIC_KEY" | sudo tee /home/sesac-deploy/.ssh/authorized_keys >/dev/null
sudo ssh-keygen -lf /home/sesac-deploy/.ssh/authorized_keys
sudo awk -v host="$INSTANCE_ID" '{print host, $1, $2}' /etc/ssh/ssh_host_ed25519_key.pub
```

### GitHub 환경과 SSH 비밀 등록

**내 GitHub 저장소 → Settings → Environments → New environment**에서 `day1-ec2-ssh`를 만듭니다. **Deployment branches and tags**에서 `main` 브랜치만 허용하고 **Environment secrets** 두 개를 등록합니다.

| 이름 | 값 |
|---|---|
| `EC2_SSH_KNOWN_HOSTS` | 위 명령에서 출력한 `i-… ssh-ed25519 …` 한 줄 전체. 러너가 접속 대상의 호스트 키를 확인하는 데 쓰임 |
| `EC2_SSH_PRIVATE_KEY` | CloudShell에서 `cat "$KEY_DIR/key"`로 확인한 개인 키 전체. `BEGIN`과 `END` 줄 포함 |

개인 키를 확인할 때 화면 공유를 잠시 끄고, GitHub 환경 비밀 입력칸에만 붙여넣습니다. 저장 후 **CloudShell**에서 `rm -f -- "$KEY_DIR/key" "$KEY_DIR/key.pub"`와 `rmdir -- "$KEY_DIR"`로 임시 파일을 지웁니다.

### AWS에서 GitHub 역할 만들기

OIDC는 GitHub 러너가 장기 AWS 키 없이 AWS의 임시 자격 증명을 받는 방식입니다.

1. **IAM → Identity providers**에서 `token.actions.githubusercontent.com`이 있는지 확인합니다. 없고 생성 권한이 있으면 **Add provider → OpenID Connect**에서 Provider URL에 `https://token.actions.githubusercontent.com`, Audience에 `sts.amazonaws.com`을 입력합니다. 계정에 하나만 필요합니다.
2. **IAM → Roles → Create role → Custom trust policy**에서 [신뢰 정책](iam/oidc-trust.json)을 넣습니다. `<ACCOUNT_ID>`는 내 AWS 계정 ID, `<EXACT_REPO_ENV_SUBJECT>`는 내 저장소의 `day1-ec2-ssh` 환경 subject로 바꿉니다.
   - 이번에 새로 만든 저장소는 `repo:OWNER@OWNER_ID/REPO@REPO_ID:environment:day1-ec2-ssh`를 씁니다. 브라우저에서 `https://api.github.com/repos/OWNER/REPO`를 열면 맨 위 `id`가 저장소 ID이고, `owner` 안의 `id`가 소유자 ID입니다. 저장소와 소유자 이름은 응답의 `full_name`을 따릅니다.
   - 불변 subject가 적용되지 않은 기존 저장소는 `repo:OWNER/REPO:environment:day1-ec2-ssh`를 씁니다. [GitHub OIDC subject](https://docs.github.com/en/actions/reference/security/oidc#immutable-subject-claims)
3. `sesac-day1-ssh-내실습ID`처럼 이름을 지어 역할을 만듭니다. 역할 상세의 **Add permissions → Create inline policy → JSON**에 [SSH 접속 정책](iam/github-ssh-role-permissions.json)을 넣습니다. `<ACCOUNT_ID>`, `<REGION>`, `<INSTANCE_ID>`를 바꾸고 역할 ARN을 기록합니다. ARN은 AWS 리소스를 고유하게 식별하는 이름입니다. 계정에 역할이 배정된 경우 내 인스턴스로 제한된 그 역할을 사용합니다.

**내 GitHub 저장소 → Settings → Secrets and variables → Actions → Variables**에 아래 값을 추가합니다.

| Repository variable | 값 |
|---|---|
| `AWS_SSH_ROLE_ARN` | `day1-ec2-ssh` 환경에 연결한 AWS 역할 ARN |
| `AWS_REGION` | EC2를 만든 실습 리전 |
| `INSTANCE_ID` | 0A에서 기록한 내 EC2 인스턴스 ID |

[학생 실습 1단계](README.md#1--actions에서-내-ec2에-빌드-지시하기)로 돌아갑니다. SSH가 연결되지 않으면 EC2의 SSM 등록, `sshd` 상태, 인스턴스 ID와 호스트 키를 확인합니다. Actions의 SSM `AccessDenied`는 역할의 인스턴스·문서 권한과 GitHub 환경 subject를 먼저 확인합니다.

## 2B · S3 버킷과 배포 권한 설정

2A의 SCP 배포를 확인한 뒤 진행합니다. S3는 객체라는 단위로 파일을 보관하는 AWS 서비스입니다.

1. **AWS 콘솔 → S3 → Buckets → Create bucket**에서 EC2와 같은 실습 리전을 선택합니다. `sesac-day1-student07-abc123`처럼 전 세계에서 유일한 이름을 정하고 기록합니다. 이름을 배정받았다면 그 이름을 사용합니다. **Block all public access**를 켜고 **SSE-S3**(S3가 저장할 때 적용하는 암호화)와 버전 관리 **Disable**을 확인합니다.
2. **AWS 콘솔 → IAM → Roles**에서 0A의 EC2 역할과 1단계의 GitHub SSH 역할을 각각 엽니다. 두 역할의 **Add permissions → Create inline policy → JSON**에서 EC2에는 [JAR 읽기 정책](iam/ec2-read-release.json), GitHub에는 [JAR 쓰기 정책](iam/github-s3-upload.json)을 추가합니다. 각 정책의 `<BUCKET>`을 방금 만든 버킷 이름으로 바꿉니다. 역할 편집 권한이 없는 계정에서는 강사가 해당 역할에 정책을 추가합니다.
3. **내 GitHub 저장소 → Settings → Secrets and variables → Actions → Variables**에 `S3_BUCKET`을 추가합니다. 값은 방금 만든 버킷 이름입니다.

**EC2의 Session Manager 셸**에서 같은 버킷 이름을 넣고 S3 배포 스크립트를 설치합니다. `aws --version`이 AWS CLI 2 버전을 표시하는지 확인합니다. AWS CLI는 AWS에 명령을 보내는 도구이며, 명령이 없으면 이 EC2 셸에서 `sudo dnf install -y awscli-2`로 설치합니다.

```bash
BUCKET='내-S3-버킷-이름'
cd "$HOME/sesac-day1/labs/01-ec2"
aws --version
sudo install -m 0755 ssm/deploy.sh /usr/local/sbin/sesac-api-deploy
printf "S3_BUCKET='%s'\n" "$BUCKET" | sudo tee /etc/sesac-api/deploy.conf >/dev/null
sudo chmod 0600 /etc/sesac-api/deploy.conf
sudo visudo -f /etc/sudoers.d/sesac-deploy
```

편집기에서 1단계에 넣은 줄을 아래처럼 바꾸고 저장합니다. 두 번째 경로가 S3에서 JAR를 내려받아 적용하는 스크립트입니다.

```sudoers
sesac-deploy ALL=(root) NOPASSWD: /usr/local/sbin/sesac-api-activate, /usr/local/sbin/sesac-api-deploy
```

[학생 실습 2B](README.md#2b--s3를-준비하고-같은-jar를-두-경로로-전달하기)로 돌아갑니다. `AccessDenied`가 나오면 업로드 실패는 GitHub 역할, 다운로드 실패는 EC2 역할의 버킷 이름과 `releases/` 경로를 확인합니다.

## 3 · Run Command와 GitHub 환경 연결

Run Command는 Systems Manager가 등록된 EC2에서 지정한 명령을 실행하게 하는 기능입니다.

1. **Systems Manager → Documents → Create document → Command or Session**에서 유형 **Command**와 콘텐츠 **JSON**을 고릅니다. `sesac-day1-deploy-내실습ID`처럼 이름을 정하고 [배포 문서](ssm/deploy-document.json)를 넣어 생성합니다. EC2 셸에서 `amazon-ssm-agent -version`이 **3.3.2746.0 이상**인지 확인합니다. 이 버전부터 문서의 `ReleaseSha`를 환경 변수로 넘기는 기능을 지원합니다.
2. **내 GitHub 저장소 → Settings → Environments**에 `day1-ec2`를 추가하고 `main`만 배포하도록 설정합니다.
3. **IAM → Roles**에서 [같은 신뢰 정책](iam/oidc-trust.json)을 사용하되 자신의 저장소와 **`day1-ec2`** 환경 subject를 넣어 새 AWS 역할을 만듭니다. **Create inline policy → JSON**에 [S3·Run Command 정책](iam/github-role-permissions.json)을 넣고 `<ACCOUNT_ID>`, `<REGION>`, `<INSTANCE_ID>`, `<BUCKET>`, `<SSM_DOC>`를 바꿉니다.
4. **GitHub → Settings → Secrets and variables → Actions → Variables**에 새 역할 ARN을 `AWS_ROLE_ARN`, 1번 문서 이름을 `SSM_DOC`로 추가합니다.

[학생 실습 3단계](README.md#3--run-command로-배포하고-롤백하기)로 돌아갑니다. 이 단계의 배포는 두 SSH 비밀을 사용하지 않습니다.
