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

### 시작 전 점검

- AWS 콘솔 오른쪽 위에서 실습 계정과 리전을 확인합니다. 예시는 **서울(ap-northeast-2)**입니다. 아래에서 만드는 VPC, EC2, ALB, ECS, CloudWatch, Secrets Manager, RDS는 같은 리전에서 작업합니다.
- 로컬 PC에서 Git, Bash, Python 3를 준비합니다. 실습 2B의 사설 RDS는 AWS 콘솔에서 만든 뒤 CloudShell에서 초기화합니다. Terraform 1.12는 실습 4에서 사용합니다.

### 1. VPC, ALB, ECS 구성

여기까지 끝나면 ECS가 앱을 실행할 EC2 호스트가 준비됩니다. 이후 [실습 1](README.md#1-내-ecr에-이미지를-올리고-ecs-on-ec2에-배포)에서 이미지를 올리고 앱을 배포합니다.

#### VPC와 서브넷 만들기

VPC는 실습에서 쓸 AWS 네트워크입니다. 가용 영역(AZ) 두 곳에 공개·사설 서브넷을 하나씩 만듭니다. ALB는 공개 서브넷 두 곳에 연결하고, ECS와 데이터베이스는 사설 서브넷을 공유합니다.

1. **VPC → Your VPCs → Create VPC**에서 **Resources to create → VPC and more**를 선택합니다.
2. 아래 값을 넣습니다. **Customize subnets CIDR blocks**를 펼치면 서브넷의 IPv4 범위를 지정할 수 있습니다.

   | 화면 항목 | 입력 |
   |---|---|
   | Name tag auto-generation | `sesac-d3` |
   | IPv4 CIDR block | `10.60.0.0/16` |
   | Number of Availability Zones | 2 |
   | Number of public subnets | 2. 예시 범위 `10.60.0.0/24`, `10.60.1.0/24` |
   | Number of private subnets | 2. 예시 범위 `10.60.16.0/24`, `10.60.17.0/24` |
   | NAT gateways | **In 1 AZ**. 유형 선택이 보이면 **Zonal** |
   | VPC endpoints | **None** |
   | DNS options | **Enable DNS hostnames**, **Enable DNS resolution** 모두 켜기 |

3. **Preview**에서 공개 2개, 사설 2개, NAT 게이트웨이 1개를 확인하고 **Create VPC**를 누릅니다. NAT는 사설 서브넷의 리소스가 ECR이나 패키지 저장소에 접속하는 데 사용합니다.
4. 생성 후 아래 절차에서 서브넷별 라우팅 테이블과 NAT 상태를 확인합니다. [AWS VPC 생성 안내](https://docs.aws.amazon.com/vpc/latest/userguide/create-vpc.html)

#### 라우팅 테이블 확인하고 바로잡기

**VPC → Subnets**에서 이 실습 VPC의 서브넷을 하나씩 선택하고 아래쪽 **Route table(라우팅 테이블)** 탭을 엽니다. 각 서브넷에 실제로 적용된 테이블의 `0.0.0.0/0` 행이 다음과 같아야 합니다.

| 서브넷 | `0.0.0.0/0`의 대상 |
|---|---|
| 공개 서브넷 두 개 | 실습 VPC에 연결된 인터넷 게이트웨이(`igw-…`) |
| 사설 서브넷 두 개 | 같은 실습용 NAT 게이트웨이(`nat-…`) |

두 경로가 모두 `Active`이고 **VPC → NAT gateways**에서 같은 `nat-…`가 **Public**, **Available**이며 공개 서브넷에 있으면 완료입니다. `내 VPC의 CIDR → local` 행은 VPC 내부 통신에 쓰이므로 그대로 둡니다.

**경로나 서브넷 연결이 다르면** 기존 VPC 안에서 다음 순서로 고칩니다.

1. **VPC → Internet gateways**에서 실습 VPC에 붙은 `igw-…`를 확인합니다. 없으면 **Create internet gateway → Actions → Attach to VPC**에서 실습 VPC에 연결합니다.
2. **VPC → Route tables**에서 실습 VPC의 공개용 테이블을 고릅니다. 공개·사설 서브넷이 같은 테이블을 쓰거나 공개용 테이블이 없다면 **Create route table**에서 실습 VPC를 선택해 `sesac-d3-public` 테이블을 만듭니다. **Routes → Edit routes**에서 `0.0.0.0/0`의 대상을 **Internet Gateway → `igw-…`**로 지정하고 저장합니다. 행이 없다면 **Add route**로 추가합니다. 이어 **Subnet associations → Edit subnet associations**에서 공개 서브넷 두 개를 선택하고 저장합니다.
3. **VPC → NAT gateways**에서 실습 VPC의 기존 **Public NAT**를 확인합니다. 없다면 **Create NAT gateway**에서 **Zonal** 유형이 보일 경우 선택하고, 공개 서브넷 한 곳·**Public**·Elastic IP를 지정해 하나를 만듭니다. 상태가 `Available`이 되면 NAT ID를 확인합니다.
4. **VPC → Route tables**에서 실습 VPC의 사설용 테이블을 고릅니다. 사설용 테이블이 없다면 **Create route table**에서 같은 VPC에 `sesac-d3-private`을 만듭니다. **Routes → Edit routes**에서 `0.0.0.0/0`의 대상을 **NAT Gateway → `nat-…`**로 지정하고 저장합니다. **Subnet associations → Edit subnet associations**에서 사설 서브넷 두 개를 선택하고 저장합니다.
5. EC2를 이미 띄웠다면 **EC2 → 내 ECS 호스트 → Networking → Subnet ID**로 들어가 **Route table** 탭에서 `0.0.0.0/0 → nat-…`가 적용됐는지 확인합니다.

[AWS 라우팅 테이블 편집과 연결](https://docs.aws.amazon.com/vpc/latest/userguide/WorkWithRouteTables.html), [NAT 생성](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-working-with.html)

#### 보안 그룹 만들기

보안 그룹(SG)은 리소스의 접속을 허용하는 방화벽입니다. **VPC → Security groups → Create security group**에서 아래 순서로 하나씩 만듭니다. 각 그룹에 이름과 설명을 넣고 **VPC**에서 방금 만든 VPC를 선택하세요.

| 이름 예시 | 인바운드 규칙 |
|---|---|
| `sesac-d3-alb` | **HTTP 80**과 **Custom TCP 8080** 두 줄. 각각 **Source → My IP** |
| `sesac-d3-task` | **Custom TCP 8080**, **Source → Custom**에서 `sesac-d3-alb` 보안 그룹 선택 |
| `sesac-d3-ecs-host` | 규칙 추가 없이 생성 |
| `sesac-d3-db-ec2` | **PostgreSQL 5432**, 출발지는 `sesac-d3-task` 보안 그룹 |
| `sesac-d3-rds` | **PostgreSQL 5432**, 출발지는 `sesac-d3-task` 보안 그룹 |

1. 처음 생성할 때 아웃바운드는 기본값으로 둡니다. 다섯 그룹을 만든 뒤 `sesac-d3-alb`를 열어 **Outbound rules → Edit outbound rules**를 누릅니다.
2. ALB의 기존 아웃바운드 규칙을 지우고 **Custom TCP 8080**, **Destination → Custom → `sesac-d3-task` 보안 그룹**을 추가해 저장합니다.
3. **Inbound rules**에서 Task의 8080은 ALB 그룹, 두 DB의 5432는 Task 그룹에서 허용되는지 확인합니다. SSH 접속은 Session Manager를 사용합니다. [AWS 보안 그룹 생성 안내](https://docs.aws.amazon.com/vpc/latest/userguide/creating-security-groups.html)

#### 대상 그룹과 ALB 만들기

대상 그룹은 ALB가 요청을 전달할 앱의 목록입니다. 실습 1의 ECS on EC2와 실습 3의 Fargate를 같은 ALB에서 비교할 수 있도록 앱별로 하나씩 만듭니다.

1. **EC2 → Load Balancing → Target Groups → Create target group**을 엽니다. 대상 유형은 **IP addresses**, 이름은 `sesac-d3-ec2`로 정합니다. **Protocol HTTP**, **Port 8080**, **IP address type IPv4**, **VPC는 내 실습 VPC**를 선택합니다.
2. **Health checks**는 **HTTP**, 경로는 `/health`, 정상 코드는 `200`입니다. **Next → Register targets**에서는 대상을 추가하지 않고 **Create target group**을 누릅니다. 나중에 ECS Service가 Task의 IP를 등록합니다.
3. 같은 설정으로 이름만 `sesac-d3-fargate`로 바꿔 대상 그룹을 하나 더 만듭니다.
4. **EC2 → Load Balancers → Create load balancer → Application Load Balancer → Create**를 엽니다. 이름은 `sesac-d3-alb`, **Scheme → Internet-facing**, **IP address type → IPv4**를 선택합니다.
5. **Network mapping**에서 내 실습 VPC와 각 AZ의 **공개 서브넷**을 하나씩 선택합니다. **Security groups**에는 `sesac-d3-alb`를 선택하고, 미리 선택된 기본 그룹이 있다면 선택을 해제합니다.
6. **Listeners and routing**에서 **HTTP 80 → Forward to `sesac-d3-ec2`**를 설정합니다. **Add listener**로 **HTTP 8080 → Forward to `sesac-d3-fargate`**를 추가합니다. 이어 **Create load balancer**를 누릅니다.
7. ALB 상태가 `Active`이고 **Listeners and rules**에 두 리스너가 보이면 완료입니다. 대상 그룹은 앱을 배포하면 대상이 채워집니다. [대상 그룹 생성](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/create-target-group.html), [ALB 생성](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/create-application-load-balancer.html)

#### 앱 DB 비밀번호 저장하기

1. **Secrets Manager → 새 보안 암호 저장(Store a new secret)**에서 **다른 유형의 보안 암호(Other type of secret)**를 선택합니다.
2. 같은 화면 아래의 **일반 텍스트(Plaintext)** 탭에 비밀번호만 넣습니다. 로컬 터미널에서 아래 명령으로 실습 비밀번호를 생성할 수 있습니다.

   ~~~bash
   openssl rand -hex 24
   ~~~

3. **Encryption key**는 `aws/secretsmanager`를 선택합니다. **Next**를 누르고 이름을 `sesac-d3-app-db`처럼 정합니다. 자동 교체는 끈 상태에서 **Next → Store**를 누릅니다. Secrets Manager 목록에 만든 이름이 보이면 완료입니다. [AWS 보안 암호 생성 안내](https://docs.aws.amazon.com/ko_kr/secretsmanager/latest/userguide/create_secret.html)

#### CloudWatch 로그 그룹 만들기

1. **CloudWatch → 로그 관리(Log Management)**에서 **로그 그룹** 목록을 열고 **로그 그룹 생성(Create log group)**을 누릅니다. 생성 버튼이 안 보이면 **작업(Actions)** 메뉴를 엽니다.
2. 이름은 `/sesac/day3/app`처럼 정하고 보존 기간은 **7일**을 선택합니다. **생성**을 누른 뒤 목록에 만든 이름이 보이면 완료입니다. [AWS 로그 그룹 생성 안내](https://docs.aws.amazon.com/ko_kr/AmazonCloudWatch/latest/logs/Working-with-log-groups-and-streams.html)

#### ECS 호스트용 IAM 역할 만들기

1. **IAM → Roles → Create role**을 엽니다. **Trusted entity type → AWS service**, **Service or use case → EC2**, **Use case → EC2**를 선택하고 **Next**를 누릅니다.
2. **Add permissions**에서 `AmazonEC2ContainerServiceforEC2Role`과 `AmazonSSMManagedInstanceCore`를 각각 검색해 선택합니다. **Next**에서 이름을 `sesac-d3-ecs-host`로 정하고 **Create role**을 누릅니다.
3. 역할을 열어 **Permissions**에 두 정책이 보이면 완료입니다. ECS 클러스터 생성 화면의 **EC2 instance role**에서 이 역할을 선택합니다. [AWS ECS 호스트 역할 안내](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/instance_IAM_role.html)

#### Task Execution Role 만들기

**Task Execution Role**은 ECS가 컨테이너를 띄울 때 사용하는 IAM 역할입니다. ECR에서 이미지를 가져오고, CloudWatch에 로그를 보내고, Secrets Manager에서 앱 DB 비밀번호를 읽을 수 있게 합니다.

1. **AWS 콘솔 → IAM → Roles → Create role**을 엽니다. **Trusted entity type**에서 **AWS service**, **Service or use case**에서 **Elastic Container Service → Elastic Container Service Task**를 선택합니다.
2. **Add permissions**에서 `AmazonECSTaskExecutionRolePolicy`를 찾아 선택합니다. **Next**를 누르고 역할 이름을 `sesac-d3-task-exec`처럼 정한 뒤 **Create role**을 누릅니다.
3. 방금 만든 역할을 열어 **Permissions → Add permissions → Create inline policy → JSON**을 선택합니다. Secrets Manager에서 앞서 만든 앱 Secret을 열고 **Secret ARN**(AWS 리소스 식별자)을 복사합니다. 아래 JSON의 `Resource`에 복사한 ARN을 넣습니다. **Next**를 누르고 정책 이름을 `ReadAppDbSecret`으로 정한 뒤 **Create policy**를 누릅니다.

   ```json
   {
     "Version": "2012-10-17",
     "Statement": [
       {
         "Effect": "Allow",
         "Action": "secretsmanager:GetSecretValue",
         "Resource": "<앱 Secret ARN>"
       }
     ]
   }
   ```

4. **Permissions** 목록에 `AmazonECSTaskExecutionRolePolicy`와 `ReadAppDbSecret`이 모두 보이면 완료입니다.

[AWS 공식 안내](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task_execution_IAM_role.html#task-execution-role-creating)

#### ECS 콘솔에서 클러스터와 EC2 호스트 함께 만들기

1. **ECS → Clusters → Create cluster**에서 이름을 `sesac-d3`처럼 정합니다. 생성 화면의 **Infrastructure(인프라)**를 펼치고 **Fargate and Self-managed instances(Fargate 및 자체 관리형 인스턴스)**를 선택합니다. 인프라 유형이 체크박스로 표시되는 화면에서는 **AWS Fargate**를 유지하고 **Amazon EC2 instances**를 선택합니다.
2. **Auto Scaling group (ASG) → Create new group**을 선택하고 아래 값을 넣습니다. Auto Scaling 그룹은 여기서 지정한 EC2 호스트 수를 유지합니다.

   | 화면 항목 | 입력 |
   |---|---|
   | Provisioning model | **On-demand** |
   | Container instance AMI / Operating system and architecture | ECS 콘솔 목록에서 **Amazon Linux 2023, x86_64** 선택 |
   | EC2 instance type | `t3.medium` |
   | EC2 instance role | 앞에서 만든 `sesac-d3-ecs-host` |
   | Capacity | **Minimum 1, Maximum 1**. **Desired**가 표시되면 **1** |
   | SSH key pair | 키 페어 없이 진행 |

3. **Networking for Amazon EC2 instances**에서 앞서 만든 실습 VPC와 **사설 서브넷 하나**를 선택합니다. **Security group → Use an existing security group**에서 `sesac-d3-ecs-host`를 고릅니다. **Auto-assign public IP**는 **Use subnet setting**을 선택합니다. 사설 서브넷에는 공인 IP 자동 할당이 꺼져 있어야 합니다.
4. **Create**를 누릅니다. ECS가 선택한 목록의 ECS 최적화 이미지를 사용해 EC2를 띄우고 클러스터에 등록합니다. **ECS → Clusters → 내 클러스터 → Infrastructure → Container instances**에 EC2가 한 대 보이고, 상태가 `ACTIVE`이면 완료입니다. 생성 화면에 오류가 뜨면 **CloudFormation → Stacks → 해당 클러스터를 만든 스택 → Events**에서 실패한 리소스와 이유를 확인합니다. [AWS 콘솔에서 클러스터와 EC2 생성](https://docs.aws.amazon.com/ko_kr/AmazonECS/latest/developerguide/create-ec2-cluster-console-v2.html)

이제 [README의 로컬 설정과 첫 배포](README.md#시작-전--개인-실습-계정과-도구-확인)로 돌아갑니다.

### 2A. PostgreSQL EC2 준비

1. **IAM → Roles → Create role**에서 **AWS service → EC2 → EC2**를 선택합니다. **Add permissions**에서 `AmazonSSMManagedInstanceCore`를 붙이고 이름을 `sesac-d3-db-ec2`로 정해 생성합니다.
2. 이 역할의 **Permissions → Add permissions → Create inline policy → JSON**에서 [Task Execution Role 단계의 Secret 읽기 정책](#task-execution-role-만들기)과 같은 JSON을 붙입니다. `Resource`에 앞서 만든 앱 Secret ARN을 넣고, 정책 이름은 `ReadAppDbSecret`으로 저장합니다.
3. [실습 2A에서 PostgreSQL EC2를 만듭니다](README.md#2a-내-사설-서브넷에-postgresql-ec2-만들기). Network settings에서는 ECS 호스트와 같은 사설 서브넷과 `sesac-d3-db-ec2` 보안 그룹을, Advanced details에서는 방금 만든 DB EC2 인스턴스 프로파일을 선택합니다.

### 2B. 내 RDS PostgreSQL 생성과 초기화

#### DB 서브넷 그룹 만들기

1. **RDS → Subnet groups → Create DB subnet group**을 엽니다. 이름은 `sesac-d3-db`, 설명은 `Day 3 lab`, **VPC**는 내 실습 VPC를 선택합니다.
2. **Add subnets**에서 두 AZ와 앞에서 만든 **사설 서브넷 두 개**를 선택합니다. **Create**를 누르고 상세 화면에서 두 서브넷의 ID와 AZ를 확인합니다. RDS는 이 그룹에서 한 AZ를 골라 실행합니다.

#### RDS 인스턴스 만들기

1. **RDS → Databases → Create database**에서 **Standard create**를 선택합니다.
2. 화면을 아래로 내려 다음 값을 선택합니다.

   | 화면 항목 | 입력 |
   |---|---|
   | Engine options | **PostgreSQL**, 버전 **16.x** |
   | Templates / Availability and durability | **Dev/Test** 등 실습용 템플릿, **Single-AZ DB instance** |
   | Settings | DB instance identifier `sesac-d3-postgres`, Master username `sesac_admin` |
   | Credentials management | **Manage master credentials in AWS Secrets Manager** |
   | Instance configuration / Storage | 예시 `db.t4g.micro`, **General Purpose SSD (gp3)** 20 GiB |
   | Connectivity | **Don't connect to an EC2 compute resource**, 내 실습 VPC, DB 서브넷 그룹 `sesac-d3-db` |
   | Public access / VPC security group / Database port | **No**, **Choose existing → `sesac-d3-rds`**, **5432**. 기본 그룹이 선택되어 있으면 해제 |
   | Additional configuration → Database options | **Initial database name**에 `sesac_lab` 입력 |

3. **Create database**를 누른 뒤 **Databases**에서 상태가 `Available`이 될 때까지 기다립니다. [RDS 생성](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_CreateDBInstance.html), [RDS 관리형 비밀번호](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-secrets-manager.html)

#### CloudShell로 RDS 초기화하기

**CloudShell**은 AWS 콘솔에서 여는 브라우저 터미널입니다. 실습 VPC 안에 CloudShell 환경을 만들어 사설 RDS에 직접 연결합니다. `psql`은 PostgreSQL에 SQL을 보내는 프로그램이며 CloudShell 안에 설치합니다.

1. **RDS → Databases → 내 DB → Connectivity & security**에서 **Endpoint**를 복사합니다. 아래 CloudShell 명령에서 같은 주소를 사용하고, ECS에 연결할 때 쓸 로컬 `labs/03-ecs/.env`의 `RDS_ENDPOINT=` 뒤에도 이 주소를 넣습니다.
2. **VPC → Security groups → Create security group**에서 실습 VPC를 선택해 `sesac-d3-cloudshell` 그룹을 만듭니다. 인바운드 규칙은 비워 두고 기본 아웃바운드 규칙을 둡니다. 이어서 **`sesac-d3-rds` → Inbound rules → Edit inbound rules → Add rule**에서 **PostgreSQL (TCP 5432)**, **Source → Custom → `sesac-d3-cloudshell`**을 추가하고 저장합니다. 기존 `sesac-d3-task` 규칙은 앱이 계속 사용합니다.
3. 실습 리전의 AWS 콘솔에서 **CloudShell**을 열고 **+ → Create VPC environment**를 선택합니다. 이름은 `sesac-d3-rds-init`, VPC는 실습 VPC, 서브넷은 NAT 경로가 있는 실습 **사설 서브넷 한 곳**, 보안 그룹은 `sesac-d3-cloudshell`을 선택합니다. **Create**를 누른 뒤 새 환경 탭의 터미널을 사용합니다. [CloudShell VPC 환경 생성](https://docs.aws.amazon.com/cloudshell/latest/userguide/creating-vpc-environment.html)
4. **CloudShell**에서 아래 명령을 실행합니다. `PGHOST`에는 1번에서 복사한 주소를 넣습니다.

   ~~~bash
   sudo dnf install -y postgresql16
   curl -fsSLo "$HOME/rds-ca-bundle.pem" https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem

   export PGHOST='<내 RDS Endpoint>' PGPORT=5432 PGDATABASE=sesac_lab
   export PGSSLMODE=verify-full PGSSLROOTCERT="$HOME/rds-ca-bundle.pem" PGCONNECT_TIMEOUT=5
   ~~~

5. **RDS → Databases → 내 DB → Configuration → Master Credentials ARN**에서 관리자 Secret을 엽니다. 필요하면 ARN으로 **Secrets Manager**에서 해당 Secret을 찾습니다. **Retrieve secret value(보안 암호 값 검색)**를 눌러 `password` 값을 확인합니다. **CloudShell**에서 아래 명령을 실행한 뒤 비밀번호 입력창에 이 값을 넣습니다. 접속하면 `sesac_lab=>`이 표시됩니다.

   ~~~bash
   psql -X -U sesac_admin -W
   ~~~

6. **`psql`**에 아래를 붙여 넣습니다. 이어서 뜨는 두 비밀번호 입력창에는 **2A에서 사용한 앱 Secret의 일반 텍스트 값**을 넣습니다. 이 Secret은 ECS의 `DB_SECRET_ARN`에 지정한 것입니다. 비밀번호는 입력할 때 화면에 표시되지 않습니다.

   ~~~sql
   SET password_encryption = 'scram-sha-256';
   SELECT 'CREATE ROLE sesac_app LOGIN'
   WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'sesac_app')\gexec
   \password sesac_app
   ~~~

7. [공통 `schema.sql`](../01-ec2/postgres/schema.sql)을 열어 파일 전체를 복사하고 같은 **`psql`**에 붙여 넣습니다. `CREATE TABLE`과 `GRANT`가 표시되면 `\q`를 입력해 CloudShell로 돌아갑니다. 아래 명령을 실행하고 앱 Secret 값을 한 번 더 입력합니다. 새 DB에서 `count`가 `0`이면 앱 계정으로 접속해 테이블을 읽은 것입니다.

   ~~~bash
   psql -X -U sesac_app -W -c 'SELECT count(*) FROM public.infra_messages;'
   ~~~

8. **CloudShell → Actions → Delete**에서 `sesac-d3-rds-init` 환경을 삭제합니다. **VPC → Security groups → `sesac-d3-rds` → Inbound rules**에서 `sesac-d3-cloudshell`에서 오는 임시 규칙을 제거하고, `sesac-d3-cloudshell` 보안 그룹을 삭제합니다. [실습 2B의 ECS Service 갱신](README.md#2b-같은-ecs-service를-내-rds로-전환)으로 돌아갑니다.

`dnf`나 인증서 다운로드가 실패하면 CloudShell이 선택한 사설 서브넷의 NAT 경로를 확인합니다. `psql` 연결 시간이 초과되면 CloudShell과 RDS가 같은 VPC에 있고 `sesac-d3-rds`가 CloudShell 그룹에서 오는 5432를 허용하는지 확인합니다. [AWS의 CloudShell에서 사설 PostgreSQL 연결 실습](https://docs.aws.amazon.com/ko_kr/hands-on/latest/connect-to-private-amazon-rds-for-postgresql-from-aws-cloudshell/connect-to-private-amazon-rds-postgresql-database-using-aws-cloudshell.html), [RDS TLS 인증서](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/UsingWithRDS.SSL.html)

### 무중단 배포 비교와 롤링 관찰

2B에서 RDS 연결을 확인한 뒤 [Actions 연결](automation.md)과 [롤링 관찰](rolling.md)을 약 25분 진행합니다. 목표 Task 1개, 최소 100%, 최대 200%와 두 Task를 띄울 EC2 여유 자원·서브넷 IP를 미리 확인합니다.

ALB 80에서 연속 응답을 관찰하면서 내 저장소 main에 인사말 변경을 반영합니다. 새 리비전이 같은 RDS 설정을 유지하고 이미지 주소를 바꾸는지 확인합니다. 이전 리비전은 복구에 사용합니다. Actions 실행 Summary의 이미지 주소를 3단계 Fargate 실습에서 재사용합니다. 블루그린·카나리는 같은 위치에서 요청 전환 방식을 비교합니다.

### 3. Fargate에 같은 앱 배포하기

[실습 3](README.md#3-fargate에서-같은-이미지와-rds-사용)에서 같은 클러스터에 Fargate Service를 만듭니다. 네트워크는 기존 사설 서브넷과 Task 보안 그룹을 선택하고, ALB 항목은 **HTTP 8080 리스너와 Fargate용 대상 그룹**을 선택합니다. 브라우저에서 ALB의 80번과 8080번을 열었을 때 같은 앱 버전과 RDS 메시지가 보이면 완료입니다.

### 4. Terraform 모의 계획 운영

전원 실습에서 [학생 안내의 모의 계획](README.md#4-terraform-모의-계획-비교--전원)을 실행합니다. IAM 자격 증명이나 AWS 리소스 생성 권한 없이 `terraform test -verbose`로 두 계획을 읽습니다. 초기화 계획은 Task 0과 임시 DB 규칙, 서비스 계획은 Task 1과 해당 규칙 없음이 확인돼야 합니다.

[Terraform 실제 적용](terraform/README.md)은 선택입니다. 새 VPC·NAT·ALB·ECS 호스트·RDS의 비용과 용량, 생성과 삭제 권한, 정리 시간을 확보한 개인 실습 계정에서만 수행합니다. 두 번의 적용 사이에 새 RDS를 초기화하므로 내 SSM 터널과 두 Secret 권한을 확인합니다. 별도 Terraform 스택을 먼저 제거하고, 참조 중인 ECR 이미지와 앱 Secret은 이후 정리합니다.

### 정리

1. [README의 실습 종료 1~4번](README.md#실습-종료--내-리소스-정리)을 먼저 완료합니다. 선택 Terraform 스택, GitHub 배포 설정, ECS Service, DB EC2와 실습용 ECR을 정리하는 순서입니다.
2. **ECS → Clusters → 내 클러스터 → Delete cluster**를 누릅니다. 삭제 확인 화면에서 함께 생성된 스택을 확인하고 진행합니다. **EC2 → Auto Scaling Groups**와 **Instances**에서 이 클러스터의 그룹과 호스트가 정리됐는지 확인합니다. 생성 스택이 남아 있으면 **CloudFormation → Stacks → 해당 클러스터 스택 → Delete**로 정리합니다. [AWS 클러스터 삭제 안내](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/delete_cluster-new-console.html)
3. **EC2 → Load Balancers**에서 실습 ALB를 삭제하고, **Target Groups**에서 EC2용과 Fargate용 대상 그룹을 삭제합니다.
4. **RDS → Databases**에서 실습 DB를 선택하고 **Actions → Delete**를 누릅니다. 삭제 보호가 켜져 있으면 먼저 **Modify**에서 끕니다. 보존할 데이터가 있는지 확인하고 최종 스냅샷과 백업 보존 여부를 선택합니다. DB가 삭제되면 **Subnet groups**에서 실습 서브넷 그룹을 삭제하고, **Snapshots**에서 보존할 필요가 없는 실습 스냅샷을 정리합니다. [RDS 삭제 안내](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_DeleteInstance.html)
5. **VPC → NAT gateways**에서 실습 NAT를 선택해 **Actions → Delete NAT gateway**를 누릅니다. 상태가 `Deleted`이면 **Elastic IP addresses**에서 NAT가 쓰던 주소를 선택하고 **Actions → Release Elastic IP addresses**를 누릅니다. 그 다음 **Your VPCs → 내 실습 VPC → Actions → Delete VPC**를 선택합니다. 화면에 표시된 서브넷, 라우팅 테이블, 보안 그룹이 모두 실습 리소스인지 확인하고 삭제합니다. [NAT 삭제 안내](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-working-with.html), [VPC 삭제 안내](https://docs.aws.amazon.com/vpc/latest/userguide/delete-vpc.html)
6. **Secrets Manager**에서 실습 앱 Secret을 삭제 예약하고, **CloudWatch → 로그 관리 → 로그 그룹**에서 실습 로그 그룹을 삭제합니다. **IAM → Users → 배포 사용자 → Security credentials**에서 실습 액세스 키를 삭제한 뒤 사용자를 삭제합니다. **IAM → Roles**에서 이 실습에서 만든 역할을 삭제합니다.
7. 실습에 사용한 리전에서 EC2 인스턴스·볼륨, ALB, RDS, NAT, Elastic IP 목록을 열어 과금 중인 실습 리소스가 남지 않았는지 확인합니다.
