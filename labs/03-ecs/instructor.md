# 강사 준비 · 3회차 수동 ECS 환경

공통 VPC, ECS 용량, ALB, IAM은 사전에 준비해 학생이 ECS와 DB 실습에 집중하게 합니다. Terraform은 수동 환경과 다른 이름·VPC로 재현합니다. AWS 서비스 연결 역할을 처음 쓰는 계정이면 생성 권한을 준비합니다.

### 1. VPC, ALB와 ECS 용량

| 대상 | 수동 실습 예 | 경로·설정 |
|---|---|---|
| VPC | 10.60.0.0/16 | DNS resolution과 hostnames 활성화 |
| 공개 서브넷 두 개 | 10.60.0.0/24, 10.60.1.0/24 | 다른 AZ, 기본 경로 인터넷 게이트웨이. ALB와 NAT 배치 |
| 앱 사설 서브넷 두 개 | 10.60.16.0/24, 10.60.17.0/24 | ECS 호스트와 Task. 기본 경로 NAT. 공개 IP 없음 |
| DB 사설 서브넷 | 10.60.32.0/24 | PostgreSQL EC2. 기본 경로 NAT. 공개 IP 없음 |

| 보안 그룹 | 인바운드 | 아웃바운드 |
|---|---|---|
| ALB | 수업 접속 CIDR에서 TCP 80·8080 | Task SG로 TCP 8080 |
| ECS Task | ALB SG에서 TCP 8080 | DB와 AWS 이미지·비밀·로그 서비스 접근 |
| ECS EC2 | 없음 | ECS 에이전트·ECR·SSM 통신 |
| DB EC2 | **Task SG에서만 TCP 5432** | NAT로 패키지 설치, AWS Secrets Manager, SSM |

사설 실습 자원은 간단히 IPv4 송신을 허용하고 NAT를 통해 외부 서비스로 나갑니다. SSH 포트는 열지 않고 SSM으로 관리합니다. NAT 하나와 DB EC2 한 대를 쓰는 단기 실습이며 고가용성 설계가 아닙니다. ALB는 참가자 출발지로 제한합니다. 예시 HTTP와 DB에는 실제 개인정보를 입력하지 않습니다.

1. 위 서브넷과 보안 그룹을 만들고, 두 공개 서브넷에서 internet-facing ALB를 생성합니다.
2. **EC2 → Target Groups**에서 유형 **IP**, HTTP 8080, 헬스 체크 /health, 정상 코드 200인 그룹을 두 개 만듭니다. ALB HTTP 80 리스너는 EC2용 그룹, HTTP 8080 리스너는 Fargate용 그룹에 연결합니다. ECS가 대상 Task를 등록합니다.
3. ECS Cluster에 Amazon ECS 최적화 Linux 2023 x86_64 AMI 기반 t3.medium 호스트를 앱 사설 서브넷으로 하나 등록합니다. 실습 Task가 두 개 겹치는 동안 CPU·메모리·ENI 여유가 있는지 확인합니다. 서비스 생성 스크립트는 EC2 또는 Fargate launch type을 명시합니다.
4. ECR의 팀 Private repository는 태그 **Immutable**로, CloudWatch Logs의 팀 로그 그룹은 보존 기간 7일 정도로 미리 생성합니다.
5. IAM 역할은 다음처럼 분리합니다. ECS Task Execution Role은 이미지를 가져오고 로그를 보내고 Secret을 읽는 역할입니다. Spring 앱에는 AWS API 호출용 Task Role을 부여할 필요가 없습니다.

~~~text
ECS EC2 프로파일 (ec2.amazonaws.com)
  service-role/AmazonEC2ContainerServiceforEC2Role
  AmazonSSMManagedInstanceCore

DB EC2 프로파일 (ec2.amazonaws.com)
  AmazonSSMManagedInstanceCore
  secretsmanager:GetSecretValue — 팀 DB Secret ARN 하나

ECS Task Execution Role (ecs-tasks.amazonaws.com)
  service-role/AmazonECSTaskExecutionRolePolicy
  secretsmanager:GetSecretValue — 팀 DB Secret ARN 하나
~~~

직접 호스트를 띄우는 경우 새 EC2의 User Data로 ECS 에이전트 설정을 지정합니다.

~~~bash
#!/usr/bin/env bash
cat > /etc/ecs/ecs.config <<'ECS_CONFIG'
ECS_CLUSTER=REPLACE_TEAM_CLUSTER
ECS_ENABLE_AWSLOGS_EXECUTIONROLE_OVERRIDE=true
ECS_AWSVPC_BLOCK_IMDS=true
ECS_CONFIG
~~~

ECS Cluster의 **Infrastructure**에서 호스트가 ACTIVE인지 확인합니다. 앱 서브넷, EC2가 놓인 AZ와 ENI 여유가 맞지 않으면 ECS Service 이벤트를 확인합니다. [Task 네트워크](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task-networking-awsvpc.html), [ECS AMI](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/retrieve-ecs-optimized_AMI.html)

### 2. PostgreSQL EC2

1. Secrets Manager에서 팀의 **plain-string** 실습 Secret을 만듭니다. 예: openssl rand -hex 24 로 만든 값. JSON 객체로 감싸지 않습니다. 기본 AWS 관리형 Secrets Manager 키를 사용하는 실습입니다.
2. DB 사설 서브넷의 **공개 IP 없는** Amazon Linux 2023 x86_64 EC2를 준비합니다. DB SG와 DB 프로파일을 연결합니다. 예: t3.small, 10.60.32.50. 팀 .env에 DB_PRIVATE_IP·DB_SECRET_ARN·VPC_CIDR을 채우고 다시 불러옵니다.
3. 로컬에서 python3 labs/03-ecs/scripts/render.py db-user-data > /tmp/sesac-postgres-user-data.sh 를 실행합니다. 새 EC2의 **Advanced details → User data**에 파일 내용을 사용합니다. 인스턴스가 시작한 뒤 실제 비밀번호를 읽으므로 User Data에 들어가지 않습니다.
4. SSM으로 접속해 sudo journalctl -u cloud-final -n 100 --no-pager, systemctl status postgresql, 그리고 관리자 접속으로 sesac_lab의 infra_messages 테이블을 확인합니다. 부트스트랩은 PostgreSQL 16과 sesac_app, 1회차 스키마를 준비합니다.

### 선택: 수동 환경의 배포 자동화

1. GitHub 기본 브랜치에 .github/workflows/deploy-ecs-lab.yml을 둡니다. day3-ecs GitHub Environment에는 main만 허용하도록 설정합니다.
2. AWS에서 GitHub OIDC 역할을 만들고 exact 저장소·환경 subject와 sts.amazonaws.com audience로 제한합니다. [OIDC 조건](https://docs.github.com/en/actions/reference/security/oidc#immutable-subject-claims)을 확인하고 [예시 권한](iam/github-release-permissions.json)의 자리표시자를 실제 팀 ARN으로 바꿉니다.
3. [lab.env.example](lab.env.example)의 AWS 값을 Repository variables로 등록하고 ECS_DEPLOY_ROLE_ARN을 추가합니다. 고정된 환경과 Role 검증이 끝나면 ECS_LAB_DEPLOY_ENABLED=true로 설정합니다. 비밀번호 원문은 GitHub에 등록하지 않습니다.
4. **Actions → 03 · Manual ECS release → Run workflow**에서 이미 생성한 수동 EC2 또는 Fargate Service만 선택합니다. 워크플로는 기존 Service만 갱신합니다. ALB 허용 CIDR에서 /version을 확인합니다.

직전 정상 Task Definition ARN을 저장해 두면 서비스 업데이트 시 그 ARN을 지정해 실습용 복구가 가능합니다. 서비스가 롤백으로 안정화해도, 요청했던 새 ARN과 달라졌으면 스크립트는 성공으로 처리하지 않습니다.

### 정리

팀 수동 환경은 **ECS Services → ECS 호스트 용량/클러스터 → ALB·대상 그룹 → 필요 없는 DB EC2 → NAT·EIP → 서브넷/VPC** 순서로 정리합니다. ECR·Secret은 다른 실습에서 더 쓰지 않는지 확인합니다. NAT, ALB, EC2에는 비용이 발생할 수 있으므로 수업을 종료하기 전에 각 팀의 자원 상태를 확인합니다.
