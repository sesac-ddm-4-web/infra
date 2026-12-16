# 2회차 · PostgreSQL과 Spring을 컨테이너로 실행하기

수강생 PC에서 1회차와 같은 앱과 스키마를 사용합니다. **이미지**는 실행에 필요한 파일을 묶은 것이고, **컨테이너**는 그 이미지로 만든 실행 환경입니다. **볼륨**은 컨테이너를 교체해도 데이터를 보관하는 저장 공간입니다.

| 단계 | 실습 | 다음으로 넘어가는 기준 |
|---|---|---|
| [1](#1-postgresql을-컨테이너로-실행) | PostgreSQL 컨테이너와 볼륨 | 컨테이너를 교체해도 DB에 넣은 메시지가 남음 |
| [2](#2-dockerfile로-빌드하고-자동배포-연결) | Dockerfile → GHCR → 로컬 자동배포 | main 변경 후 8080의 인사말이 바뀌고 1의 메시지가 남음 |
| [3](#3-jib로-같은-spring-이미지-빌드) | Jib로 같은 앱 빌드·실행 | 같은 배포 경로에서 Jib 이미지와 DB 메시지 확인 |
| [4](#4-compose로-db와-앱-실행) | Compose로 앱과 DB를 함께 실행 | 새 버전으로 자동 갱신한 뒤에도 Compose DB 메시지가 남음 |

### 시작 전

강사가 안내한 2회차 코드와 워크플로를 내 실습 저장소의 `main`으로 가져옵니다. 로컬에 복제해 **저장소 루트**에서 시작합니다. Docker Desktop 또는 Docker Engine과 Compose v2가 필요합니다. 명령은 **로컬 Bash 터미널**에서 실행합니다. Windows에서는 Docker Desktop을 연결한 WSL의 Bash를 사용합니다.

~~~bash
docker info
docker compose version
~~~

Docker 서버 정보와 Compose 버전이 나오는지 확인합니다. [환경 변수 예제](lab.env.example)를 아래 명령으로 복사합니다. 이미 `.env`가 있으면 기존 값을 사용합니다.

~~~bash
if [ ! -f labs/02-docker/.env ]; then
  cp labs/02-docker/lab.env.example labs/02-docker/.env
fi
~~~

처음 만들었다면 `labs/02-docker/.env`에 `POSTGRES_PASSWORD`(DB 관리자)와 `DB_PASSWORD`(앱 계정)의 실습용 비밀번호를 각각 넣습니다. 영문·숫자로 입력합니다. Docker 명령이 이 파일을 읽으며, Git과 이미지 빌드에서는 제외됩니다.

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

### 2. Dockerfile로 빌드하고 자동배포 연결

[Dockerfile](Dockerfile)은 테스트와 JAR 빌드를 실행하고, 최종 이미지에 Java 런타임과 JAR를 넣습니다. [게시 워크플로](../../.github/workflows/publish-docker-lab.yml)는 내 `main`에 앱 변경이 들어오면 이미지를 만들어 **GHCR**(GitHub의 컨테이너 이미지 저장소)에 올립니다.

Actions는 GitHub가 실행마다 발급하는 `GITHUB_TOKEN`으로 이미지를 게시합니다. 학생은 아래의 배포 변수만 등록하고, PC에서는 공개 이미지를 로그인 없이 받습니다.

1. 내 실습 저장소의 **Settings → Secrets and variables → Actions → Variables**에 `DAY2_DEPLOY_ENABLED=true`를 추가합니다. **Actions → 02 · Publish Docker lab image → Run workflow → main**으로 첫 이미지를 올립니다.
2. GitHub 프로필의 **Packages → 내 이미지 → Package settings → Change visibility**에서 공개 수업용 패키지를 **Public**으로 설정합니다. 비밀번호는 로컬 `.env`에만 저장됩니다. 이 실습은 공개해도 되는 코드로 진행합니다.
3. **로컬 PC · 저장소 루트**의 별도 터미널에서 `owner/repo`를 내 저장소 소문자 주소로 바꾸고 실행합니다. Docker Desktop을 쓰는 Apple Silicon에서는 Linux x86_64 이미지 실행이 가능해야 합니다.

~~~bash
APP_IMAGE=ghcr.io/owner/repo:day2
bash labs/02-docker/watch-release.sh "$APP_IMAGE" app
~~~

[앱 실행 설정](compose.app.yml)은 1에서 만든 `sesac-db`에 연결합니다. [갱신 스크립트](watch-release.sh)는 15초마다 이미지를 확인해 새 이미지일 때 앱을 교체합니다. `app recreated`가 나오면 [8080](http://localhost:8080)에서 **실습 메시지 불러오기**로 1의 메시지를 확인합니다.

**GitHub 웹**에서 [DemoController.java](../../backend/src/main/java/kr/ssac/infra/DemoController.java)의 인사말을 `Hello, SESAC! Docker v2`로 바꿔 내 `main`에 반영합니다. Actions에 게시 성공이 나오고, 로컬 브라우저를 새로고침했을 때 새 인사말과 기존 메시지가 보이면 자동배포가 연결된 것입니다.

### 3. Jib로 같은 Spring 이미지 빌드

**Jib**는 Java 앱을 이미지로 만드는 Gradle 플러그인입니다. [build.gradle](../../backend/build.gradle)의 설정을 사용해 Actions가 `jib`로 레지스트리에 게시합니다.

1. **GitHub**의 같은 변수 화면에 `DAY2_BUILDER=jib`를 추가합니다.
2. **Actions → 02 · Publish Docker lab image → Run workflow → main**을 한 번 실행해 같은 커밋의 Jib 이미지를 만듭니다. 그 뒤 `main`의 변경도 Jib로 빌드됩니다.
3. 로컬 갱신 터미널의 `app recreated`를 확인합니다. [8080](http://localhost:8080)에서 같은 인사말과 DB 메시지가 보여야 합니다. Dockerfile과 Jib의 레이어를 비교할 때는 **다른 로컬 터미널**에서 아래를 실행합니다.

~~~bash
REPO=ghcr.io/owner/repo
docker pull --platform linux/amd64 "$REPO:dockerfile"
docker pull --platform linux/amd64 "$REPO:jib"
docker history "$REPO:dockerfile"
docker history "$REPO:jib"
~~~

Dockerfile 최종 이미지에는 실행 JAR 파일을 넣고, Jib는 의존성·클래스·리소스를 별도 레이어로 쌓습니다. 두 이미지는 같은 앱과 DB에 연결해 비교합니다.

### 4. Compose로 DB와 앱 실행

2·3에서는 앱 실행에만 Compose를 썼습니다. 이제 [compose.yml](compose.yml)의 `db`와 `app`을 같은 프로젝트로 실행합니다. 새 Compose DB 볼륨을 사용하므로 1~3에서 저장한 데이터는 그때 쓴 볼륨에 남습니다.

**갱신 터미널**에서 **Ctrl+C**를 누르고 아래를 실행합니다. 2에서 설정한 `APP_IMAGE`를 그대로 사용합니다.

~~~bash
export APP_IMAGE
docker compose -p sesac-day2 --env-file labs/02-docker/.env -f labs/02-docker/compose.app.yml down
docker rm -f sesac-db
bash labs/02-docker/watch-release.sh "$APP_IMAGE" compose
~~~

1. DB와 앱이 준비되면 **브라우저**에서 [8080](http://localhost:8080)을 열고 **실습 메시지 불러오기**를 눌러 메시지를 한 건 저장합니다.
2. 교체 중 응답도 보려면 인사말을 바꾸기 전에 **별도 로컬 터미널**에서 다음 조회를 시작합니다.

   ~~~bash
   while true; do
     curl -fsS --max-time 2 http://localhost:8080/health || printf '요청 실패'
     printf '\n'
     sleep 1
   done
   ~~~

3. **GitHub 웹**에서 인사말을 바꿔 `main`에 한 번 반영합니다. `app recreated`가 나오면 **새 인사말과 방금 저장한 메시지**를 확인합니다. 연속 조회를 켰다면 **Ctrl+C**로 끝냅니다. 조회 간격보다 중단이 짧으면 실패가 보이지 않을 수 있습니다.

### 종료 · 컨테이너와 네트워크 정리

**GitHub**의 Actions Variables에서 `DAY2_DEPLOY_ENABLED`와 등록했다면 `DAY2_BUILDER`를 삭제하고, 실행 중인 게시 작업이 끝났는지 확인합니다. **갱신 터미널**에서 **Ctrl+C**를 누르고 아래에서 단계에 맞는 설정을 사용합니다.

~~~bash
export APP_IMAGE
# 4단계까지 했다면
docker compose -p sesac-day2 --env-file labs/02-docker/.env -f labs/02-docker/compose.yml down
# 2·3단계에서 끝냈다면 위 명령 대신 이 구성을 내립니다.
# docker compose -p sesac-day2 --env-file labs/02-docker/.env -f labs/02-docker/compose.app.yml down
~~~

`sesac-db`가 남아 있는 경우 `docker rm -f sesac-db`로 정리하고 `docker network rm sesac-day2`를 실행합니다. 데이터를 지울 때만 Compose의 `down -v`와 1의 `docker volume rm sesac-day2-db`를 사용합니다.

| 막힌 곳 | 확인 |
|---|---|
| 게시가 건너뛰어짐 | 내 저장소 `main`, `DAY2_DEPLOY_ENABLED`, Actions 활성화 |
| 로컬에서 이미지를 받지 못함 | 배포 주소의 소문자 owner/repo, GHCR 패키지 공개 상태 |
| 앱이 DB에 연결되지 않음 | 2·3의 `docker logs sesac-db` 또는 4의 Compose DB 로그. 기존 볼륨을 쓸 때는 처음 넣은 비밀번호를 유지합니다. |

PR에서는 [검증 워크플로](../../.github/workflows/verify-docker-lab.yml)가 [smoke.sh](smoke.sh)로 두 이미지와 데이터 보존을 확인합니다.
