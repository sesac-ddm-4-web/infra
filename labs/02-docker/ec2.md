# 2회차 · EC2와 자동배포 연결

4A에서 새 EC2를 준비하고 4B에서도 같은 인스턴스와 DB를 사용합니다. 이미 GHCR로 준비했다면 [기존 EC2 전환](#기존-ec2를-docker-hub로-전환)부터 진행합니다.

## 0. AWS 콘솔에서 EC2 준비

1. **EC2 → Instances → Launch instances**에서 만듭니다.

   | 항목 | 설정 |
   |---|---|
   | AMI / 유형 | Amazon Linux 2023 (x86_64), 안내받은 유형 |
   | 키 페어 | Proceed without a key pair |
   | 네트워크 | 지정 공개 서브넷, 공인 IPv4 자동 할당 켜기 |
   | 보안 그룹 | 인바운드 8080 → My IP. 22와 5432는 닫아 둡니다. |
   | 스토리지 | Delete on termination 켜기 |
   | IAM instance profile | Session Manager용 EC2 역할. 직접 만들면 `AmazonSSMManagedInstanceCore`를 붙입니다. |

2. 상태 검사 통과 후 **Connect → Session Manager → Connect**로 접속합니다. 인스턴스 ID와 공인 IPv4를 기록합니다.

## 1. EC2에서 Docker와 PostgreSQL 준비

**EC2 Session Manager 셸**에서 실행합니다. Docker 상태가 `active`인지 확인합니다.

~~~bash
sudo dnf install -y git docker openssh-clients
sudo systemctl enable --now docker
sudo systemctl is-active docker
~~~

[Day 1 실습 0A](../01-ec2/README.md#0a--ec2에서-직접-빌드하고-실행하기)와 같은 방식으로 SSH 키를 만듭니다. 저장 경로는 **Enter**로 기본값을 선택하고, 이미 키가 있으면 덮어쓰지 않습니다.

~~~bash
ssh-keygen -t ed25519 -C "sesac-day2-ec2"
cat ~/.ssh/id_ed25519.pub
~~~

**GitHub → 내 계정 Settings → SSH and GPG keys → New SSH key**에서 제목을 `sesac-day2-ec2`로 입력하고 **Authentication Key**로 공개 키 한 줄을 등록합니다. 이미 등록한 같은 키는 그대로 씁니다.

**같은 EC2 셸**에서 `ssh -T git@github.com`을 실행합니다. 첫 연결의 지문을 [GitHub 공식 지문](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/githubs-ssh-key-fingerprints)과 대조합니다. `Hi <내 GitHub 사용자명>!`이 보이면 `OWNER/REPO`를 내 실습 저장소로 바꿔 복제합니다.

~~~bash
git clone -b main git@github.com:OWNER/REPO.git "$HOME/sesac-day2"
cd "$HOME/sesac-day2"
~~~

**EC2의 저장소 루트**에서 아래를 실행합니다. 아래 이미지 주소에서 `docker-user`를 내 Docker Hub 사용자명으로 바꿉니다.

~~~bash
sudo install -d -m 700 /opt/sesac-day2
sudo install -m 644 labs/02-docker/postgres/10-create-app.sh /opt/sesac-day2/10-create-app.sh
sudo install -m 644 labs/01-ec2/postgres/schema.sql /opt/sesac-day2/20-schema.sql
printf '%s\n' docker.io/docker-user/sesac-day2 | sudo tee /opt/sesac-day2/image-repository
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

## 2. Docker Hub에 첫 이미지 게시

1. **Docker Hub → Repositories → Create repository**에서 내 계정 아래에 이름이 `sesac-day2`인 **Public** 저장소를 만듭니다.
2. **[Docker Home](https://app.docker.com/) → 프로필 → Account settings → Personal access tokens → Generate new token**에서 **Repo Read & Write** 권한으로 토큰을 발급합니다. 실습 기간에 맞춰 만료일을 정하고 생성 직후 토큰을 복사합니다. [Docker Hub 토큰 발급](https://docs.docker.com/security/access-tokens/personal-access-tokens/)
3. **GitHub → 내 실습 저장소 → Settings → Secrets and variables → Actions**에서 등록합니다.

   | 위치 | 이름 | 값 |
   |---|---|---|
   | Variables | `DOCKERHUB_USERNAME` | 내 Docker Hub 사용자명 |
   | Secrets | `DOCKERHUB_TOKEN` | 발급한 토큰 |
   | Variables | `DAY2_DEPLOY_ENABLED` | `true` |

   Day 1의 `EC2_DEPLOY_STAGE`가 남아 있다면 삭제합니다. 4A에서는 `DAY2_BUILDER`를 비워 두거나 `dockerfile`을 사용합니다.
4. 앱 인사말을 바꾸고 `main`에 커밋·푸시합니다. **Actions → 02 · Docker lab CI/CD**에서 `publish`가 성공하고 Docker Hub의 `sesac-day2`에 실행별 태그가 보이면 됩니다. `DAY2_SSM_DOC`는 다음 단계에서 등록합니다.

## 3. Run Command와 GitHub Actions 연결

**SSM Run Command**는 Systems Manager에서 EC2에 작업을 지시하는 기능입니다. Actions의 **IAM 사용자**는 지시를 보내고 결과를 읽습니다. [0에서 지정한 EC2 역할](#0-aws-콘솔에서-ec2-준비)은 인스턴스에 연결됩니다.

1. **AWS 콘솔 → Systems Manager → Documents → Create document → Command or Session**에서 유형 **Command**, 형식 **YAML**을 선택합니다. `sesac-day2-deploy-<내실습ID>`처럼 이름을 정하고 [Day 2 배포 문서](deploy-ec2.yml)의 전체 내용을 넣어 생성합니다.
2. **AWS 콘솔 → IAM → Users**에서 강사가 배정한 실습 사용자를 열거나, Day 1 때 삭제했다면 `sesac-day2-actions-<내실습ID>`처럼 새 사용자를 만듭니다. 새 사용자의 콘솔 액세스는 끈 상태로 둡니다. **Permissions → Add permissions → Create inline policy → JSON**에 [Run Command 권한 예제](../01-ec2/iam/github-run-command-permissions.json)를 넣고 다음 값을 모두 바꾼 뒤 `sesac-day2-run-command`처럼 이름을 지어 저장합니다.

   | 자리 표시자 | 입력 |
   |---|---|
   | `<REGION>`, `<ACCOUNT_ID>` | Day 2 인스턴스의 리전과 AWS 계정 ID |
   | `<INSTANCE_ID>` | Day 2에 사용할 인스턴스 ID |
   | `<SSM_DOC>` | 방금 만든 Day 2 Command 문서 이름 |

3. 위에서 권한을 설정한 사용자의 실습 키가 유효하면 재사용합니다. Day 1 때 키를 삭제했다면 **IAM → 해당 사용자 → Security credentials → Create access key → Application running outside AWS**에서 발급합니다. **GitHub → 내 실습 저장소 → Settings → Environments**에서 워크플로가 참조하는 `day1-ec2` 환경을 만들거나 다시 열고, **Deployment branches and tags**에 `main`을 허용합니다. 키를 환경 비밀에 등록한 뒤 아래 변수를 입력합니다. `DAY2_SSM_DOC`는 마지막에 저장합니다.

   | 등록 위치 | 이름과 값 |
   |---|---|
   | `day1-ec2` → Environment secrets | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` |
   | Settings → Secrets and variables → Actions → Variables | `AWS_REGION`에 실습 리전, `INSTANCE_ID`에 0에서 확인한 Day 2 인스턴스 ID |
   | 같은 Variables | `DAY2_SSM_DOC`에 Day 2 Command 문서 이름 |

4. **GitHub Actions → 02 · Docker lab CI/CD → Run workflow → main**에서 `publish`와 `deploy`가 모두 성공하는지 확인합니다. **Systems Manager → Run Command → Command history**에서 Actions에 출력된 Command ID의 대상이 내 인스턴스이고 상태가 `Success`인지 확인합니다.

[4A로 돌아가 브라우저에서 확인](README.md#4a-dockerfile로-ec2-자동배포)

## 기존 EC2를 Docker Hub로 전환

1. GitHub에서 `DAY2_SSM_DOC`의 기존 값을 메모하고 변수를 잠시 삭제합니다. 위 [2단계](#2-docker-hub에-첫-이미지-게시)에 따라 Docker Hub 저장소와 인증을 설정하고 첫 게시까지 확인합니다.
2. **EC2 Session Manager 셸**에서 `docker-user`를 내 Docker Hub 사용자명으로 바꾸고 아래를 실행합니다.

   ~~~bash
   printf '%s\n' docker.io/docker-user/sesac-day2 | sudo tee /opt/sesac-day2/image-repository
   sudo docker pull docker.io/docker-user/sesac-day2:day2
   ~~~

3. **AWS 콘솔 → Systems Manager → Documents**에서 기존 Day 2 문서를 열고, 최신 [deploy-ec2.yml](deploy-ec2.yml) 내용으로 새 버전을 저장합니다. **Versions**에서 그 버전을 **Default version**으로 지정합니다. [SSM 문서 버전](https://docs.aws.amazon.com/systems-manager/latest/userguide/documents.html)
4. GitHub의 `DAY2_SSM_DOC`에 기존 문서 이름을 다시 등록합니다. 앱을 변경해 `main`에 푸시한 뒤 `publish`·`deploy` 성공과 EC2의 `/version`을 확인합니다.

## 문제 해결

| 증상 | 확인 |
|---|---|
| GitHub SSH에서 `Permission denied (publickey)` | EC2의 `~/.ssh/id_ed25519.pub`를 내 GitHub 계정에 등록했는지 확인합니다. 이전 안내로 이미 복제한 경우 저장소에서 `git config --local --get core.sshCommand`를 확인하고, `~/.ssh/sesac-day2`를 지정한 설정이면 `git config --local --unset core.sshCommand`를 실행합니다. |
| Run Command에서 `ENV_VAR` 파라미터를 읽지 못함 | EC2 셸의 `amazon-ssm-agent -version`이 3.3.2746.0 미만이면 AWS 콘솔의 Run Command에서 [AWS-UpdateSSMAgent](https://docs.aws.amazon.com/systems-manager/latest/userguide/run-command-tutorial-update-software.html)를 실행합니다. |
| Docker Hub 게시 실패 | `DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN`, 대상 저장소 이름, 토큰의 쓰기 권한을 확인합니다. |
| Actions의 `deploy`가 건너뛰어짐 | `publish` 성공 여부와 `DAY2_SSM_DOC` 확인 |
| Run Command가 `AccessDenied`로 실패 | IAM 정책의 Day 2 문서 ARN과 인스턴스 ARN 확인 |
| EC2에서 이미지 pull이 실패 | Docker Hub 저장소가 Public인지, `/opt/sesac-day2/image-repository`의 주소, EC2의 HTTPS 송신 확인 |
| 8080 포트를 이미 사용 중 | 같은 EC2에서 Day 1의 `sesac-api`가 실행 중이면 Session Manager 셸에서 `sudo systemctl disable --now sesac-api`를 실행합니다. |
| 앱 접속이 안 됨 | EC2에서 `sudo docker ps`, `sudo docker logs sesac-day2-app`, `curl -fsS http://127.0.0.1:8080/version` 실행. EC2 내부에서 응답하면 보안 그룹의 8080과 현재 내 IP를 확인 |

[실습 종료 · 내가 만든 리소스 정리하기](README.md#실습-종료--내가-만든-리소스-정리하기)
