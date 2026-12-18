# 2회차 · EC2와 자동배포 연결

Day 1의 Amazon Linux 2023(x86_64) 인스턴스, Session Manager, GitHub 환경 `day1-ec2`와 AWS 액세스 키를 사용합니다. Actions는 기본 `GITHUB_TOKEN`으로 GHCR에 이미지를 올리고, 기존 AWS 키로 SSM Run Command를 호출합니다. EC2는 공개 GHCR 이미지 주소로 앱을 받습니다. [Day 1 배포 연결 안내](../01-ec2/automation.md)

## 1. EC2에서 PostgreSQL 준비

**GitHub → Settings → Secrets and variables → Actions → Variables**에서 `EC2_DEPLOY_STAGE`를 삭제하고, 실행 중인 Day 1 배포가 끝났는지 확인합니다. EC2의 Day 1 앱과 Docker 앱은 같은 8080번 포트를 사용합니다. 보안 그룹에 8080번은 **My IP**로 유지하고, 22번과 5432번은 닫아 둡니다.

**EC2 Session Manager 셸**에서 Day 1에 복제한 실습 저장소의 `main`을 갱신합니다.

~~~bash
cd "$HOME/sesac-day1"
git switch main
git pull --ff-only
~~~

Day 2에 새 포크를 만들었다면 위 명령 대신 `git clone -b main git@github.com:sesac-ddm-4-web/infra-minji.git "$HOME/sesac-day2"`와 `cd "$HOME/sesac-day2"`를 실행합니다. `infra-minji`는 내 포크 이름으로 바꿉니다.

현재 저장소 루트에서 아래를 실행합니다. 이미지 주소의 `infra-minji`도 내 포크 이름의 소문자로 바꿉니다.

~~~bash
sudo systemctl disable --now sesac-api
sudo dnf install -y docker
sudo systemctl enable --now docker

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

## 3. Day 1 액세스 키로 Run Command 연결

1. **AWS 콘솔 → Systems Manager → Documents → Create document → Command or Session**에서 **Command**, 형식 **YAML**을 선택합니다. `sesac-day2-deploy-내실습ID`처럼 이름을 정하고 [Day 2 배포 문서](deploy-ec2.yml)를 붙여 넣습니다. 이 문서는 `ENV_VAR` 파라미터를 지원하는 SSM Agent 3.3.2746.0 이상이 필요합니다. [AWS SSM 문서 작성 안내](https://docs.aws.amazon.com/systems-manager/latest/userguide/documents-creating-content.html)
2. Day 1에 쓴 IAM 사용자의 Run Command 정책에서 `ssm:SendCommand`의 `Resource`에 이번 문서 ARN `arn:aws:ssm:<REGION>:<ACCOUNT_ID>:document/<DAY2_SSM_DOC>`을 추가합니다. Day 1의 3단계를 건너뛰었다면 [Day 1 Run Command 정책](../01-ec2/iam/github-run-command-permissions.json)을 그대로 사용하고 `<SSM_DOC>`에 방금 만든 Day 2 문서 이름을 넣습니다.
3. 같은 포크의 GitHub 설정에서 아래 값을 확인합니다. 마지막으로 `DAY2_SSM_DOC`를 추가하면 다음 실행부터 EC2 배포가 이어집니다.

   | 등록 위치 | 값 |
   |---|---|
   | **Settings → Environments → day1-ec2 → Environment secrets** | Day 1의 `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` |
   | **Settings → Secrets and variables → Actions → Variables** | Day 1의 `AWS_REGION`, `INSTANCE_ID` |
   | 같은 **Variables** | `DAY2_SSM_DOC`에 방금 만든 SSM 문서 이름 |

[4A로 돌아가 배포 실행](README.md#4a-dockerfile로-ec2-자동배포)

## 확인과 정리

| 증상 | 확인 |
|---|---|
| Actions의 `deploy`가 건너뛰어짐 | `publish` 성공 여부와 `DAY2_SSM_DOC` 확인 |
| Run Command가 `AccessDenied`로 실패 | IAM 정책의 Day 2 문서 ARN과 인스턴스 ARN 확인 |
| EC2에서 이미지 pull이 실패 | GHCR 패키지 공개 여부, `/opt/sesac-day2/image-repository`의 주소, EC2의 HTTPS 송신 확인 |
| 앱 접속이 안 됨 | EC2에서 `sudo docker ps`, `sudo docker logs sesac-day2-app`, `curl -fsS http://127.0.0.1:8080/version` 실행. EC2 내부에서 응답하면 보안 그룹의 8080과 현재 내 IP를 확인 |

실습을 끝낼 때 `DAY2_DEPLOY_ENABLED`를 삭제하고 실행 중인 Actions가 끝난 뒤 EC2에서 `sudo docker stop sesac-day2-app sesac-day2-db`를 실행합니다. 중지한 컨테이너는 `sudo docker start sesac-day2-db sesac-day2-app`으로 다시 시작할 수 있습니다. 데이터까지 지울 때만 컨테이너를 삭제한 뒤 `sudo docker volume rm sesac-day2-db`를 실행합니다.
