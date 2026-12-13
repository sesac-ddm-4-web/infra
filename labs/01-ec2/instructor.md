# 강사 안내 · 1회차 개인 AWS 실습

학생은 AWS 콘솔에서 각자 만든 EC2를 0A부터 v1 롤백까지 사용합니다. CloudShell은 수동 빌드, Session Manager는 EC2 운영, GitHub 웹은 자동 배포에 사용합니다. 수업 중 비교하는 데이터는 0B에서 연결한 개인 PostgreSQL에 계속 남습니다.

| 구간 | 시간 |
|---|---:|
| Vercel·Supabase에서 화면과 데이터 출처 확인 | 20분 |
| EC2·S3 생성, CloudShell 빌드와 수동 실행 | 50분 |
| PostgreSQL 연결·앱 재시작 | 35분 |
| GitHub–AWS 연결, SSH 빌드·SCP/S3 비교 | 65분 |
| Run Command·PR 배포·롤백 | 45분 |
| 리소스 정리·지연 여유 | 25분 |

### 수업 전에 확인할 것

- 실습 계정과 리전, 인터넷 게이트웨이 경로가 있는 공개 서브넷, 허용 EC2 유형과 루트 디스크 크기를 공지합니다. 같은 교실 네트워크에서 공인 IPv4의 8080으로 연결할 수 있는지, CloudShell에서 JDK 21 설치와 Gradle 빌드가 가능한지 확인합니다. Amazon Linux 2023의 x86_64 AMI를 사용하며, EC2에서 앱·PostgreSQL이 뜬 채 Gradle 테스트를 돌릴 수 있는 유형을 선정합니다.
- 학생 역할로 EC2·보안 그룹·볼륨 조회와 실습 인스턴스 생성·종료, CloudShell, Session Manager 콘솔 연결, 비공개 S3 생성·조회·파일 업로드·정리, Systems Manager 명령 문서 생성·이력 조회·정리가 되는지 확인합니다. 학생이 사용할 Session Manager 기본 셸에서 실습용 `sudo`가 가능한지도 확인합니다.
- 학생이 IAM을 구성할 수 있는 계정에서는 EC2·GitHub 실습 역할 생성과 해당 EC2 역할의 `iam:PassRole`(인스턴스에 역할을 넘기는 권한)이 필요합니다. IAM 제한 계정은 학생별 EC2·GitHub 역할을 미리 배정합니다. GitHub 역할은 내 저장소 환경과 해당 인스턴스·버킷·문서의 ARN으로 제한합니다. 인스턴스 ID가 필요한 경우 EC2 생성 직후 담당자가 해당 ARN을 연결할 수 있도록 준비합니다. GitHub OIDC 공급자는 계정당 한 번만 준비합니다. 이전 수업용 역할을 재사용할 때 [EC2 읽기 정책](iam/ec2-read-release.json)에 수동 JAR 경로도 포함되어 있는지 확인합니다.
- 배포할 변경이 포함된 **수업용 공개 복제본의 `main`**을 준비합니다. 학생은 Import로 직접 관리할 실습 저장소를 만듭니다. 공개 전에 파일과 Git 이력에서 비밀·내부 자료를 확인합니다. 조직 원본의 가시성 변경이나 원본 PR 병합 없이 수업용 복제본을 준비할 수 있습니다.
- 도입에서는 교육용 Supabase에서 [supabase.sql](supabase.sql)을 실행하고, Vercel Production에 `SUPABASE_URL`과 `SUPABASE_PUBLISHABLE_KEY`를 설정합니다. 실제 브라우저 Network에서 Supabase 요청의 HTTP 200과 예시 메시지 2건을 확인합니다. 학생의 Vercel 연동이 막히면 준비한 도입 화면에서 네트워크 요청을 관찰합니다.

### 수업 리허설

1. 배정한 학생 권한으로 [학생 실습](README.md)을 시작해 브라우저에서 상태와 버전을 확인합니다. 보안 그룹은 브라우저 접속용 8080을 교실에서 보이는 해당 공인 IP로 제한합니다. 학생이 0B에서 쓴 메시지가 이후 단계에서 이어지는지 확인합니다.
2. [개인 배포 설정](automation.md)을 한 계정에서 끝까지 구성합니다. 공개 복제본의 GitHub 환경을 `main`으로 제한하고, SSH 호스트 키와 OIDC subject를 확인합니다. SSH·SCP 워크플로는 SSM SSH 세션을 이용하므로 EC2 인바운드 22가 닫힌 상태에서 실행을 확인합니다. Run Command에서는 에이전트 버전과 문서의 `ReleaseSha` 변수를 확인합니다.
3. 브라우저의 `/version`, 2B의 `releases/<sha>/app.jar`, 3단계의 CommandId를 같은 학생 인스턴스에 대조합니다. v2 확인 뒤 이전 SHA로 되돌렸을 때 0B 메시지와 v2 메시지가 모두 남아야 합니다.
4. 페이지는 열리는데 DB 오류가 나는 경우, PostgreSQL 접속과 `/health`를 확인합니다. 교실 네트워크가 8080을 막으면 해당 학생이 자신의 Session Manager에서 `curl`로 상태·버전·메시지 API를 검증합니다. CloudShell 빌드가 늦으면 승인한 소스의 JAR와 전체 SHA를 제공해 학생의 버킷·EC2에서 수동 배포를 계속합니다.

### 마무리

[정리 절차](README.md#실습-종료--내가-만든-리소스-정리하기)에 따라 학생별 Actions 배포가 끝나고 변수와 SSH 비밀을 제거했는지, 인스턴스가 `Terminated`인지, 남은 볼륨·버킷·명령 문서·전용 역할을 정리했는지 확인합니다.
