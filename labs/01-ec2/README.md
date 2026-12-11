# 1회차 · 관리형 배포 관찰과 EC2 배포

| 순서 | 실행할 일 | 확인할 점 |
|---|---|---|
| 도입 | Vercel 페이지에서 Supabase 메시지 조회 | 정적 파일과 데이터를 서로 다른 곳에서 받는다. |
| 0A | EC2로 JAR를 직접 보내고 `java -jar` 실행 | Spring이 같은 HTML·JS와 API를 제공한다. |
| 0B | 같은 EC2의 PostgreSQL에 Spring 연결 | 앱을 다시 시작해도 메시지가 남는다. |
| 1 | Actions → SSH → EC2에서 코드 가져와 빌드 | 배포는 자동화됐지만 빌드는 EC2가 한다. |
| 2A | Actions에서 JAR 빌드 → SCP → SSH 재시작 | EC2에 완성된 JAR가 도착한다. |
| 2B | 같은 JAR를 S3에 저장 → SSH로 지시 → EC2가 S3에서 내려받음 | 배포할 파일과 배포 명령이 별도의 경로를 쓴다. |
| 3 | S3는 그대로 → SSM으로 지시 → EC2 재시작 | 같은 배포 작업을 SSH 없이 시키고 이전 버전으로 돌아갈 수 있다. |

### 도입 · 브라우저가 데이터를 읽는 곳

이 단계는 GitHub·Supabase·Vercel의 **웹 화면**에서 진행합니다. 학생이 Vercel CLI를 설치하거나 빌드 명령을 직접 실행할 필요는 없습니다.

1. **Supabase Dashboard** → **SQL Editor**에서 [supabase.sql](supabase.sql)을 실행합니다. 공개해도 되는 예시 데이터만 쓰고, **RLS(Row Level Security: 어떤 행을 읽거나 쓸 수 있는지를 제어하는 정책)**로 비로그인 사용자의 읽기만 허용합니다. **Connect**에서 Project URL과 `sb_publishable_`로 시작하는 Publishable key를 확인합니다. 공개 키는 **Settings → API Keys**에서도 확인할 수 있습니다.
2. **Vercel Dashboard** → **Add New → Project**에서 공개 실습용 GitHub 저장소를 가져옵니다. Vercel Hobby는 GitHub 조직의 비공개 저장소를 배포할 수 없으므로, 수업에서는 강사가 안내한 공개 실습용 복제본을 사용합니다. 원본을 공개로 전환하지 않습니다. **Root Directory는 저장소 루트**, **Framework Preset은 Other**로 둡니다. 빌드 명령과 출력 폴더는 루트의 [`vercel.json`](../../vercel.json)이 지정합니다.
3. **Vercel의 프로젝트 생성 화면 → Environment Variables**에 아래 값을 입력하고 **Deploy**를 누릅니다. 기존 프로젝트라면 **Settings → Environment Variables**에서 **Production**에 저장하고, **Deployments**에서 Production 배포를 **Redeploy**합니다. 저장만으로 기존 배포에 반영되지는 않습니다.

   | 환경 변수 이름 | Vercel에 입력할 값 |
   |---|---|
   | `SUPABASE_URL` | Supabase의 Project URL (`https://…`, `/rest/v1`을 붙이지 않음) |
   | `SUPABASE_PUBLISHABLE_KEY` | Supabase의 Publishable key (`sb_publishable_…`) |

   `frontend/config.js`는 빈 값 그대로 둡니다. Vercel이 빌드할 때 두 값으로 `dist/config.js`를 생성합니다. **브라우저에 전달되는 공개 설정**이므로 Vercel에 입력해도 비밀이 되지 않습니다. `sb_secret_` 키, `service_role` 키, DB 비밀번호는 이 실습에 사용하지 않습니다.

4. **브라우저**에서 배포 주소를 열고 개발자 도구 **Network**에 들어갑니다. **실습 메시지 불러오기**를 누르면 Vercel의 Document·JS 응답과 Supabase의 `/rest/v1/infra_messages` 요청을 구분해 볼 수 있습니다. 데이터 요청이 **200**이고 공개 예시 메시지 **2건**이 보이면 성공입니다.
5. 빌드가 실패하면 Vercel 빌드 로그에서 환경 변수 이름과 형식을 확인합니다. 화면은 열리는데 데이터 요청이 없으면 최신 Production 배포가 맞는지 확인하고, 요청이 401·403이면 공개 키·테이블 권한·RLS를 점검합니다.

### 0A · 내가 직접 JAR 전달하고 실행하기

내 PC에서 저장소 루트로 이동해 JDK 21로 빌드합니다. 배포할 변경 사항은 먼저 커밋합니다.

```bash
SHA=$(git rev-parse HEAD)
mkdir -p backend/src/main/resources
printf '%s\n' "$SHA" > backend/src/main/resources/version.txt
(cd backend && ./gradlew --no-daemon test bootJar)
scp backend/build/libs/app.jar "sesac-deploy@TEAM_EC2_HOST:app-manual.jar"
```

강사가 안내한 SSH 또는 Session Manager로 EC2에 접속합니다. 파일을 직접 전송할 수 없다면 강사가 전달한 JAR를 씁니다.

```bash
java -jar /home/sesac-deploy/app-manual.jar
```

다른 세션에서 `curl -fsS http://127.0.0.1:8080/version`으로 커밋을 확인합니다. 강사가 안내한 포트 포워딩을 통해 브라우저에서 화면도 엽니다. 확인을 끝내면 실행 중인 Java를 Ctrl+C로 종료합니다.

### 0B · 같은 EC2의 PostgreSQL 연결하기

강사와 함께 [PostgreSQL 준비](instructor.md#0b-postgresql-준비)를 진행합니다. DB는 같은 EC2에 별도 서비스로 실행되고, Spring만 `127.0.0.1:5432`로 연결합니다.

같은 JAR를 이번에는 systemd 서비스로 수동 실행합니다. `SHA`에는 0A에서 빌드한 전체 커밋값을 넣습니다.

```bash
SHA='0A에서-확인한-전체-커밋-SHA'
sudo /usr/local/sbin/sesac-api-activate "$SHA" < /home/sesac-deploy/app-manual.jar
curl -fsS http://127.0.0.1:8080/health
```

화면에서 **실습 메시지 불러오기**를 누르고 메시지를 하나 저장합니다. 강사와 함께 `sudo systemctl restart sesac-api`한 뒤에도 같은 메시지가 남는지 확인합니다. 이제 브라우저는 Spring의 `/api/messages`를 호출합니다.

### 1~3 · Actions로 배포하기

강사가 저장소 변수 `EC2_DEPLOY_STAGE`를 현재 단계로 바꿉니다. 앞 단계가 실행 중이면 완료한 뒤 바꿉니다. **Actions → 해당 워크플로 → Run workflow → Branch: main**을 사용합니다.

1. **1 · SSH + EC2 빌드**: Actions 로그에서 EC2가 커밋을 가져와 Gradle로 빌드하는 부분을 찾습니다.
2. **2 · Actions 빌드 + SCP / S3 + SSH**: `transfer=both`로 실행합니다. build job이 만든 JAR 하나를 SCP로 한 번 보내고, 같은 파일을 S3에 올려 EC2가 한 번 더 내려받습니다. 브라우저의 커밋 SHA와 S3의 `releases/<sha>/app.jar` 키를 비교합니다.
3. **3 · CI + S3 / SSM EC2 배포**: 인사말을 v1→v2로 바꾸고 PR에서 테스트를 확인한 뒤 실습 저장소의 `main`에 머지합니다. SSM의 CommandId를 **Systems Manager → Run Command → Command history**에서 찾습니다. 같은 화면에서 v2 인사말과 커밋을 확인하고 새 메시지를 저장합니다.
4. **롤백**: 3단계의 **Run workflow**에서 `rollback_sha`에 2B에서 S3에 저장한 v1의 전체 SHA를 넣습니다. 화면의 인사말과 커밋은 v1으로 돌아가고, v2에서 저장한 메시지는 그대로 있어야 합니다. DB 스키마는 처음부터 끝까지 같습니다.

서버에서 상태를 볼 때:

```bash
systemctl status sesac-api --no-pager
sudo journalctl -u sesac-api -n 30 --no-pager
curl -fsS http://127.0.0.1:8080/version
curl -fsS http://127.0.0.1:8080/api/messages
```

2단계에서 같은 S3 키를 다시 사용하면 파일을 덮어쓰지 않습니다. 3단계에서 SSM에 명령이 접수됐더라도, `/health`와 `/version`이 통과해야 배포가 성공합니다.
