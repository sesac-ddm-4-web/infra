# 1회차 · 관리형 배포 관찰과 EC2 배포

이 수업에는 두 개의 실습이 있습니다. Vercel·Supabase 실습은 브라우저의 요청 경로를 관찰하고, EC2 실습은 같은 Spring API를 수동 실행했다가 커밋으로 자동 배포합니다.

## 1. Vercel·Supabase에서 요청 두 종류 보기

1. Supabase Dashboard의 프로젝트 **SQL Editor → New query**에서 [supabase.sql](supabase.sql)을 실행합니다. 모든 방문자가 실습 메시지만 읽을 수 있게 공개 읽기 정책을 둡니다. 다른 테이블이나 실제 데이터를 사용하지 않습니다.
2. Supabase 프로젝트의 **Connect** 또는 **Settings → API Keys**에서 프로젝트 URL과 `sb_publishable_…` 키를 확인해 [frontend/config.js](../../frontend/config.js)에 넣습니다. 브라우저에 전달할 수 있는 공개 키를 사용합니다.
3. Vercel Dashboard의 **Add New → Project**에서 저장소를 Import합니다. **Root Directory**를 `frontend`로, **Framework Preset**을 **Other**로 설정합니다. Build Command는 Override를 켠 뒤 비워 두고 Output Directory는 `.`로 지정합니다. 페이지를 배포한 뒤 **Deployments**에서 배포 URL과 커밋을 확인합니다.
4. 배포 URL을 열고 브라우저의 **개발자 도구 → Network**에서 문서/JS의 URL과 버튼을 누른 뒤 보이는 `/rest/v1/infra_messages`의 URL을 비교합니다. 데이터 호출이 없는 첫 페이지도 정상적으로 렌더링됩니다.

로컬에서는 저장소 루트에서 `python3 -m http.server 8000 --directory frontend`를 켠 뒤 [http://localhost:8000](http://localhost:8000)을 엽니다. 프로젝트 값을 비워도 화면을 확인할 수 있습니다.

## 2. EC2에서 JAR 한 번 직접 실행하기

강사가 준비한 SSM 관리 인스턴스에서 진행합니다. AWS 콘솔 **EC2 → Instances → 조별 인스턴스 → Connect → Session Manager**로 연결합니다.

1. 내 PC에서 [README의 로컬 빌드](../../README.md#로컬에서-먼저-실행하기)를 따라 JAR를 만듭니다. 강사가 준 업로드 권한이 있다면 [강사 준비 안내](instructor.md#수동-배포용-첫-jar)대로 전달합니다. 아니면 강사가 제공한 S3 키를 사용합니다.
2. 인스턴스에서 아래 예시의 값 두 개를 교체해 실행합니다. 서비스가 이미 실행 중이면 동시에 포트 8080을 쓰지 않도록 먼저 강사와 확인합니다.

```bash
S3_BUCKET='팀별-실습-버킷'
RELEASE_SHA='강사에게-받은-전체-커밋-SHA'
aws s3 cp "s3://$S3_BUCKET/releases/$RELEASE_SHA/app.jar" /tmp/sesac-api-lab.jar
java -jar /tmp/sesac-api-lab.jar
```

3. 같은 인스턴스에 두 번째 세션을 열어 아래 응답을 비교합니다. 로컬로 전달받은 JAR의 경우 `/version`이 빌드 유형에 따라 달라질 수 있습니다. 확인을 끝내면 첫 터미널의 실행을 Ctrl+C로 멈춥니다.

```bash
curl -fsS http://127.0.0.1:8080/health
curl -fsS http://127.0.0.1:8080/version
```

## 3. PR에서 검증하고, main에서 자동 배포하기

1. [DemoController.java](../../backend/src/main/java/kr/ssac/infra/DemoController.java)의 인사말을 `Hello, SESAC! v1`에서 `Hello, SESAC! v2`로 바꾸고 PR을 엽니다. **Actions → 01 · Spring API CI / EC2 CD → build**에서 Java 테스트와 JAR 생성을 확인합니다.
2. 강사가 실습 환경을 준비하고 배포를 켠 뒤 승인된 PR을 팀 저장소의 `main`에 머지합니다. 배포 job은 OIDC로 임시 권한을 얻고, S3의 `releases/<커밋>/app.jar`에 저장한 다음 SSM으로 커밋 SHA를 전달합니다.
3. Actions 로그의 SSM CommandId를 AWS 콘솔 **Systems Manager → Run Command → Command history**에서 찾습니다. S3 오브젝트와 EC2의 `/version`을 확인하고, `/`가 새 인사말을 응답하는지 확인합니다.
4. **Actions → 01 · Spring API CI / EC2 CD → Run workflow → Branch: main**으로 들어갑니다. `rollback_sha`에 S3에 이미 있는 v1의 전체 SHA를 입력하고 다시 실행합니다. EC2의 `/`와 `/version`이 이전 응답으로 돌아왔는지 확인합니다.

서버 확인 명령:

```bash
systemctl status sesac-api --no-pager
sudo journalctl -u sesac-api -n 30 --no-pager
curl -fsS http://127.0.0.1:8080/
curl -fsS http://127.0.0.1:8080/version
```

| 관찰한 현상 | 먼저 볼 곳 |
|---|---|
| PR에서 build만 실행됨 | 정상. PR에는 배포 권한을 주지 않는다. |
| main에서 워크플로 자체가 실행되지 않음 | 백엔드나 배포 워크플로에 변경이 있었는지 확인 |
| main에서 deploy job만 건너뛰어짐 | 저장소 변수 `EC2_DEPLOY_ENABLED`, build 결과, 실행 브랜치 |
| AWS 인증에 실패함 | GitHub environment와 AWS 역할의 OIDC 신뢰 조건 |
| S3 업로드 후 SSM 오류 | CommandId 상세 출력, 인스턴스 역할, 앱 로그 |
| EC2 안에서는 200, 밖에서는 실패 | 접속 경로·포트·보안 그룹. 이 실습에서 외부 공개는 선택 |
