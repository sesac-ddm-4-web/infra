# 2회차 · EC2와 자동배포 연결

4A에서 EC2와 배포 연결을 한 번 준비하고 4B에서도 그대로 사용합니다. **Day 1 정리를 끝냈다면 0부터 시작합니다.** 배정된 EC2가 남아 있다면 새로 만들지 않고 같은 계정·리전에서 접속과 보안 그룹을 확인합니다.

## 0. AWS 콘솔에서 EC2 준비

1. **AWS 콘솔 → IAM → Roles**에서 강사가 배정한 **EC2 역할**을 찾습니다. 직접 만들어야 한다면 **Create role → AWS service → EC2**를 고르고 `AmazonSSMManagedInstanceCore`를 붙여 `sesac-day2-ec2-<내실습ID>`처럼 이름을 정합니다. 이 역할은 인스턴스가 Systems Manager에 연결할 때 사용합니다.
2. **EC2 → Instances → Launch instances**에서 실습용 인스턴스를 만듭니다.

   | 항목 | 설정 |
   |---|---|
   | 이름·AMI·유형 | `sesac-day2-<내실습ID>` · Amazon Linux 2023 **x86_64** · 배정받은 유형 |
   | 키 페어 | Proceed without a key pair |
   | 네트워크 | 배정받은 공개 서브넷 · Auto-assign public IP 켜기 |
   | 보안 그룹 | 인바운드 **Custom TCP 8080 → My IP** · 22와 5432는 닫아 둠 |
   | 스토리지 | 배정받은 크기 · Delete on termination 켜기 |
   | Advanced details → IAM instance profile | 위에서 확인한 Session Manager용 EC2 역할 |

   인스턴스에서 Systems Manager·패키지 저장소·GHCR로 HTTPS 연결이 가능해야 합니다. GitHub에서 SSH로 복제하는 경우 GitHub로 나가는 SSH 연결도 필요합니다.

3. 상태 검사가 통과하면 **인스턴스 ID·공인 IPv4·리전**을 기록합니다. **Connect → Session Manager → Connect**로 셸이 열리면 성공입니다. 세션이 열리지 않으면 계정·리전, 인스턴스 프로파일, 서브넷의 외부 통신을 확인합니다. [Session Manager 문제 해결](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-troubleshooting.html)

## 1. EC2에서 Docker와 PostgreSQL 준비

**GitHub → Settings → Secrets and variables → Actions → Variables**에서 `EC2_DEPLOY_STAGE`가 남아 있다면 삭제하고, 실행 중인 Day 1 배포가 끝났는지 확인합니다. **Day 1 인스턴스를 재사용한다면** 보안 그룹에서 TCP 8080의 출발지를 현재 **My IP**로 확인하고 22·5432 인바운드를 닫습니다. **EC2 Session Manager 셸**에서 `sesac-api`가 설치되어 있으면 `sudo systemctl disable --now sesac-api`로 8080 포트를 비웁니다.

**EC2 Session Manager 셸**에서 Git과 Docker를 설치합니다. Docker 상태가 `active`여야 합니다.

~~~bash
sudo dnf install -y git docker
sudo systemctl enable --now docker
sudo systemctl is-active docker
amazon-ssm-agent -version
~~~

SSM Agent가 3.3.2746.0보다 낮으면 **AWS 콘솔 → Systems Manager → Run Command**에서 내 인스턴스를 대상으로 `AWS-UpdateSSMAgent`를 실행합니다. 성공 후 접속해 버전을 다시 확인합니다. [SSM Agent 업데이트](https://docs.aws.amazon.com/systems-manager/latest/userguide/run-command-tutorial-update-software.html)

EC2에서 **내 Day 2 포크의 `main`**을 준비합니다.

- EC2에 같은 포크를 복제해 뒀다면 그 디렉터리에서 `git remote -v`로 포크 주소를 확인한 뒤 `git switch main`, `git pull --ff-only`를 실행합니다.
- 새 EC2의 **공개 포크**는 `git clone -b main https://github.com/sesac-ddm-4-web/infra-minji.git "$HOME/sesac-day2"`로 복제합니다. `infra-minji`를 내 포크 이름으로 바꿉니다.
- 새 EC2의 **비공개 포크**는 읽기 전용 배포 키로 복제합니다. EC2 셸에서 `sudo dnf install -y openssh-clients` 후 아래 명령을 실행합니다. 출력한 공개 키를 **내 포크 → Settings → Deploy keys → Add deploy key**에 등록하고 쓰기 권한은 끈 상태로 둡니다. 최초 접속에서 보이는 호스트 지문은 GitHub 공식 지문과 대조합니다. [배포 키](https://docs.github.com/en/authentication/connecting-to-github-with-ssh/managing-deploy-keys) · [GitHub SSH 지문](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/githubs-ssh-key-fingerprints)

  ~~~bash
  install -d -m 700 "$HOME/.ssh"
  ssh-keygen -t ed25519 -N '' -f "$HOME/.ssh/sesac-day2"
  cat "$HOME/.ssh/sesac-day2.pub"
  # 공개 키 등록 뒤 infra-minji를 내 포크 이름으로 바꾸어 실행
  git clone -b main -c core.sshCommand='ssh -i ~/.ssh/sesac-day2 -o IdentitiesOnly=yes' \
    git@github.com:sesac-ddm-4-web/infra-minji.git "$HOME/sesac-day2"
  ~~~

새로 복제했다면 `cd "$HOME/sesac-day2"`를 실행합니다. 저장소 루트에 `labs/02-docker/postgres/10-create-app.sh`가 보여야 합니다.

현재 저장소 루트에서 아래를 실행합니다. 이미지 주소의 `infra-minji`도 내 포크 이름의 소문자로 바꿉니다.

~~~bash
sudo install -d -m 700 /opt/sesac-day2
sudo install -m 644 labs/02-docker/postgres/10-create-app.sh /opt/sesac-day2/10-create-app.sh
sudo install -m 644 labs/01-ec2/postgres/schema.sql /opt/sesac-day2/20-schema.sql
printf '%s\n' ghcr.io/sesac-ddm-4-web/infra-minji | sudo tee /opt/sesac-day2/image-repository
sudo touch /opt/sesac-day2/db.env /opt/sesac-day2/app.env
sudo chmod 600 /opt/sesac-day2/db.env /opt/sesac-day2/app.env
~~~

`sudoedit /opt/sesac-day2/db.env`로 `POSTGRES_PASSWORD=<EC2 DB 관리자 비밀번호>`를 한 줄 저장합니다. `sudoedit /opt/sesac-day2/app.env`에는 `DB_PASSWORD=<EC2 앱 계정 비밀번호>`를 한 줄 저장합니다. 꺾쇠 부분은 각각 직접 정한 비밀번호로 바꿉니다. DB를 처음 실행할 때 이 값으로 관리자와 앱 계정을 만듭니다.

같은 EC2 셸에서 볼륨과 네트워크를 만들고 PostgreSQL을 시작합니다. 이 명령은 처음 한 번 실행합니다.

~~~bash
sudo docker network create sesac-day2
sudo docker volume create sesac-day2-db
sudo docker run -d --name sesac-day2-db --restart unless-stopped --network sesac-day2 \
  --env-file /opt/sesac-day2/db.env --env-file /opt/sesac-day2/app.env \
  -e POSTGRES_DB=sesac_lab -e POSTGRES_USER=postgres \
  -v sesac-day2-db:/var/lib/postgresql/data \
  -v /opt/sesac-day2/10-create-app.sh:/docker-entrypoint-initdb.d/10-create-app.sh:ro \
  -v /opt/sesac-day2/20-schema.sql:/docker-entrypoint-initdb.d/20-schema.sql:ro \
  postgres:16
sudo docker logs -f sesac-day2-db
~~~

`PostgreSQL init process complete` 뒤에 `database system is ready to accept connections`가 나오면 **Ctrl+C**로 로그 보기를 끝냅니다. Day 2의 EC2 DB는 이 볼륨에 저장됩니다. EC2 셸에서 앱 계정으로 테이블을 확인합니다.

~~~bash
sudo docker exec sesac-day2-db sh -c \
  'PGPASSWORD="$DB_PASSWORD" psql -h 127.0.0.1 -U sesac_app -d sesac_lab -c "SELECT body FROM public.infra_messages;"'
~~~

## 2. GHCR에 첫 이미지 게시

1. 내 포크의 **Settings → Secrets and variables → Actions → Variables**에 `DAY2_DEPLOY_ENABLED=true`를 등록합니다. 4A는 Dockerfile이 기본값입니다. `DAY2_BUILDER`에 이전 실습의 `jib` 값이 있다면 `dockerfile`로 바꿉니다.
2. **Actions → 02 · Docker lab CI/CD → Run workflow → main**으로 첫 이미지를 게시합니다. `DAY2_SSM_DOC`는 다음 단계에서 등록합니다. 이번 실행에서는 `publish`의 성공을 확인합니다.
3. [조직의 Packages 탭](https://github.com/orgs/sesac-ddm-4-web/packages)에서 내 포크 이름과 같은 패키지를 선택합니다. 패키지 관리자 권한으로 **Package settings → Danger Zone → Change visibility → Public**을 선택합니다. 공개하면 누구나 이미지를 받을 수 있고, 다시 Private으로 바꿀 수 없습니다. [GitHub 패키지 공개 설정](https://docs.github.com/en/packages/learn-github-packages/configuring-a-packages-access-control-and-visibility#configuring-visibility-of-packages-for-an-organization)

## 3. Run Command와 GitHub Actions 연결

**SSM Run Command**는 Systems Manager에서 EC2에 작업을 지시하는 기능입니다. Actions의 **IAM 사용자**는 지시를 보내고 결과를 읽습니다. [0에서 지정한 EC2 역할](#0-aws-콘솔에서-ec2-준비)은 인스턴스에 연결됩니다.

1. **AWS 콘솔 → Systems Manager → Documents → Create document → Command or Session**에서 유형 **Command**, 형식 **YAML**을 선택합니다. `sesac-day2-deploy-<내실습ID>`처럼 이름을 정하고 [Day 2 배포 문서](deploy-ec2.yml)의 전체 내용을 넣어 생성합니다.
2. **AWS 콘솔 → IAM → Users**에서 강사가 배정한 실습 사용자를 열거나, Day 1 때 삭제했다면 `sesac-day2-actions-<내실습ID>`처럼 새 사용자를 만듭니다. 새 사용자의 콘솔 액세스는 끈 상태로 둡니다. **Permissions → Add permissions → Create inline policy → JSON**에 [Run Command 권한 예제](../01-ec2/iam/github-run-command-permissions.json)를 넣고 다음 값을 모두 바꾼 뒤 `sesac-day2-run-command`처럼 이름을 지어 저장합니다.

   | 자리 표시자 | 입력 |
   |---|---|
   | `<REGION>`, `<ACCOUNT_ID>` | Day 2 인스턴스의 리전과 AWS 계정 ID |
   | `<INSTANCE_ID>` | Day 2에 사용할 인스턴스 ID |
   | `<SSM_DOC>` | 방금 만든 Day 2 Command 문서 이름 |

3. 위에서 권한을 설정한 사용자의 실습 키가 유효하면 재사용합니다. Day 1 때 키를 삭제했다면 **IAM → 해당 사용자 → Security credentials → Create access key → Application running outside AWS**에서 발급합니다. **GitHub → 내 포크 → Settings → Environments**에서 워크플로가 참조하는 `day1-ec2` 환경을 만들거나 다시 열고, **Deployment branches and tags**에 `main`을 허용합니다. 키를 환경 비밀에 등록한 뒤 아래 변수를 입력합니다. `DAY2_SSM_DOC`는 마지막에 저장합니다.

   | 등록 위치 | 이름과 값 |
   |---|---|
   | `day1-ec2` → Environment secrets | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` |
   | Settings → Secrets and variables → Actions → Variables | `AWS_REGION`에 실습 리전, `INSTANCE_ID`에 0에서 확인한 Day 2 인스턴스 ID |
   | 같은 Variables | `DAY2_SSM_DOC`에 Day 2 Command 문서 이름 |

4. **GitHub Actions → 02 · Docker lab CI/CD → Run workflow → main**에서 `publish`와 `deploy`가 모두 성공하는지 확인합니다. **Systems Manager → Run Command → Command history**에서 Actions에 출력된 Command ID의 대상이 내 인스턴스이고 상태가 `Success`인지 확인합니다.

[4A로 돌아가 브라우저에서 확인](README.md#4a-dockerfile로-ec2-자동배포)

## 문제 해결

| 증상 | 확인 |
|---|---|
| Actions의 `deploy`가 건너뛰어짐 | `publish` 성공 여부와 `DAY2_SSM_DOC` 확인 |
| Run Command가 `AccessDenied`로 실패 | IAM 정책의 Day 2 문서 ARN과 인스턴스 ARN 확인 |
| EC2에서 이미지 pull이 실패 | GHCR 패키지 공개 여부, `/opt/sesac-day2/image-repository`의 주소, EC2의 HTTPS 송신 확인 |
| 앱 접속이 안 됨 | EC2에서 `sudo docker ps`, `sudo docker logs sesac-day2-app`, `curl -fsS http://127.0.0.1:8080/version` 실행. EC2 내부에서 응답하면 보안 그룹의 8080과 현재 내 IP를 확인 |

[실습 종료 · 내가 만든 리소스 정리하기](README.md#실습-종료--내가-만든-리소스-정리하기)
