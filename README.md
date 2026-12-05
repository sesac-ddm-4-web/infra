# 새싹 4기 · 인프라 실전

같은 Spring Boot API를 세 번의 수업에서 재사용합니다. 1회차에는 JAR를 EC2에 배포하고, 이후에는 이 앱을 컨테이너에 담아 실행 환경과 배포 방식이 어떻게 달라지는지 비교합니다. 관리형 배포 관찰용 페이지는 별도로 둡니다.

| 회차 | 실습 | 디렉터리 |
|---|---|---|
| 1회차 | Vercel·Supabase 관찰 → EC2 수동 배포 → CI/CD·롤백 | [실습 안내](labs/01-ec2/README.md) |
| 2회차 | 같은 API를 Docker 이미지로 빌드하고 실행 | `labs/02-docker/` 예정 |
| 3회차 | 같은 이미지로 ECS 배포 및 CI/CD · IaC, Compose, Kubernetes 확장 | `labs/03-ecs/` 예정 |

| 경로 | 내용 |
|---|---|
| [frontend/](frontend/) | Vercel용 정적 HTML·JS. 버튼으로 Supabase Data API 호출 |
| [backend/](backend/) | Java 21 + Spring Boot API. `/` 메시지, `/health` 기동 확인, `/version` 커밋 확인 |
| [deploy-ec2.yml](.github/workflows/deploy-ec2.yml) | PR은 CI. 배포를 켜면 main의 백엔드 변경을 S3 → SSM → EC2로 전달 |

### 로컬에서 먼저 실행하기

JDK 21에서 아래 명령을 실행합니다. Windows PowerShell에서는 `./gradlew` 대신 `.\gradlew.bat`를 사용합니다.

```bash
cd backend
./gradlew test bootJar
java -jar build/libs/app.jar
```

다른 터미널에서:

```bash
curl -fsS http://localhost:8080/
curl -fsS http://localhost:8080/health
curl -fsS http://localhost:8080/version
```

로컬 빌드의 `/version`은 기본값 `local`을, Actions의 JAR는 빌드 당시 전체 커밋 SHA를 반환합니다.
