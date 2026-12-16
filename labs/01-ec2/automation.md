# 내 EC2에 GitHub Actions 연결하기

1·2·3에서 **GitHub 환경 `day1-ec2` 하나**를 씁니다. 1·2A는 SSH만 사용합니다. GitHub용 AWS 역할과 AWS CLI는 S3를 처음 쓰는 2B부터 필요합니다.

실습 순서는 [학생 README](README.md)에서 확인합니다. 이 문서에서는 지금 진행 중인 단계의 설정을 끝내고 **이어서 진행** 링크로 돌아갑니다.

## 1 · GitHub와 EC2 연결

### Actions의 EC2 접속 키 등록

0A의 키는 **EC2 → GitHub**에서 소스를 받을 때 썼습니다. 여기서는 **GitHub Actions → EC2**에 쓸 키를 한 번 만들고 2A·2B에서도 사용합니다. 새 공개 키는 EC2에 두고, 개인 키는 GitHub 환경 비밀에 등록합니다.

이전 절차에서 배포용 키 등록을 마쳤다면 키 생성과 공개 키 등록은 건너뜁니다. EC2 셸에서 `EC2_HOST='<EC2 공인 IPv4>'`를 설정한 뒤 아래의 SSH 서버 설정부터 이어갑니다.

**AWS 콘솔** 상단에서 **CloudShell**을 엽니다. CloudShell은 브라우저에서 여는 터미널입니다. 아래를 실행하고 출력한 공개 키 한 줄을 복사합니다.

```bash
KEY_DIR=$(mktemp -d)
ssh-keygen -q -t ed25519 -N '' -f "$KEY_DIR/key"
cat "$KEY_DIR/key.pub"
```

**EC2의 Session Manager 셸**에서 `EC2_HOST`를 EC2 콘솔에 표시된 공인 IPv4로 바꾸고 실행합니다. 배포 계정 `sesac-deploy`는 공개 저장소를 HTTPS로 복제합니다. `공개 키:`가 나오면 CloudShell에서 복사한 한 줄을 붙여넣습니다. 이미 저장소를 복제했다면 `git clone` 줄은 건너뜁니다.

```bash
EC2_HOST='<EC2 공인 IPv4>'
REPO_URL=$(git -C "$HOME/sesac-day1" remote get-url origin | sed 's|^git@github\.com:|https://github.com/|')
id sesac-deploy >/dev/null 2>&1 || sudo useradd -m -s /bin/bash sesac-deploy
sudo -u sesac-deploy -H git clone -b main "$REPO_URL" /home/sesac-deploy/infra
sudo install -d -o sesac-deploy -g sesac-deploy -m 0700 /home/sesac-deploy/.ssh
read -r -p '공개 키: ' DEPLOY_PUBLIC_KEY
printf '%s\n' "$DEPLOY_PUBLIC_KEY" | sudo -u sesac-deploy sh -c \
  'umask 077; cat > "$1"' sh /home/sesac-deploy/.ssh/authorized_keys
sudo ssh-keygen -lf /home/sesac-deploy/.ssh/authorized_keys
```

같은 **EC2 셸**에서 SSH 서버를 공개 키 인증 전용으로 설정합니다. 마지막에 출력되는 `공인IP ssh-ed25519 …` 한 줄을 복사합니다.

```bash
printf '%s\n' 'AuthenticationMethods publickey' 'PermitRootLogin no' \
  | sudo tee /etc/ssh/sshd_config.d/00-sesac-lab.conf >/dev/null
sudo sshd -t && sudo systemctl enable --now sshd && sudo systemctl reload sshd
sudo sshd -T | grep -E '^(authenticationmethods|permitrootlogin) '
sudo awk -v host="$EC2_HOST" '{print host, $1, $2}' /etc/ssh/ssh_host_ed25519_key.pub
```

`authenticationmethods publickey`와 `permitrootlogin no`를 확인한 뒤 같은 **EC2 셸**에서 `sudo visudo -f /etc/sudoers.d/sesac-deploy`를 열어 아래 한 줄을 저장합니다. 배포 계정에는 이 명령만 관리자 권한으로 허용합니다.

```sudoers
sesac-deploy ALL=(root) NOPASSWD: /usr/local/sbin/sesac-api-deploy
```

**GitHub → Settings → Environments → New environment**에 `day1-ec2`를 만들고 **Deployment branches and tags**에서 `main`만 허용합니다. 아래 두 값을 **Environment secrets**에 저장합니다.

| 이름 | 값 |
|---|---|
| `EC2_SSH_KNOWN_HOSTS` | EC2에서 출력한 `공인IP ssh-ed25519 …` 한 줄 |
| `EC2_SSH_PRIVATE_KEY` | 키를 만든 **같은 CloudShell**에서 `cat "$KEY_DIR/key"`로 읽은 개인 키 전체. 화면 공유를 끈 뒤 GitHub 환경 비밀에만 입력합니다. |

저장 후 **같은 CloudShell**에서 `rm -f -- "$KEY_DIR/key" "$KEY_DIR/key.pub"`와 `rmdir -- "$KEY_DIR"`를 실행합니다.

**GitHub → Settings → Secrets and variables → Actions → Variables**에서 `EC2_HOST`에 같은 공인 IPv4를 입력합니다. 이미 배포용 키를 등록했다면 그 개인 키 비밀은 재사용하고, `EC2_SSH_KNOWN_HOSTS`의 첫 칸을 인스턴스 ID에서 공인 IPv4로 바꿉니다.

**AWS 콘솔 → EC2 → Security Groups → Inbound rules**에서 **SSH(TCP 22)**를 추가합니다. 강사가 고정 러너의 IP 대역을 안내했다면 **Custom**에 해당 대역을 넣습니다. 기본 GitHub 호스팅 러너로 실습하는 계정에서는 출발지 IP가 바뀔 수 있으므로 **1~2B 실습 시간에만** `Anywhere-IPv4 (0.0.0.0/0)`를 사용합니다. 실습을 멈추거나 2B가 끝나면 이 규칙을 삭제합니다.

GitHub 환경 비밀 두 개와 `EC2_HOST`를 확인합니다. **이어서 진행** · [README에서 1단계 배포 실행](README.md#1-배포-실행)

연결이 시간 초과되면 공인 IPv4와 22번 인바운드를 확인합니다. 호스트 키 오류가 나면 `EC2_HOST`와 `EC2_SSH_KNOWN_HOSTS`의 첫 칸 주소가 같은지 확인합니다. [Actions의 SSH 연결 스크립트](ssh/runner-ssh.sh)

## 2B · 비공개 S3 버킷과 권한 설정

### S3에 업로드할 GitHub 역할 준비

**IAM**은 AWS 리소스 접근 권한을 정합니다. **OIDC**를 연결하면 GitHub 러너가 S3에 업로드할 때 AWS 임시 자격 증명을 받습니다. 강사에게 역할 ARN을 받았다면 다음 버킷 설정으로 이동합니다. 직접 만들 경우 아래 순서로 진행합니다.

1. **AWS 콘솔 → IAM → Identity providers**에 `token.actions.githubusercontent.com`이 있는지 확인합니다. 없으면 **Add provider → OpenID Connect**에서 URL `https://token.actions.githubusercontent.com`, Audience `sts.amazonaws.com`으로 등록합니다.
2. **IAM → Roles → Create role → Custom trust policy**에 [OIDC 신뢰 정책](iam/oidc-trust.json)을 넣습니다. `<ACCOUNT_ID>`와 `<EXACT_REPO_ENV_SUBJECT>`를 바꿉니다.
   - 불변 subject를 쓰는 새 저장소는 `repo:OWNER@OWNER_ID/REPO@REPO_ID:environment:day1-ec2`를 사용합니다. `https://api.github.com/repos/OWNER/REPO`의 `id`, `owner.id`, `full_name`을 확인합니다.
   - 기존 형식의 저장소는 `repo:OWNER/REPO:environment:day1-ec2`를 사용합니다. [GitHub OIDC subject](https://docs.github.com/en/actions/reference/security/oidc#immutable-subject-claims)
3. 역할 ARN(리소스의 고유 이름)을 복사합니다. S3 권한은 아래에서 버킷 이름을 정한 뒤 추가합니다.

### 버킷과 읽기·쓰기 권한 설정

1. **AWS 콘솔 → S3 → Buckets → Create bucket**에서 EC2와 같은 리전에 비공개 버킷을 만듭니다. 고유한 이름을 지정하고 **Block all public access**를 켭니다. 기본 암호화 **SSE-S3**와 버전 관리 **Disable**을 확인합니다.
2. **IAM → Roles → Add permissions → Create inline policy → Visual**에서 기존 역할 두 개에 아래 권한을 하나씩 추가합니다. 서비스는 **S3**, **Resources → Specific → object → Add ARN**에서 `arn:aws:s3:::<BUCKET>/releases/*/app.jar`의 `<BUCKET>`을 내 버킷 이름으로 바꿔 넣습니다. 역할 편집이 제한된 계정에서는 강사가 추가합니다.

   | 역할 | 선택할 작업 |
   |---|---|
   | 0A의 EC2 역할 | `GetObject` |
   | 1의 GitHub 역할 | `PutObject` |

3. **GitHub → Settings → Secrets and variables → Actions → Variables**에 `AWS_ROLE_ARN`(GitHub용 역할 ARN), `AWS_REGION`(실습 리전), `S3_BUCKET`(버킷 이름)을 추가합니다.

두 역할에 각 권한을 저장하고 GitHub 변수를 확인합니다. **이어서 진행** · [README에서 2B 배포 실행](README.md#2b-배포-실행)

`AccessDenied`가 나오면 업로드는 GitHub 역할, 다운로드는 EC2 역할을 확인합니다. EC2 로그에 `aws: command not found`가 나오면 **EC2 셸**에서 `sudo dnf install -y awscli-2`를 실행한 뒤 다시 시도합니다.

## 3 · Run Command 연결

1. **EC2 보안 그룹**에서 1~2B에 열었던 **SSH(TCP 22)** 인바운드를 삭제했는지 확인합니다. **AWS 콘솔 → Systems Manager → Documents → Create document → Command or Session**에서 **Command**, 형식 **JSON**을 선택합니다. `sesac-day1-deploy-내실습ID`처럼 이름을 정하고 [배포 문서](ssm/deploy-document.json)를 붙여 넣어 만듭니다.
2. **IAM → Roles**에서 계속 사용한 GitHub 역할에 [Run Command 권한](iam/github-role-permissions.json)을 추가합니다. `<ACCOUNT_ID>`, `<REGION>`, `<INSTANCE_ID>`, `<SSM_DOC>`를 내 값으로 바꿉니다.
3. **GitHub → Settings → Secrets and variables → Actions → Variables**에 `SSM_DOC`(만든 문서 이름)와 `INSTANCE_ID`(0A의 EC2 인스턴스 ID)를 추가합니다.

`SSM_DOC`가 생성한 문서 이름과 같은지 확인합니다. **이어서 진행** · [README에서 3단계 배포·롤백 실행](README.md#3-배포와-롤백-실행)
