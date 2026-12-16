# 2회차 · PostgreSQL과 Spring을 컨테이너로 실행하기

1회차에서 EC2에 직접 설치했던 PostgreSQL과 Spring API를 이번에는 각각 컨테이너로 실행합니다. 기능과 DB 스키마는 같습니다. **이미지, 실행 중인 컨테이너, 데이터가 남는 볼륨**을 구분하고, 같은 서비스를 만드는 두 빌드 방식과 Compose가 맡는 일을 비교합니다.

| 순서 | 실습 | 확인할 것 |
|---|---|---|
| 1 | 공식 PostgreSQL 이미지 실행 | DB 컨테이너와 데이터를 보관하는 볼륨은 별개다. |
| 2 | Dockerfile로 Spring 이미지 빌드 | JDK로 빌드하고, 최종 이미지에는 JRE와 실행 JAR를 넣는다. |
| 3 | Jib로 같은 Spring 이미지 빌드 | Dockerfile 없이 같은 앱을 이미지로 만들고 레이어를 비교한다. |
| 4 | Compose로 DB와 서버를 함께 실행 | 포트, 볼륨, 연결 주소, 시작 조건을 한 파일에 정리한다. |

### 시작 전

Docker Engine(또는 Docker Desktop), Docker Compose v2, **JDK 21**이 필요합니다. Dockerfile 빌드만 할 때는 JDK를 빌드 컨테이너가 제공하지만, 3단계에서는 로컬 Gradle을 실행합니다. 명령은 저장소 루트에서 Bash 계열 셸로 실행합니다. Windows에서는 Docker Desktop을 연결한 WSL Bash를 권장합니다.

~~~bash
docker info
docker compose version
cp labs/02-docker/lab.env.example labs/02-docker/.env
~~~

복사한 .env의 두 값에는 **서로 다른 실습용 비밀번호**를 넣습니다. Bash에서 그대로 불러올 수 있도록 이 실습에서는 공백·셸 특수문자 없이 영문·숫자 기준으로 만들면 편합니다. 예: 각 값에 대해 openssl rand -hex 16 실행. .env는 Git과 Docker 빌드 컨텍스트에서 제외됩니다. 아래 명령을 실행할 현재 셸에 변수를 한 번 불러옵니다.

~~~bash
set -a
source labs/02-docker/.env
set +a
~~~

### 1. PostgreSQL을 컨테이너로 실행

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

로그에서 초기화가 끝나고 DB가 연결을 받기 시작하면 Ctrl+C로 **로그 보기만** 끝냅니다. DB 포트는 호스트에 공개하지 않습니다.

~~~bash
docker exec sesac-db pg_isready -h 127.0.0.1
docker exec sesac-db sh -c \
  'PGPASSWORD="$DB_PASSWORD" psql -h 127.0.0.1 -U sesac_app -d sesac_lab -c "SELECT * FROM public.infra_messages;"'

docker exec sesac-db psql -U postgres -d sesac_lab \
  -c "INSERT INTO public.infra_messages (body) VALUES ('2회차 DB에 저장한 메시지');"
docker rm -f sesac-db
start_db
~~~

새 컨테이너가 준비된 뒤 같은 SELECT를 실행합니다. 행은 컨테이너에 남은 것이 아니라 다시 연결한 볼륨에 있습니다. 공식 이미지의 초기화 스크립트는 **빈 DB 볼륨에서만** 실행되므로, 기존 볼륨을 그대로 쓸 때 .env 값만 바꿔도 DB 비밀번호가 바뀌지는 않습니다. 스크립트는 관리자 postgres로 초기화하고, 앱은 SELECT·INSERT 권한이 있는 sesac_app을 씁니다. [공식 PostgreSQL 이미지](https://hub.docker.com/_/postgres)

### 2. Dockerfile로 Spring 서버 이미지 만들기

~~~bash
SHA=$(git rev-parse HEAD)
docker build -f labs/02-docker/Dockerfile \
  --build-arg APP_REVISION="$SHA" -t sesac-infra:dockerfile .

start_app() {
  docker run -d --name "$1" --network sesac-day2 \
    -p "127.0.0.1:$3:8080" \
    -e SPRING_PROFILES_ACTIVE=postgres \
    -e 'DB_URL=jdbc:postgresql://sesac-db:5432/sesac_lab?connectTimeout=3&socketTimeout=5' \
    -e DB_USER=sesac_app -e DB_PASSWORD \
    "$2"
}
start_app sesac-api-dockerfile sesac-infra:dockerfile 8080
~~~

[Dockerfile](Dockerfile)은 첫 단계에서 테스트와 Boot JAR 빌드를 수행하고, 런타임 이미지에는 JRE와 JAR만 넣습니다. 마지막 인자 .은 빌드 컨텍스트입니다. Spring이 frontend/의 HTML·JS도 서비스하므로 **저장소 루트**를 넘깁니다.

~~~bash
curl -fsS http://localhost:8080/health
curl -fsS http://localhost:8080/version
curl -fsS http://localhost:8080/api/messages
~~~

[http://localhost:8080](http://localhost:8080)에서 1단계 메시지를 확인하고 새 메시지를 저장합니다. 컨테이너 안에서 localhost는 **앱 컨테이너 자신**입니다. 같은 Docker 네트워크의 다른 컨테이너인 sesac-db를 DB 주소로 사용합니다. EC2 위에서 실습한다면 포트 포워딩으로 접근합니다.

### 3. Jib로 같은 서버 이미지 만들기

~~~bash
(cd backend && ./gradlew --no-daemon "-PappRevision=$SHA" test jibDockerBuild)
start_app sesac-api-jib sesac-infra:jib 8081

curl -fsS http://localhost:8081/health
curl -fsS http://localhost:8081/version
curl -fsS http://localhost:8081/api/messages
docker history sesac-infra:dockerfile
docker history sesac-infra:jib
~~~

[Jib 설정](../../backend/build.gradle)은 같은 Java 코드, 프런트 파일, JDBC 드라이버를 이미지에 넣습니다. Dockerfile 실행 이미지에는 실행 JAR 하나가 있고, Jib는 기본 모드에서 의존성·클래스·리소스를 나눠 레이어로 올립니다. 의존성이 그대로라면 앱 코드만 바꿔 빌드할 때 의존성 레이어를 재사용할 수 있습니다.

두 앱이 같은 SHA와 메시지를 돌려주는지 확인합니다. 이 실습의 jibDockerBuild는 **로컬 Docker**에 이미지를 넣습니다. 레지스트리에 직접 보낼 때 쓰는 jib 명령과 구분합니다. 기본 아키텍처는 Gradle을 실행하는 JDK에 맞춥니다. Apple Silicon에서 ARM용 이미지를 명시하려면 -PjibArch=arm64, x86용은 -PjibArch=amd64를 사용합니다. [Jib Gradle 가이드](https://github.com/GoogleContainerTools/jib/tree/master/jib-gradle-plugin)

### 4. Compose로 DB와 서버를 함께 실행

앞에서 직접 띄운 컨테이너들을 멈춥니다. 1단계 볼륨은 지우지 않습니다.

~~~bash
docker rm -f sesac-api-dockerfile sesac-api-jib sesac-db

lab() {
  docker compose --env-file labs/02-docker/.env -f labs/02-docker/compose.yml "$@"
}
APP_REVISION="$SHA" lab up -d --build
lab ps
lab logs app
curl -fsS http://localhost:8080/health
~~~

[compose.yml](compose.yml)이 PostgreSQL의 컨테이너, 볼륨, 네트워크와 Spring의 환경 변수, 포트를 함께 관리합니다. 새 Compose 볼륨을 사용하므로 1~3단계 메시지가 자동으로 옮겨지지는 않습니다. 앱은 Docker의 서비스 이름 db를 통해 **db:5432**로 연결하고, DB가 실제로 테이블을 조회할 수 있을 때 앱을 시작합니다.

1. 브라우저에서 메시지를 새로 저장합니다.
2. lab down 후 APP_REVISION="$SHA" lab up -d --no-build를 실행하고, 서비스가 준비되면 같은 메시지가 남았는지 확인합니다.
3. 선택: **APP_IMAGE=sesac-infra:jib lab up -d --no-build --force-recreate app**으로 앱 이미지만 Jib 결과로 바꿉니다. 기존 DB 볼륨의 메시지와 /version이 그대로인지 확인합니다.

### 관찰 · 컨테이너를 교체할 때 요청은 어디로 갈까?

**로컬 PC의 터미널 A**에서 아래 명령으로 앱 응답을 관찰합니다. Compose와 `lab` 함수를 실행한 **터미널 B**에서 `lab up -d --no-build --force-recreate app`을 실행합니다. DB는 계속 실행하고 앱 컨테이너만 교체합니다.

~~~bash
for attempt in {1..60}; do
  date '+%H:%M:%S'
  curl -fsS --connect-timeout 1 --max-time 2 http://localhost:8080/health \
    || printf '요청 실패\n'
  printf '\n'
  sleep 1
done
~~~

교체 중의 요청 실패와 새 앱이 준비된 뒤의 UP을 구분하고, 브라우저에서 같은 메시지가 남았는지 확인합니다. 중단이 관찰 간격보다 짧으면 실패를 포착하지 못할 수 있습니다. 이번 구성의 호스트 포트 8080은 앱 컨테이너 한 개에 연결되어 있습니다. 무중단 배포에서는 기존 앱을 유지한 채 새 앱을 준비하고, **로드 밸런서**(요청을 여러 실행 대상으로 분산하는 장치)가 정상 응답하는 앱으로 요청을 넘깁니다. 이 요청 전환은 3회차의 ECS와 ALB 실습으로 이어집니다. 관찰을 먼저 끝내려면 **Ctrl+C**를 누릅니다.

### 종료 · 컨테이너와 네트워크 정리

수업이 끝나면 lab down으로 컨테이너와 네트워크를 정리합니다. 실습 데이터까지 의도적으로 지울 때만 lab down -v(Compose 볼륨)와 docker volume rm sesac-day2-db(수동 실습 볼륨)를 사용합니다. 수동 실습 네트워크는 docker network rm sesac-day2로 정리합니다.

| 현상 | 먼저 확인할 곳 |
|---|---|
| 컨테이너는 떴는데 API가 503 | DB 컨테이너의 로그, 앱 계정 권한, DB 주소. 앱에서 localhost로 DB를 찾고 있지 않은지 확인 |
| 주소에서 앱을 열 수 없음 | 호스트 포트 매핑과 실제 포트. Dockerfile의 EXPOSE만으로 호스트에 공개되지는 않음 |
| 새 컨테이너에서 기존 메시지가 사라짐 | 같은 볼륨인지, 수동 실행과 Compose가 별도 볼륨을 쓰는지 확인 |
| 환경 파일을 바꿨는데 인증이 실패 | 유지한 DB 볼륨의 기존 계정 비밀번호는 자동으로 바뀌지 않음 |

리뷰 PR의 GitHub Actions는 실제로 두 이미지와 PostgreSQL을 띄워, 앱 교체와 Compose 재생성 후에도 메시지가 남는지 확인합니다. [검증 스크립트](smoke.sh)
