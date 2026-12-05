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

1. Supabase Dashboard → **SQL Editor**에서 [supabase.sql](supabase.sql)을 실행합니다. 공개해도 되는 실습 데이터만 넣습니다.
2. **Connect** 또는 **Settings → API Keys**에서 프로젝트 URL과 `sb_publishable_…` 공개 키를 가져와 [frontend/config.js](../../frontend/config.js)에 넣습니다.
3. Vercel → **Add New → Project**에서 저장소를 가져옵니다. Root Directory는 `frontend`, Framework Preset은 **Other**, Build Command는 Override를 켜고 비우며 Output Directory는 `.`로 설정합니다.
4. 배포 주소에 접속해 **Network**를 열고 버튼을 누릅니다. 문서·JS는 Vercel, `/rest/v1/infra_messages`는 Supabase가 응답합니다.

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
