# 강사 안내 · 3회차 학생별 AWS 환경

학생에게 **기관이 관리하는 개인 실습 계정과 제한된 실습 역할**을 배정합니다. 같은 템플릿으로 계정별 VPC·IAM·로드 밸런서·ECS 호스트·로그 그룹을 준비하고, 사설 RDS에 앱 계정과 스키마까지 초기화합니다. 학생은 해당 계정에서 ECR 저장소, ECS Service 두 개, 2A의 DB EC2를 직접 만듭니다. 수동 환경의 동일한 이미지와 RDS로 실행 방식을 비교한 뒤 Terraform은 전원이 모의 계획을 확인합니다.

| 구간 | 진행 시간 |
|---|---:|
| 개요·개인 콘솔 및 CLI 계정 확인 | 35분 |
| 개인 ECR 업로드·ECS on EC2 배포 | 80분 |
| PostgreSQL EC2와 RDS 전환 | 85분 |
| 서버리스 이론 | 20분 |
| Fargate 비교 | 55분 |
| 무중단 배포 세 방식 비교·롤링 배포 관찰 | 25분 |
| Terraform 모의 계획 | 65분 |
| 실습 리소스 정리·회고 | 60분 |
| 휴식·기동 대기 여유 | 55분 |

### 사전 점검과 개인 배정표

- 학생과 같은 역할로 리허설합니다. ECR 저장소 생성·push, ECS Task Definition 등록 및 Service 생성·갱신·정리, 실습용 DB EC2 시작·종료와 Session Manager 콘솔 접속이 되는지 확인합니다. ECR 인증 토큰과 대상 리소스 접근, 지정된 EC2 프로파일과 ECS 실행 역할의 `iam:PassRole`(서비스에 역할을 넘기는 권한), 서비스 연결 역할과 계정별 EC2·Fargate 용량을 확인합니다.
- 학생 인증은 수업에서 발급한 임시 자격을 사용합니다. 실습 중 콘솔과 CLI의 계정이 맞는지 먼저 확인할 수 있도록 개인별 이름과 식별자 목록을 전달합니다. 앱 Secret은 ARN만 전달하고 관리자 Secret의 값과 권한은 초기화 담당자에게 둡니다.
- 수업 전에 개인 계정 하나에서 **ECR 업로드 → ECS on EC2 → DB EC2 → RDS → Fargate**를 끝까지 검증합니다. 앱 요청과 부트스트랩이 사설 서브넷의 외부 연결에 의존하므로, 테스트 박스의 CLI 권한과 실제 ECS·EC2 연결을 각각 확인합니다. RDS 초기화 후 수업용 메시지는 비워 둡니다.
- 로컬 Docker와 AWS CLI, Bash, Python 3, Terraform 1.12와 공급자 다운로드를 사전 점검합니다. x86_64 이미지 빌드가 막히는 경우에는 승인된 수업 소스의 같은 Linux x86_64 이미지를 그 학생의 ECR에 같은 커밋 SHA 태그로 준비해 배포 실습을 계속할 수 있습니다. 전달할 때 이미지 digest와 커밋 SHA를 같이 기록합니다.

| 전달 항목 | 개인 배정값 |
|---|---|
| 로그인 | 계정 ID(`LAB_ACCOUNT_ID`), 리전(`AWS_REGION`), CLI 인증·프로필, 허용할 접속 CIDR |
| ECR·ECS | 학생이 만들 `ECR_REPOSITORY` 이름, `ECS_CLUSTER`, Service 이름 `EC2_SERVICE`·`FARGATE_SERVICE`, `LOG_GROUP` |
| 앱 실행 | 사설 앱 서브넷 ID 두 개(`APP_SUBNET_IDS`, 공백 없이 쉼표로 구분), 앱 Task 보안 그룹 `APP_TASK_SG`, `TASK_EXECUTION_ROLE_ARN` |
| 로드 밸런서 | `ALB_DNS`(포트 없는 DNS), `EC2_TARGET_GROUP_ARN`, `FARGATE_TARGET_GROUP_ARN` |
| 학생이 만들 DB EC2 | `VPC_CIDR`, DB 사설 서브넷 ID, DB EC2 보안 그룹, EC2 인스턴스 프로파일, 인스턴스 유형·스토리지 |
| 사설 RDS | 사전 초기화한 개인 DB의 `RDS_ENDPOINT`(포트 없는 DNS), 개인 앱 `DB_SECRET_ARN` |

### 1. 학생별 VPC, ALB와 ECS 용량

| 대상 | 개인 계정의 수동 실습 예 | 경로·설정 |
|---|---|---|
| VPC | 10.60.0.0/16 | DNS resolution과 hostnames 활성화 |
| 공개 서브넷 두 개 | 10.60.0.0/24, 10.60.1.0/24 | 다른 AZ, 기본 경로 인터넷 게이트웨이. ALB와 NAT 배치 |
| 앱 사설 서브넷 두 개 | 10.60.16.0/24, 10.60.17.0/24 | ECS 호스트와 Task. 기본 경로 NAT. 공개 IP 없음 |
| 2A DB 사설 서브넷 | 10.60.32.0/24 | PostgreSQL EC2. 기본 경로 NAT. 공개 IP 없음 |
| 2B RDS 사설 서브넷 두 개 | 10.60.34.0/24, 10.60.35.0/24 | 서로 다른 AZ의 RDS DB subnet group. VPC 내부 경로 이용 |

| 보안 그룹 | 인바운드 | 아웃바운드 |
|---|---|---|
| ALB | 배정받은 학생의 접속 CIDR에서 TCP 80·8080 | Task SG로 TCP 8080 |
| ECS Task | ALB SG에서 TCP 8080 | DB와 AWS 이미지·비밀·로그 서비스 접근 |
| ECS EC2 | 없음 | ECS 에이전트·ECR·SSM 통신 |
| DB EC2 | **Task SG에서만 TCP 5432** | NAT로 패키지 설치, AWS Secrets Manager, SSM |
| RDS | **Task SG에서만 TCP 5432**. 초기화 때만 ECS 호스트 SG에서 5432를 임시 허용 | 사설 DB 연결 |

사설 실습 자원은 간단히 IPv4 송신을 허용하고 NAT를 통해 외부 서비스로 나갑니다. SSH 포트는 열지 않고 SSM으로 관리합니다. NAT 하나와 DB EC2 한 대를 쓰는 단기 실습이며 고가용성 설계가 아닙니다. ALB는 참가자 출발지로 제한합니다. 예시 HTTP와 DB에는 실제 개인정보를 입력하지 않습니다.

1. 위 서브넷과 보안 그룹을 만들고, 두 공개 서브넷에서 internet-facing ALB를 생성합니다.
2. **EC2 → Target Groups**에서 유형 **IP**, HTTP 8080, 헬스 체크 /health, 정상 코드 200인 그룹을 두 개 만듭니다. ALB HTTP 80 리스너는 EC2용 그룹, HTTP 8080 리스너는 Fargate용 그룹에 연결합니다. ECS가 대상 Task를 등록합니다.
3. ECS Cluster에 Amazon ECS 최적화 Linux 2023 x86_64 AMI 기반 t3.medium 호스트를 앱 사설 서브넷으로 하나 등록합니다. 실습 Task가 두 개 겹치는 동안 CPU·메모리·ENI 여유가 있는지 확인합니다. 서비스 생성 스크립트는 EC2 또는 Fargate launch type을 명시합니다.
4. CloudWatch Logs의 개인 로그 그룹은 보존 기간 7일 정도로 미리 생성합니다. 비공개 ECR 저장소는 학생이 콘솔에서 **Immutable** 태그로 만들도록 이름과 권한을 안내합니다.
5. IAM 역할은 다음처럼 분리합니다. ECS Task Execution Role은 이미지를 가져오고 로그를 보내고 Secret을 읽는 역할입니다. Spring 앱에는 AWS API 호출용 Task Role을 부여할 필요가 없습니다.

~~~text
ECS EC2 프로파일 (ec2.amazonaws.com)
  service-role/AmazonEC2ContainerServiceforEC2Role
  AmazonSSMManagedInstanceCore

DB EC2 프로파일 (ec2.amazonaws.com)
  AmazonSSMManagedInstanceCore
  secretsmanager:GetSecretValue — 개인 앱 Secret ARN 하나

ECS Task Execution Role (ecs-tasks.amazonaws.com)
  service-role/AmazonECSTaskExecutionRolePolicy
  secretsmanager:GetSecretValue — 개인 앱 Secret ARN 하나
~~~

직접 호스트를 띄우는 경우 새 EC2의 User Data로 ECS 에이전트 설정을 지정합니다.

~~~bash
#!/usr/bin/env bash
cat > /etc/ecs/ecs.config <<'ECS_CONFIG'
ECS_CLUSTER=REPLACE_STUDENT_CLUSTER
ECS_ENABLE_AWSLOGS_EXECUTIONROLE_OVERRIDE=true
ECS_AWSVPC_BLOCK_IMDS=true
ECS_CONFIG
~~~

ECS Cluster의 **Infrastructure**에서 호스트가 ACTIVE인지 확인합니다. 앱 서브넷, EC2가 놓인 AZ와 ENI 여유가 맞지 않으면 ECS Service 이벤트를 확인합니다. [Task 네트워크](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task-networking-awsvpc.html), [ECS AMI](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/retrieve-ecs-optimized_AMI.html)

### 2A. 학생이 만들 PostgreSQL EC2 사전 준비

1. Secrets Manager에서 학생마다 **평문 문자열 형태의 앱 Secret**을 만듭니다. 예를 들어 `openssl rand -hex 24`로 만든 값을 사용합니다. JSON 객체로 감싸지 않고 Secrets Manager의 기본 AWS 관리형 키를 사용합니다. 동일한 개인 앱 Secret을 2A와 2B 앱 계정에 사용합니다.
2. 학생에게 DB 사설 서브넷 ID, DB EC2 보안 그룹, DB 인스턴스 프로파일, 인스턴스 유형과 저장 공간을 안내합니다. DB 보안 그룹의 TCP 5432는 그 학생의 앱 Task 보안 그룹에서만 허용합니다. 새 인스턴스를 시작하면 부팅 스크립트가 Secret을 읽고 PostgreSQL 16과 공통 스키마를 초기화합니다.
3. 학생 역할이 **내 DB EC2만** 시작하고 Session Manager로 접속할 수 있는지, DB 인스턴스 프로파일이 개인 앱 Secret을 읽는지 확인합니다. 구현과 콘솔 절차는 [학생 안내의 2A](README.md#2a-내-사설-서브넷에-postgresql-ec2-만들기)를 사용합니다.

### 2B. 개인 RDS PostgreSQL 사전 생성과 초기화

1. 콘솔의 **RDS → Subnet groups**에서 서로 다른 두 AZ의 RDS 사설 서브넷을 사용합니다. **Databases → Create database**에서 PostgreSQL 16, Single-AZ, 공개 접근 **No**, 개인 RDS 보안 그룹를 선택합니다. 수업 시작 전에 생성해 Available까지 기다립니다.
2. Initial database name에 **sesac_lab**을, 관리자 계정에 **sesac_admin**을 지정합니다. 관리자 비밀번호 관리는 **Manage in AWS Secrets Manager**로 설정합니다. 앱은 관리자와 다른 sesac_app 계정과 학생의 개인 앱 `DB_SECRET_ARN`을 사용합니다.
3. RDS 상세에서 연결 호스트 이름과 관리자 Secret ARN을 확인합니다. 학생 배정표의 `RDS_ENDPOINT`에는 **포트 없는 DNS 이름**을 적습니다. 초기화 담당자 터미널에서 `RDS_ADMIN_SECRET_ARN`과 `DB_SECRET_ARN`을 별도로 설정합니다. ECS 실행 역할은 개인 앱 Secret만 읽습니다.
4. 스키마 초기화 때만 RDS SG의 5432에 **SSM으로 접속할 ECS 호스트 SG**를 추가합니다. 호스트의 SSM Agent가 원격 포트 포워딩을 지원하는지, 초기화 담당자가 해당 인스턴스와 `AWS-StartPortForwardingSessionToRemoteHost` 문서를 사용할 수 있는지 확인합니다. 두 터미널에 동일한 개인 계정의 AWS 인증과 리전, `RDS_ENDPOINT`, `RDS_ADMIN_SECRET_ARN`, `DB_SECRET_ARN`, `SSM_HOST_ID`를 설정합니다.

~~~bash
# 담당자 PC · 저장소 루트 · 첫 번째 터미널에서 실행하고 열어 둡니다.
bash labs/03-ecs/scripts/open-rds-tunnel.sh

# 담당자 PC · 저장소 루트 · 두 번째 터미널에서 실행합니다.
bash labs/03-ecs/scripts/bootstrap-rds.sh
~~~

담당자 PC에서 psql과 Session Manager 플러그인이 필요합니다. 첫 번째 스크립트가 로컬 15432를 RDS 5432로 연결합니다. 두 번째는 관리자 Secret으로 sesac_app과 공통 스키마를 만든 뒤 앱 자격으로 조회합니다. 로컬 터널을 사용해도 RDS DNS 이름을 기준으로 TLS 인증서를 검증합니다. 초기화가 끝나면 터널을 닫고 ECS 호스트의 임시 RDS 인바운드 규칙만 제거합니다. Task SG의 규칙은 유지합니다. [사설 RDS와 DB 서브넷 그룹](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_VPC.WorkingWithRDSInstanceinaVPC.html), [RDS TLS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/PostgreSQL.Concepts.General.SSL.html), [SSM 원격 포트 포워딩](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-sessions-start.html)

일반 앱의 3회차 Dockerfile은 공개 RDS CA 번들을 SHA-256으로 확인해 포함합니다. AWS가 번들을 갱신하면 공식 출처를 재확인한 후 Dockerfile과 scripts/rds-ca.env의 해시를 함께 갱신합니다. 2A에서 저장한 행을 RDS로 옮기는 마이그레이션은 별도 주제입니다.

### 4. Terraform 모의 계획 운영

전원 실습에서 [학생 안내의 모의 계획](README.md#4-terraform-모의-계획-비교--전원)을 실행합니다. IAM 자격 증명이나 AWS 리소스 생성 권한 없이 `terraform test -verbose`로 두 계획을 읽습니다. 초기화 계획은 Task 0과 임시 DB 규칙, 서비스 계획은 Task 1과 해당 규칙 없음이 확인돼야 합니다.

실제 적용은 선택입니다. 새 VPC·NAT·ALB·ECS 호스트·RDS의 비용과 용량, 생성과 삭제 권한, 정리 시간을 확보한 개인 실습 계정에서만 수행합니다. 2단계 적용 사이 새 RDS를 초기화해야 하므로 담당자의 SSM 터널과 두 Secret 권한을 확인합니다. 생성을 마친 계정은 별도 Terraform 스택을 먼저 제거하고, 참조 중인 ECR 이미지와 앱 Secret은 이후 정리합니다.

### 무중단 배포 비교와 롤링 관찰

Fargate에서 같은 이미지·RDS의 응답을 확인한 뒤, [배포 전략 실습](rolling.md)을 약 25분 진행합니다. 1회차의 프로세스 재시작과 2회차의 앱 컨테이너 재생성을 떠올리게 한 다음 새 버전 준비, 정상 응답 확인, 요청 전환, 기존 요청 마무리의 순서로 설명합니다. 롤링·블루그린·카나리는 같은 브라우저·ALB·앱·DB 배치에서 실행 대상과 요청 비율이 어떻게 달라지는지 비교합니다.

- 실습 전 기존 Fargate Service의 `minimumHealthyPercent=100`, `maximumPercent=200`과 두 Task가 겹쳐 실행될 할당량·서브넷 IP를 확인합니다. 목표 Task 1개를 유지하면서 새 Task 1개가 추가됩니다. 롤링 교체에서 신구 버전이 함께 응답하는 모습과 요청 비율을 제어하는 카나리를 구분해 설명합니다.
- 학생은 ALB 8080의 `/version`을 먼저 연속 조회하고, 다른 로컬 터미널에서 인사말 변경을 커밋해 새 이미지를 배포합니다. `/health`, 새 SHA, 기존 RDS 메시지, ECS Task 교체와 대상 그룹의 Healthy·Draining을 함께 확인합니다. Draining과 앱의 정상 종료 시간을 함께 점검하고, 신구 앱이 같은 DB 스키마를 읽고 쓸 수 있어야 함을 짚습니다.
- 관찰 결과에는 이전·신규 SHA의 표본 수와 오류 수를 기록합니다. 1초 표본의 오류 0개는 해당 관찰 구간의 결과입니다. 실패가 있었다면 시각을 기준으로 대상 그룹·서비스 이벤트·앱 로그를 확인합니다. 이전 Task Definition ARN을 기록해 복구하고, 자동 롤백으로 안정화한 상태와 새 버전 성공을 각각 확인합니다.
- 시간이 부족하면 사전에 준비한 v1·v2 이미지를 가진 강사 환경에서 같은 배포를 시연하고 학생은 요청 관찰과 콘솔 상태 해석을 수행합니다. 블루그린·카나리는 도식과 비교표를 읽고 트래픽 전환·관측·추가 자원을 설명합니다.

### 선택. 개인 환경의 배포 자동화

1. GitHub 기본 브랜치에 .github/workflows/deploy-ecs-lab.yml을 둡니다. day3-ecs GitHub Environment에는 main만 허용하도록 설정합니다.
2. AWS에서 GitHub OIDC 역할을 만들고 exact 저장소·환경 subject와 sts.amazonaws.com audience로 제한합니다. [OIDC 조건](https://docs.github.com/en/actions/reference/security/oidc#immutable-subject-claims)을 확인하고 [예시 권한](iam/github-release-permissions.json)의 자리표시자를 개인 실습 ARN으로 바꿉니다.
3. [워크플로](../../.github/workflows/deploy-ecs-lab.yml)의 `vars.*` 항목에 있는 개인 실습 설정값을 Repository variables로 등록하고 `ECS_DEPLOY_ROLE_ARN`을 추가합니다. 고정된 환경과 Role 검증이 끝나면 ECS_LAB_DEPLOY_ENABLED=true로 설정합니다. 비밀번호 원문은 GitHub에 등록하지 않습니다.
4. **Actions → 03 · Manual ECS release → Run workflow**에서 이미 생성한 수동 EC2 또는 Fargate Service만 선택합니다. 워크플로는 RDS에 연결된 기존 Service의 이미지만 갱신합니다. ALB 허용 CIDR에서 /version을 확인합니다.

직전 정상 Task Definition ARN을 저장해 두면 서비스 업데이트 시 그 ARN을 지정해 실습용 복구가 가능합니다. 서비스가 롤백으로 안정화해도, 요청했던 새 ARN과 달라졌으면 스크립트는 성공으로 처리하지 않습니다.

### 정리

1. 학생은 자신의 ECS Service 두 개, 2A에서 만든 DB EC2·볼륨, ECR 저장소를 정리합니다. Terraform을 실제 적용했다면 선택 스택부터 삭제합니다. 배정표의 **계정 ID와 실습 ID**로 완료 여부를 대조합니다.
2. 강사는 학생 계정마다 배정한 수동 환경을 회수합니다. 남은 ECS Service·호스트·클러스터 → ALB·대상 그룹 → RDS와 남은 스냅샷 → NAT·EIP → 서브넷·VPC 순으로 실습 자원을 확인합니다. RDS는 데이터 보존 방침을 확인한 뒤 종료하고, 다른 의존성이 해제된 앱 Secret, 로그 그룹과 전용 역할도 정리합니다.
3. 같은 계정에서 교육용으로 계속 운영할 자원이 있으면 별도 명단으로 남깁니다. 실습용 RDS·EC2·로드 밸런서·NAT·EIP가 남아 비용이 계속 발생하는지 계정별로 확인합니다.
