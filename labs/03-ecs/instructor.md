# 3회차 · 내 AWS 실습 환경 만들기

강사와 교육생이 각자의 AWS 계정에서 같은 순서로 리소스를 만들고 실습합니다.

| 구간 | 진행 시간 |
|---|---:|
| 개요·개인 콘솔 계정 확인 | 35분 |
| 개인 ECR 업로드·ECS on EC2 배포 | 80분 |
| PostgreSQL EC2와 RDS 전환 | 85분 |
| 2B · 무중단 배포 전략 비교·EC2 롤링 관찰 | 25분 |
| 서버리스와 Fargate 소개 | 5분 |
| Fargate 비교 | 55분 |
| Terraform 모의 계획 | 30분 |
| 실습 리소스 정리·회고 | 60분 |
| 휴식·개별 실습 대기 여유 | 105분 |

### 시작 전 점검과 설정값 기록

- 같은 AWS 계정과 리전에서 콘솔을 사용합니다. VPC·EC2·ECS·ECR·RDS를 만들고 IAM 역할을 연결할 수 있는지 확인합니다. 앱 Secret은 ARN을 기록하고 값은 Secrets Manager에 보관합니다.
- 로컬 Bash, Python 3, Terraform 1.12를 확인합니다. 2B의 사설 RDS 초기화 전에 AWS CLI, Session Manager 플러그인, `psql`을 준비합니다.

| 항목 | 내가 기록할 값 |
|---|---|
| 로그인 | 계정 ID(`LAB_ACCOUNT_ID`), 리전(`AWS_REGION`), 브라우저 접속용 내 공인 IPv4 |
| ECR·ECS | 내 `ECR_REPOSITORY` 이름, `ECS_CLUSTER`, Service 이름 `EC2_SERVICE`·`FARGATE_SERVICE`, `LOG_GROUP` |
| 앱 실행 | 공용으로 쓰는 사설 서브넷 ID 두 개(`APP_SUBNET_IDS`, 공백 없이 쉼표로 구분), 앱 Task 보안 그룹 `APP_TASK_SG`, `TASK_EXECUTION_ROLE_ARN` |
| 로드 밸런서 | `ALB_DNS`(포트 없는 DNS), `EC2_TARGET_GROUP_ARN`, `FARGATE_TARGET_GROUP_ARN` |
| DB EC2 | `VPC_CIDR`, DB EC2 보안 그룹, EC2 인스턴스 프로파일, 인스턴스 유형·스토리지 |
| 사설 RDS | 2B에서 만든 DB의 `RDS_ENDPOINT`(포트 없는 DNS), 개인 앱 `DB_SECRET_ARN` |
| GitHub Actions | 내 실습 저장소 주소, 3회차 배포 전용 IAM 액세스 키(실습 1에서 등록) |

### 1. VPC, ALB, ECS 구성

| 대상 | 개인 계정의 수동 실습 예 | 경로·설정 |
|---|---|---|
| VPC | 10.60.0.0/16 | DNS resolution과 hostnames 활성화 |
| 공개 서브넷 두 개 | 10.60.0.0/24, 10.60.1.0/24 | 다른 AZ, 기본 경로 인터넷 게이트웨이. ALB와 NAT 배치 |
| 사설 서브넷 두 개 | 10.60.16.0/24, 10.60.17.0/24 | 공개 서브넷과 같은 두 AZ에 하나씩. ECS 호스트·Task, PostgreSQL EC2, RDS에서 함께 사용. 기본 경로 NAT, 공인 IP 없음 |

가용 영역(AZ) 두 곳에 공개·사설 서브넷을 하나씩 만들어 **총 4개**를 사용합니다. ALB에는 공개 서브넷 두 개를 연결하고, 2B의 RDS 서브넷 그룹에는 사설 서브넷 두 개를 등록합니다. RDS는 이 그룹에서 한 AZ를 골라 실행하는 Single-AZ로 설정합니다.

| 보안 그룹 | 인바운드 | 아웃바운드 |
|---|---|---|
| ALB | 현재 내 공인 IPv4의 CIDR에서 TCP 80·8080 | Task SG로 TCP 8080 |
| ECS Task | ALB SG에서 TCP 8080 | DB와 AWS 이미지·비밀·로그 서비스 접근 |
| ECS EC2 | 없음 | ECS 에이전트·ECR·SSM 통신 |
| DB EC2 | **Task SG에서만 TCP 5432** | NAT로 패키지 설치, AWS Secrets Manager, SSM |
| RDS | **Task SG에서만 TCP 5432**. 초기화 때만 ECS 호스트 SG에서 5432를 임시 허용 | 사설 DB 연결 |

사설 실습 자원은 간단히 IPv4 송신을 허용하고 NAT를 통해 외부 서비스로 나갑니다. SSH 포트는 열지 않고 SSM으로 관리합니다. NAT 하나와 DB EC2 한 대를 쓰는 단기 실습이며 고가용성 설계가 아닙니다. ALB는 참가자 출발지로 제한합니다. 예시 HTTP와 DB에는 실제 개인정보를 입력하지 않습니다.

1. **VPC 콘솔**에서 위 VPC와 서브넷 4개를 만듭니다. 인터넷 게이트웨이를 VPC에 연결하고, 공개 라우팅 테이블의 `0.0.0.0/0`을 인터넷 게이트웨이로 보냅니다. 공개 서브넷 한 곳에 NAT 게이트웨이를 만들고, 두 사설 서브넷의 `0.0.0.0/0`은 이 NAT로 보냅니다. 위 표대로 보안 그룹을 만듭니다.
2. **EC2 → Target Groups**에서 유형 **IP**, HTTP 8080, 헬스 체크 `/health`, 정상 코드 200인 그룹을 두 개 만듭니다. 두 공개 서브넷에 internet-facing ALB를 만들고, HTTP 80 리스너는 EC2용 그룹, HTTP 8080 리스너는 Fargate용 그룹에 연결합니다. 대상 Task는 Service가 등록합니다.
3. **Secrets Manager**에서 앱 비밀번호를 담은 평문 문자열 Secret을 만듭니다. 예를 들어 `openssl rand -hex 24`로 만든 값을 JSON 객체로 감싸지 않고 저장합니다. 기본 AWS 관리형 키를 선택하고 ARN을 `DB_SECRET_ARN`으로 기록합니다.
4. **CloudWatch Logs**에서 실습 로그 그룹을 만들고 이름을 기록합니다. 보존 기간 예시는 7일입니다. **IAM → Roles**에서 아래 EC2 역할과 [Task Execution Role](#task-execution-role-만들기)을 만듭니다.

~~~text
ECS EC2 프로파일 (ec2.amazonaws.com)
  service-role/AmazonEC2ContainerServiceforEC2Role
  AmazonSSMManagedInstanceCore

DB EC2 프로파일 (ec2.amazonaws.com)
  AmazonSSMManagedInstanceCore
  secretsmanager:GetSecretValue — 개인 앱 Secret ARN 하나
~~~

5. **ECS → Clusters**에서 클러스터를 만듭니다. **EC2 → Launch instances**에서 Amazon ECS 최적화 Amazon Linux 2023 x86_64 AMI, 예시 유형 `t3.medium`, 사설 서브넷 두 개 중 하나, ECS EC2 보안 그룹과 ECS EC2 인스턴스 프로파일을 선택합니다. 공인 IP를 끄고 **Advanced details → User data**에 아래를 넣습니다. 클러스터 이름은 내 값으로 바꿉니다.

~~~bash
#!/usr/bin/env bash
cat > /etc/ecs/ecs.config <<'ECS_CONFIG'
ECS_CLUSTER=REPLACE_WITH_YOUR_CLUSTER
ECS_ENABLE_AWSLOGS_EXECUTIONROLE_OVERRIDE=true
ECS_AWSVPC_BLOCK_IMDS=true
ECS_CONFIG
~~~

ECS Cluster의 **Infrastructure**에서 호스트가 ACTIVE인지 확인합니다. 앱 서브넷, EC2가 놓인 AZ와 ENI 여유가 맞지 않으면 ECS Service 이벤트를 확인합니다. [Task 네트워크](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task-networking-awsvpc.html), [ECS AMI](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/retrieve-ecs-optimized_AMI.html)

#### Task Execution Role 만들기

**Task Execution Role**은 ECS가 컨테이너를 띄울 때 사용하는 IAM 역할입니다. ECR에서 이미지를 가져오고, CloudWatch에 로그를 보내고, Secrets Manager에서 앱 DB 비밀번호를 읽을 수 있게 합니다.

1. **AWS 콘솔 → IAM → Roles → Create role**을 엽니다. **Trusted entity type**에서 **AWS service**, **Service or use case**에서 **Elastic Container Service → Elastic Container Service Task**를 선택합니다.
2. **Add permissions**에서 `AmazonECSTaskExecutionRolePolicy`를 찾아 선택합니다. **Next**를 누르고 역할 이름을 `sesac-d3-task-exec`처럼 정한 뒤 **Create role**을 누릅니다.
3. 방금 만든 역할을 열어 **Permissions → Add permissions → Create inline policy → JSON**을 선택합니다. 아래 JSON을 붙여넣고 `<DB_SECRET_ARN>`을 3번에서 기록한 앱 Secret의 전체 ARN(AWS 리소스 식별자)으로 바꿉니다. **Next**를 누르고 정책 이름을 `ReadAppDbSecret`으로 정한 뒤 **Create policy**를 누릅니다.

   ```json
   {
     "Version": "2012-10-17",
     "Statement": [
       {
         "Effect": "Allow",
         "Action": "secretsmanager:GetSecretValue",
         "Resource": "<DB_SECRET_ARN>"
       }
     ]
   }
   ```

4. **Permissions** 목록에 `AmazonECSTaskExecutionRolePolicy`와 `ReadAppDbSecret`이 모두 보이면 완료입니다. 역할 상세 화면의 ARN을 복사해 로컬 `labs/03-ecs/.env`의 `TASK_EXECUTION_ROLE_ARN`에 적습니다.

[AWS 공식 안내](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task_execution_IAM_role.html#task-execution-role-creating)

### 2A. PostgreSQL EC2 준비

앞서 만든 사설 서브넷 중 ECS 호스트가 있는 곳을 선택하고, DB 보안 그룹·DB 인스턴스 프로파일·앱 Secret ARN을 사용해 [2A에서 DB EC2를 만듭니다](README.md#2a-내-사설-서브넷에-postgresql-ec2-만들기). 부팅 스크립트가 Secret을 읽고 PostgreSQL 16과 공통 스키마를 초기화합니다.

### 2B. 내 RDS PostgreSQL 생성과 초기화

1. 콘솔의 **RDS → Subnet groups → Create DB subnet group**에서 내 VPC와 앞서 만든 사설 서브넷 두 개(`APP_SUBNET_IDS`)를 선택합니다. **Databases → Create database**에서 PostgreSQL 16, Single-AZ, 방금 만든 DB 서브넷 그룹, 공개 접근 **No**, 내 RDS 보안 그룹을 선택합니다. 생성 후 상태가 `Available`로 바뀔 때까지 기다립니다.
2. Initial database name에 **sesac_lab**을, 관리자 계정에 **sesac_admin**을 지정합니다. 관리자 비밀번호 관리는 **Manage in AWS Secrets Manager**로 설정합니다. 앱은 관리자와 다른 sesac_app 계정과 내 앱 `DB_SECRET_ARN`을 사용합니다.
3. RDS 상세에서 연결 호스트 이름과 관리자 Secret ARN을 확인합니다. 로컬 `.env`의 `RDS_ENDPOINT`에는 **포트 없는 DNS 이름**을 적습니다. 로컬 터미널에서 `RDS_ADMIN_SECRET_ARN`과 `DB_SECRET_ARN`을 별도로 설정합니다. ECS 실행 역할은 개인 앱 Secret만 읽습니다.
4. 스키마 초기화 때만 RDS SG의 5432에 **SSM으로 접속할 ECS 호스트 SG**를 추가합니다. 호스트의 SSM Agent가 원격 포트 포워딩을 지원하는지, 내 AWS 자격 증명으로 해당 인스턴스와 `AWS-StartPortForwardingSessionToRemoteHost` 문서를 사용할 수 있는지 확인합니다. 두 로컬 Bash 터미널에서 같은 AWS 계정으로 로그인합니다. 저장소 루트에서 아래 설정을 각 터미널에 적용합니다.

~~~bash
set -a
source labs/03-ecs/.env
set +a
export RDS_ADMIN_SECRET_ARN='<내 RDS 관리자 Secret ARN>'
export SSM_HOST_ID='<내 ECS 호스트 인스턴스 ID>'
~~~

~~~bash
# 로컬 PC · 저장소 루트 · 첫 번째 터미널에서 실행하고 열어 둡니다.
bash labs/03-ecs/scripts/open-rds-tunnel.sh

# 로컬 PC · 저장소 루트 · 두 번째 터미널에서 실행합니다.
bash labs/03-ecs/scripts/bootstrap-rds.sh
~~~

로컬 PC에서 psql과 Session Manager 플러그인이 필요합니다. 첫 번째 스크립트가 로컬 15432를 RDS 5432로 연결합니다. 두 번째는 관리자 Secret으로 sesac_app과 공통 스키마를 만든 뒤 앱 자격으로 조회합니다. 로컬 터널을 사용해도 RDS DNS 이름을 기준으로 TLS 인증서를 검증합니다. 초기화가 끝나면 터널을 닫고 ECS 호스트의 임시 RDS 인바운드 규칙만 제거합니다. Task SG의 규칙은 유지합니다. [사설 RDS와 DB 서브넷 그룹](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_VPC.WorkingWithRDSInstanceinaVPC.html), [RDS TLS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/PostgreSQL.Concepts.General.SSL.html), [SSM 원격 포트 포워딩](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-sessions-start.html)

앱 이미지와 DB 초기화는 저장소의 [RDS CA 번들](rds-ca-bundle.crt)을 함께 사용합니다. 번들을 갱신할 때는 [AWS 공식 RDS 인증서 안내](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/UsingWithRDS.SSL.html)의 글로벌 PEM 번들로 이 파일을 교체합니다. 2A에서 저장한 행을 RDS로 옮기는 마이그레이션은 별도 주제입니다.

### 4. Terraform 모의 계획 운영

전원 실습에서 [학생 안내의 모의 계획](README.md#4-terraform-모의-계획-비교--전원)을 실행합니다. IAM 자격 증명이나 AWS 리소스 생성 권한 없이 `terraform test -verbose`로 두 계획을 읽습니다. 초기화 계획은 Task 0과 임시 DB 규칙, 서비스 계획은 Task 1과 해당 규칙 없음이 확인돼야 합니다.

[Terraform 실제 적용](terraform/README.md)은 선택입니다. 새 VPC·NAT·ALB·ECS 호스트·RDS의 비용과 용량, 생성과 삭제 권한, 정리 시간을 확보한 개인 실습 계정에서만 수행합니다. 두 번의 적용 사이에 새 RDS를 초기화하므로 내 SSM 터널과 두 Secret 권한을 확인합니다. 별도 Terraform 스택을 먼저 제거하고, 참조 중인 ECR 이미지와 앱 Secret은 이후 정리합니다.

### 무중단 배포 비교와 롤링 관찰

2B에서 RDS 연결을 확인한 뒤 [Actions 연결](automation.md)과 [롤링 관찰](rolling.md)을 약 25분 진행합니다. 목표 Task 1개, 최소 100%, 최대 200%와 두 Task를 띄울 EC2 여유 자원·서브넷 IP를 미리 확인합니다.

ALB 80에서 연속 응답을 관찰하면서 내 저장소 main에 인사말 변경을 반영합니다. 새 리비전이 같은 RDS 설정을 유지하고 이미지 주소를 바꾸는지 확인합니다. 이전 리비전은 복구에 사용합니다. Actions 실행 Summary의 이미지 주소를 3단계 Fargate 실습에서 재사용합니다. 블루그린·카나리는 같은 위치에서 요청 전환 방식을 비교합니다.

### 정리

1. [실습 종료 절차](README.md#실습-종료--내-리소스-정리)에서 GitHub 배포 설정, ECS Service 두 개, 2A의 DB EC2·볼륨, ECR을 먼저 정리합니다. 실제 Terraform을 적용했다면 선택 스택부터 삭제합니다.
2. 내 AWS 콘솔에서 남은 ECS 호스트·클러스터 → ALB·대상 그룹 → RDS와 스냅샷 → NAT·EIP → 서브넷·VPC를 정리합니다. 보존할 데이터가 있는지 확인하고, 참조가 풀린 앱 Secret·로그 그룹·전용 IAM 역할과 사용자를 정리합니다. IAM 사용자를 삭제하기 전에 해당 실습 액세스 키를 삭제합니다.
3. 내 AWS 계정에 과금 중인 실습용 RDS·EC2·로드 밸런서·NAT·EIP가 없는지 확인합니다.
