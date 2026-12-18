# 2회차 · PostgreSQL과 Spring을 컨테이너로 실행하고 EC2에 배포하기

1회차와 같은 앱과 스키마를 씁니다. **이미지**는 실행에 필요한 파일을 묶은 것이고, **컨테이너**는 그 이미지로 만든 실행 환경입니다. **볼륨**은 컨테이너를 교체해도 데이터를 보관하는 저장 공간입니다.

| 단계 | 실습 | 다음으로 넘어가는 기준 |
|---|---|---|
| [1](#1-postgresql을-컨테이너로-실행) | 로컬 PostgreSQL과 볼륨 | DB 컨테이너 교체 후에도 메시지가 남음 |
| [2A](#2a-dockerfile-이미지로-로컬에서-실행) | Dockerfile 빌드와 `docker run` | 앱에서 1의 메시지를 읽음 |
| [2B](#2b-jib-이미지로-로컬에서-실행) | Jib 빌드와 `docker run` | 앱을 교체해도 같은 DB 메시지가 보임 |
| [3](#3-compose로-로컬에서-앱과-db-실행) | Compose로 앱과 PostgreSQL 실행 | 컨테이너를 내려도 Compose DB 메시지가 남음 |
| [4A](#4a-dockerfile로-ec2-자동배포) | Actions → GHCR → EC2, Dockerfile 빌드 | EC2에 새 앱 버전이 반영되고 EC2 DB 메시지가 남음 |
| [4B](#4b-jib로-ec2-자동배포) | 같은 배포 경로에서 Jib 빌드 | Jib 이미지로 바뀌고 EC2 DB 메시지가 남음 |

### 시작 전

원본 저장소에서 **Fork**를 눌러 Owner를 `sesac-ddm-4-web`로 선택하고, `infra-<내 GitHub ID>`처럼 조직에서 고유한 저장소 이름을 입력합니다. 2회차 코드가 별도 브랜치에 있다면 포크할 때 **Copy the main branch only**를 해제하고, 강사가 안내한 브랜치의 코드를 **내 포크의 `main`**으로 가져옵니다. 포크의 **Actions** 탭에서 워크플로 활성화 버튼이 보이면 활성화합니다.

내 포크를 로컬에 복제해 **저장소 루트**에서 시작합니다. Docker Desktop 또는 Docker Engine과 Compose v2가 필요합니다. 명령은 **로컬 Bash 터미널**에서 실행합니다. Windows에서는 Docker Desktop을 연결한 WSL의 Bash를 사용합니다. 2B에는 로컬 JDK 21도 필요합니다.

~~~bash
docker info
docker compose version
if [ ! -f labs/02-docker/.env ]; then
  cp labs/02-docker/lab.env.example labs/02-docker/.env
fi
~~~

처음 만들었다면 `labs/02-docker/.env`에 `POSTGRES_PASSWORD`(DB 관리자)와 `DB_PASSWORD`(앱 계정)의 실습용 비밀번호를 각각 넣습니다. Git과 이미지 빌드에서는 이 파일을 제외합니다.

### 1. PostgreSQL을 컨테이너로 실행

같은 Docker 네트워크에 붙은 컨테이너는 서로 이름으로 연결할 수 있습니다. 아래 명령은 볼륨과 초기화 파일을 연결해 DB 컨테이너를 띄웁니다. [앱 계정 생성 스크립트](postgres/10-create-app.sh)와 [1회차 메시지 테이블](../01-ec2/postgres/schema.sql)은 빈 볼륨에서 자동으로 실행됩니다.

~~~bash
docker network create sesac-day2
docker volume create sesac-day2-db

start_db() {
  docker run -d --name sesac-db --network sesac-day2 \
    --env-file labs/02-docker/.env \
    -e POSTGRES_DB=sesac_lab -e POSTGRES_USER=postgres \
    -v sesac-day2-db:/var/lib/postgresql/data \
    -v "$PWD/labs/02-docker/postgres/10-create-app.sh:/docker-entrypoint-initdb.d/10-create-app.sh:ro" \
    -v "$PWD/labs/01-ec2/postgres/schema.sql:/docker-entrypoint-initdb.d/20-schema.sql:ro" \
    postgres:16
}
start_db
docker logs -f sesac-db
~~~

로그에 `database system is ready to accept connections`가 나오면 **Ctrl+C**로 로그 보기만 끝냅니다. 첫 실행에서는 `PostgreSQL init process complete` 뒤에 나오는 준비 메시지를 기다립니다.

~~~bash
docker exec sesac-db psql -U postgres -d sesac_lab \
  -c "INSERT INTO public.infra_messages (body) VALUES ('2회차 DB에 저장한 메시지');"
docker rm -f sesac-db
start_db
~~~

새 컨테이너가 준비되면 **같은 로컬 터미널**에서 앱 계정으로 조회합니다. 같은 메시지가 나오면 볼륨이 데이터를 보관한 것입니다. 연결이 아직 안 되면 `docker logs sesac-db`에서 준비 상태를 본 뒤 다시 조회합니다.

~~~bash
docker exec sesac-db sh -c \
  'PGPASSWORD="$DB_PASSWORD" psql -h 127.0.0.1 -U sesac_app -d sesac_lab -c "SELECT body FROM public.infra_messages;"'
~~~

### 2A. Dockerfile 이미지로 로컬에서 실행

[Dockerfile](Dockerfile)은 테스트와 JAR 빌드를 실행하고, 최종 이미지에 Java 런타임과 JAR를 넣습니다. **저장소 루트**에서 빌드한 뒤 그 이미지로 앱 컨테이너를 시작합니다.

~~~bash
docker build -f labs/02-docker/Dockerfile -t sesac-infra:dockerfile .

start_app() {
  docker run -d --name sesac-app --network sesac-day2 \
    -p 127.0.0.1:8080:8080 --env-file labs/02-docker/.env \
    -e SPRING_PROFILES_ACTIVE=postgres -e DB_USER=sesac_app \
    -e DB_URL=jdbc:postgresql://sesac-db:5432/sesac_lab "$1"
}
start_app sesac-infra:dockerfile
docker logs -f sesac-app
~~~

Spring 시작 로그가 나오면 **Ctrl+C**로 로그 보기를 끝냅니다. [로컬 앱](http://localhost:8080)에서 **실습 메시지 불러오기**를 눌러 1에서 저장한 메시지를 확인합니다. 같은 Docker 네트워크에서 앱은 DB 컨테이너를 `sesac-db`라는 이름으로 찾습니다.

### 2B. Jib 이미지로 로컬에서 실행

**Jib**는 Java 앱을 이미지로 만드는 Gradle 플러그인입니다. [build.gradle](../../backend/build.gradle)에 정의한 `jibDockerBuild`로 로컬 Docker에 이미지를 만든 뒤, 2A와 같은 터미널의 `start_app`으로 앱을 교체합니다.

~~~bash
(cd backend && ./gradlew --no-daemon test jibDockerBuild)
docker rm -f sesac-app
start_app sesac-infra:jib
docker logs -f sesac-app
~~~

[로컬 앱](http://localhost:8080)을 새로고침해 같은 DB 메시지가 보이는지 확인합니다. `docker ps`의 `IMAGE` 열에 `sesac-infra:jib`가 표시됩니다. 두 이미지의 레이어를 비교하려면 `docker history sesac-infra:dockerfile`과 `docker history sesac-infra:jib`를 실행합니다. Dockerfile은 실행 JAR를 이미지에 넣고, Jib는 의존성과 앱 클래스를 별도 레이어로 쌓습니다.

### 3. Compose로 로컬에서 앱과 DB 실행

[compose.yml](compose.yml)에 앱, DB, 네트워크 연결, DB 볼륨을 정의했습니다. 2에서 만든 컨테이너를 정리한 뒤 Compose가 두 서비스를 시작하게 합니다. Compose는 별도 DB 볼륨을 만들므로 1의 메시지는 `sesac-day2-db` 볼륨에 보관됩니다.

~~~bash
docker rm -f sesac-app sesac-db
docker network rm sesac-day2

compose=(docker compose -p sesac-day2 --env-file labs/02-docker/.env -f labs/02-docker/compose.yml)
"${compose[@]}" up -d --build --wait
"${compose[@]}" ps
~~~

[로컬 앱](http://localhost:8080)에서 새 메시지 한 건을 저장합니다. 다음 명령으로 두 컨테이너를 다시 띄운 뒤 앱에서 그 메시지를 확인합니다.

~~~bash
"${compose[@]}" down
"${compose[@]}" up -d --wait
~~~

3에서 실습을 마친다면 [실습 종료 절차](#실습-종료--내가-만든-리소스-정리하기)에서 로컬 리소스를 정리합니다.

### 4A. Dockerfile로 EC2 자동배포

**Actions**가 테스트와 Dockerfile 빌드를 실행하고, 이미지를 **GHCR**(GitHub의 컨테이너 이미지 저장소)에 게시합니다. **SSM Run Command**가 EC2에서 그 이미지를 받아 앱 컨테이너를 교체합니다. EC2의 PostgreSQL은 한 번 수동으로 띄우고, 이후 앱 배포에서도 같은 DB 볼륨을 씁니다.

1. [EC2와 배포 연결 준비](ec2.md)를 따릅니다. Day 1 리소스를 정리했다면 콘솔에서 Day 2 EC2를 새로 만듭니다. EC2에 PostgreSQL을 띄우고 Dockerfile 이미지를 처음 게시해 패키지를 공개한 뒤 Run Command를 연결합니다.
2. 연결 안내의 마지막 **Actions → 02 · Docker lab CI/CD → Run workflow → main** 실행에서 `publish`와 `deploy`가 둘 다 성공하면 브라우저에서 `http://<내 EC2 공인 IPv4>:8080`을 엽니다. `/version`에는 Actions가 빌드한 커밋 SHA가 표시됩니다.
3. EC2 앱 화면에서 메시지 한 건을 저장합니다. [DemoController.java](../../backend/src/main/java/kr/ssac/infra/DemoController.java)의 인사말을 바꿔 내 포크의 `main`에 반영합니다. Actions 배포가 성공하면 EC2 화면을 새로고침해 **새 인사말과 방금 저장한 메시지**를 확인합니다.

### 4B. Jib로 EC2 자동배포

4A에서 준비한 EC2, DB 볼륨, 배포 연결을 그대로 사용합니다. 처음 시작한다면 [4A](#4a-dockerfile로-ec2-자동배포)를 먼저 진행해 EC2에 비교용 메시지를 저장합니다.

1. 내 포크의 **Settings → Secrets and variables → Actions → Variables**에 `DAY2_BUILDER=jib`를 추가합니다.
2. 인사말을 한 번 더 바꿔 내 `main`에 반영합니다. 코드 변경 없이 같은 커밋으로 비교하려면 **Run workflow → main**을 실행합니다. Actions의 `Publish the tested image to GHCR` 로그에 `using jib`가 나오고 `deploy`가 성공하는지 확인합니다.
3. EC2 화면에서 인사말과 4A에서 저장한 메시지를 다시 확인합니다. EC2의 앱을 교체하는 과정은 4A와 같고, GHCR에 올릴 이미지를 만드는 도구가 Jib로 바뀝니다.

배포가 실패하면 [EC2 문제 해결](ec2.md#문제-해결)을 참고합니다. PR에서는 [검증 워크플로](../../.github/workflows/verify-docker-lab.yml)가 Dockerfile·Jib와 PostgreSQL 데이터 보존을 확인합니다.

### 실습 종료 · 내가 만든 리소스 정리하기

1. **GitHub**에서 `DAY2_DEPLOY_ENABLED`를 삭제해 자동배포를 끕니다. **Actions**에서 진행 중인 실행이 끝난 것을 확인한 뒤 `DAY2_BUILDER`와 `DAY2_SSM_DOC`를 등록했다면 삭제합니다.
2. **로컬 Docker**에서 진행한 단계에 맞춰 정리합니다. 로그를 보고 있다면 먼저 **Ctrl+C**를 누릅니다.

   - **3을 진행했다면** 저장소 루트에서 `docker compose -p sesac-day2 --env-file labs/02-docker/.env -f labs/02-docker/compose.yml down`을 실행합니다. Compose DB의 메시지까지 지우려면 `down -v`를 사용합니다.
   - **1 또는 2에서 멈췄다면** `docker ps -a`에서 남아 있는 `sesac-app`, `sesac-db` 컨테이너를 확인해 `docker rm -f <컨테이너 이름>`으로 삭제한 뒤, `docker network rm sesac-day2`를 실행합니다.
   - **1의 DB 데이터까지 지우려면** `docker volume rm sesac-day2-db`를 실행합니다. 3에서 만든 Compose 볼륨과 별개입니다.

3. **4A·4B를 진행했다면** EC2와 AWS 배포 설정을 정리합니다.

   - **EC2를 계속 쓸 때** 내 인스턴스의 Session Manager 셸에서 `sudo docker stop sesac-day2-app sesac-day2-db`로 실행 중인 컨테이너를 멈춥니다. 다시 실습할 때는 `sudo docker start sesac-day2-db sesac-day2-app`을 실행합니다. EC2의 메시지까지 지우려면 앱·DB 컨테이너를 삭제한 뒤 `sudo docker volume rm sesac-day2-db`를 실행합니다.
   - **EC2 사용을 마칠 때** 직접 만든 인스턴스의 ID를 대조한 뒤 AWS 콘솔에서 종료합니다. 상태가 `Terminated`로 바뀌면 남은 실습용 EBS 볼륨과 보안 그룹도 확인합니다. 강사가 배정한 리소스는 강사 안내에 따라 반납합니다.
   - **SSM·IAM**에서 Day 2 Run Command 문서와 이 실습을 위해 추가한 인라인 정책을 삭제합니다. Day 2에서 새로 발급한 액세스 키와 실습 전용 사용자를 삭제하고, 직접 만든 EC2 역할은 연결된 다른 인스턴스가 없을 때 정리합니다. 배정받은 자격 증명은 강사 안내에 따릅니다.
   - **GitHub**에서 Day 2용 읽기 전용 배포 키를 등록했다면 삭제합니다. `day1-ec2` 환경의 실습 키와 `AWS_REGION`, `INSTANCE_ID`는 다른 실습에서 사용 중인지 확인한 뒤 정리합니다.
   - **GHCR**에서 내 포크 이름과 같은 패키지를 확인합니다. 다른 실습이나 배포에서 이미지를 사용하지 않으면 그 패키지를 삭제합니다.
