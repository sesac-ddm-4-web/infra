# 새싹 4기 · 인프라 실전

같은 화면과 Spring Boot API를 가지고 **무엇을 빌드하고, 어디에 전달하고, 누가 실행하는지** 비교합니다.

| 회차 | 실습 |
|---|---|
| 1회차 | [Vercel·Supabase 관찰 → EC2 수동 배포 → PostgreSQL → CI/CD](labs/01-ec2/README.md) |
| 2회차 | [PostgreSQL 컨테이너 → Dockerfile → Jib → Docker Compose](labs/02-docker/README.md) |
| 3회차 | [ECS on EC2 → PostgreSQL EC2와 RDS 비교 → Fargate → Terraform](labs/03-ecs/README.md) |

- [frontend/](frontend/): 정적 HTML·JS. Vercel에서는 Supabase를 호출하고, Spring JAR 안에서는 같은 서버의 API를 호출합니다.
- [backend/](backend/): Java 21 + Spring Boot. Gradle이 화면을 JAR에 포함합니다. `/` 화면, `/api/hello` 인사말, `/health` 상태, `/version` 커밋, PostgreSQL 프로필의 `/api/messages`.
- [labs/01-ec2/](labs/01-ec2/): 학생 실습, [강사 설정](labs/01-ec2/instructor.md), PostgreSQL 스키마, AWS 배포 파일.

### 로컬에서 먼저 실행하기

```bash
cd backend
./gradlew test bootJar
java -jar build/libs/app.jar
```

[http://localhost:8080](http://localhost:8080)에서 화면을 엽니다. Windows PowerShell에서는 `./gradlew` 대신 `.\gradlew.bat`를 씁니다. 로컬의 `/version`은 기본적으로 `local`이고, 실습 배포 JAR에는 전체 커밋 SHA가 들어갑니다. PostgreSQL 없이도 화면과 버전은 보입니다.

다음 회차에서 Docker로 빌드할 때는 같은 JAR에 `frontend/`가 필요하므로 Docker 빌드 컨텍스트를 저장소 루트로 잡습니다.
