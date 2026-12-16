# 내 EC2에 GitHub Actions 연결하기

1·2·3에서 **GitHub 환경 `day1-ec2` 하나**를 씁니다. 1·2A는 SSH 키를 사용합니다. 2B에서 실습용 AWS 액세스 키를 등록하고 3에서도 같은 키를 씁니다.

실습 순서는 [학생 README](README.md)에서 확인합니다. 이 문서에서는 지금 진행 중인 단계의 설정을 끝내고 **이어서 진행** 링크로 돌아갑니다.

## 1 · GitHub와 EC2 연결

### Actions의 EC2 접속 키 등록

0A의 키는 **EC2 → GitHub**에서 소스를 받을 때 썼습니다. 여기서는 **GitHub Actions → EC2**에 쓸 키를 한 번 만들고 2A·2B에서도 사용합니다. 새 공개 키는 EC2에 두고, 개인 키는 GitHub 환경 비밀에 등록합니다.

**AWS 콘솔** 상단에서 **CloudShell**을 엽니다. CloudShell은 브라우저에서 여는 터미널입니다. 아래를 실행하고 출력한 공개 키 한 줄을 복사합니다.

```bash
KEY_DIR=$(mktemp -d)
ssh-keygen -q -t ed25519 -N '' -f "$KEY_DIR/key"
cat "$KEY_DIR/key.pub"
```

**EC2의 Session Manager 셸**에서 공인 IPv4를 내 값으로 바꾸고 [SSH 준비 스크립트](ssh/setup.sh)를 실행합니다.

```bash
cd "$HOME/sesac-day1"
bash labs/01-ec2/ssh/setup.sh '<EC2 공인 IPv4>'
```

`공개 키` 입력에 CloudShell에서 복사한 한 줄을 붙여넣습니다. 이미 등록한 배포 키를 계속 쓰려면 키 생성은 건너뛰고 **Enter**만 누릅니다. 스크립트가 배포 계정·저장소·공개 키 인증·서비스 적용 권한을 준비합니다. 마지막에 `EC2_SSH_KNOWN_HOSTS 값` 아래로 출력되는 `공인IP ssh-ed25519 …` 한 줄을 복사합니다.

**GitHub**에서 환경 `day1-ec2`를 만들고 **Deployment branches and tags**에서 `main`만 허용합니다. 아래 값을 등록합니다.

| 등록 위치 | 이름 | 값 |
|---|---|---|
| Settings → Environments → day1-ec2 → Environment secrets | `EC2_SSH_PRIVATE_KEY` | 같은 CloudShell에서 `cat "$KEY_DIR/key"`로 읽은 개인 키 전체. 이미 저장한 키는 재사용합니다. |
| 같은 환경의 Environment secrets | `EC2_SSH_KNOWN_HOSTS` | EC2가 출력한 `공인IP ssh-ed25519 …` 한 줄 |
| Settings → Secrets and variables → Actions → Variables | `EC2_HOST` | EC2 공인 IPv4 |
| 같은 Variables | `EC2_DEPLOY_STAGE` | `1` |

개인 키를 복사할 때 화면 공유를 끕니다. 키를 새로 만들었다면 저장 후 **같은 CloudShell**에서 `rm -f -- "$KEY_DIR/key" "$KEY_DIR/key.pub"`와 `rmdir -- "$KEY_DIR"`를 실행합니다.

**AWS 콘솔 → EC2 → Security Groups → Inbound rules**에서 **SSH(TCP 22)**를 추가합니다. 강사가 고정 러너의 IP 대역을 안내했다면 **Custom**에 해당 대역을 넣습니다. 기본 GitHub 호스팅 러너로 실습하는 계정에서는 출발지 IP가 바뀔 수 있으므로 **1~2B 실습 시간에만** `Anywhere-IPv4 (0.0.0.0/0)`를 사용합니다. 실습을 멈추거나 2B가 끝나면 이 규칙을 삭제합니다.

GitHub 환경 비밀 두 개와 `EC2_HOST`를 확인합니다. **이어서 진행** · [README에서 1단계 배포 실행](README.md#1-배포-실행)

연결이 시간 초과되면 공인 IPv4와 22번 인바운드를 확인합니다. 호스트 키 오류가 나면 `EC2_HOST`와 `EC2_SSH_KNOWN_HOSTS`의 첫 칸 주소가 같은지 확인합니다. [Actions의 SSH 연결 스크립트](ssh/runner-ssh.sh)

## 2B · 비공개 S3 버킷과 권한 설정

**IAM**은 AWS 리소스의 접근 권한을 관리합니다. **액세스 키**는 Actions가 AWS API를 호출할 때 쓰는 자격 증명입니다. 강사가 버킷과 권한을 준비했다면 배정값으로 4번부터 진행합니다.

1. **AWS 콘솔 → S3 → Buckets → Create bucket**에서 EC2와 같은 리전에 버킷을 만듭니다. 고유한 이름을 지정하고 **Block all public access**를 켠 상태로 둡니다.
2. **IAM → Users → Create user**에서 Actions 전용 실습 사용자를 만듭니다. 콘솔 접속은 선택하지 않습니다. **사용자 → Permissions → Add permissions → Create inline policy**에서 **S3 → PutObject**를 허용합니다.
3. **IAM → Roles**에서 0A의 EC2 역할을 열고 같은 방식으로 **S3 → GetObject**를 허용합니다. 두 권한의 **Resources → Specific → object → Add ARN**에 같은 `arn:aws:s3:::<BUCKET>/releases/*/app.jar`를 넣습니다. `<BUCKET>`은 내 버킷 이름입니다.
4. **IAM → Users → 실습 사용자 → Security credentials → Create access key**에서 **Application running outside AWS**를 선택합니다. 새 키의 ID와 비밀 키를 **GitHub → Settings → Environments → day1-ec2 → Environment secrets**에 등록합니다. 키까지 배정받았다면 배정된 키를 등록합니다.

   | 이름 | 값 |
   |---|---|
   | `AWS_ACCESS_KEY_ID` | 액세스 키 ID |
   | `AWS_SECRET_ACCESS_KEY` | 비밀 액세스 키 |

5. **GitHub → Settings → Secrets and variables → Actions → Variables**에 `AWS_REGION`(실습 리전)과 `S3_BUCKET`(버킷 이름)을 추가합니다.

**이어서 진행** · [README에서 2B 배포 실행](README.md#2b-배포-실행)

`AccessDenied`가 나오면 업로드는 실습 IAM 사용자의 `PutObject`, 다운로드는 EC2 역할의 `GetObject`를 확인합니다. EC2 로그에 `aws: command not found`가 나오면 **EC2 셸**에서 `sudo dnf install -y awscli-2`를 실행한 뒤 다시 시도합니다.

## 3 · Run Command 연결

1. **EC2 보안 그룹**에서 1~2B에 열었던 **SSH(TCP 22)** 인바운드를 삭제했는지 확인합니다. **AWS 콘솔 → Systems Manager → Documents → Create document → Command or Session**에서 **Command**, 형식 **JSON**을 선택합니다. `sesac-day1-deploy-내실습ID`처럼 이름을 정하고 [배포 문서](ssm/deploy-document.json)를 붙여 넣어 만듭니다.
2. **IAM → Users**에서 2B에 사용한 실습 사용자를 열고 **Permissions → Add permissions → Create inline policy → JSON**에 [Run Command 권한](iam/github-run-command-permissions.json)을 넣습니다. `<ACCOUNT_ID>`, `<REGION>`, `<INSTANCE_ID>`, `<SSM_DOC>`를 내 값으로 바꿉니다.
3. **GitHub**에서 Run Command에 필요한 값으로 바꿉니다. 2B의 배포가 끝난 뒤 SSH 전용 값은 바로 삭제합니다.

   | 등록 위치 | 3단계에서 할 일 |
   |---|---|
   | **Settings → Secrets and variables → Actions → Variables** | `SSM_DOC`(만든 문서 이름)와 `INSTANCE_ID`(0A의 EC2 인스턴스 ID)를 추가하고 `EC2_HOST`를 삭제합니다. `AWS_REGION`과 `S3_BUCKET`은 계속 사용합니다. |
   | **Settings → Environments → day1-ec2 → Environment secrets** | `EC2_SSH_PRIVATE_KEY`와 `EC2_SSH_KNOWN_HOSTS`를 삭제합니다. `AWS_ACCESS_KEY_ID`와 `AWS_SECRET_ACCESS_KEY`는 계속 사용합니다. |

`SSM_DOC`가 생성한 문서 이름과 같은지 확인합니다. **이어서 진행** · [README에서 3단계 배포·롤백 실행](README.md#3-배포와-롤백-실행)
