# 3회차 · 내 AWS 환경에서 ECS on EC2, RDS, Fargate 실습

각자의 AWS 계정에서 2회차의 Spring 앱을 실행합니다. **AWS 콘솔**에서 ECS를 구성하고, **GitHub Actions**로 첫 이미지를 게시하고, **로컬 PC**에서는 콘솔에 넣을 설정을 준비합니다. 2B부터는 Actions가 기존 Service의 버전도 갱신합니다. ECS의 **Task**는 실행 중인 컨테이너 작업이고, **Service**는 원하는 Task 수를 유지합니다.

| 순서 | 실습 | 다음으로 넘어가는 기준 |
|---|---|---|
| [1](#1-내-ecr에-이미지를-올리고-ecs-on-ec2에-배포) | ECR에 이미지 업로드 → ECS on EC2 배포 | ALB의 80번 포트에서 화면이 열림 |
| [2A](#2a-내-사설-서브넷에-postgresql-ec2-만들기) | 별도 PostgreSQL EC2 연결 | EC2 DB에 메시지 저장·조회 |
| [2B](#2b-같은-ecs-service를-내-rds로-전환) | 같은 ECS Service를 내 RDS에 연결 | RDS에 새 메시지 저장·조회 |
| [2B 롤링](#2b-관찰--ecs-on-ec2-롤링-배포) | Actions로 ECS on EC2의 앱 버전 갱신 | Task 교체 중 요청을 관찰하고 기존 RDS 메시지 확인 |
| [3](#3-fargate에서-같은-이미지와-rds-사용) | 롤링에서 배포한 이미지로 Fargate 실행 | ALB 8080에서도 같은 앱 버전과 RDS 메시지가 보임 |
| [4](#4-terraform-모의-계획-비교--전원) | Terraform 모의 계획 두 개 비교 | Task 수와 임시 DB 연결 규칙이 달라짐 |

### 시작 전 · 개인 실습 계정과 도구 확인

3회차 실습 저장소의 **루트**에서 시작합니다. 수업용 코드와 워크플로를 가져온 내 GitHub 저장소의 기본 브랜치는 `main`으로 둡니다. 로컬 PC에 Git, Bash, Python 3가 필요합니다. 첫 이미지 게시와 배포에 사용할 AWS CLI는 GitHub Actions에서 실행됩니다. 2B의 RDS 초기화는 AWS 콘솔의 CloudShell에서 진행합니다. Terraform은 4에서 사용합니다. 로컬 명령은 같은 **Bash 터미널**에서 실행합니다. AWS 작업은 내 계정과 실습에 사용할 리전에서 진행합니다.

1. **AWS 콘솔**에서 내 계정 ID와 리전을 확인한 뒤 [실습 환경 만들기](instructor.md#1-vpc-alb-ecs-구성)를 따라 VPC, ALB, IAM 역할과 앱 Secret을 만듭니다. [ECS 클러스터와 EC2 호스트](instructor.md#ecs-콘솔에서-클러스터와-ec2-호스트-함께-만들기)는 ECS 콘솔에서 함께 만듭니다.
2. **로컬 PC**에서 아래 명령을 실행해 `labs/03-ecs/.env`를 준비합니다. 같은 파일이 있으면 그대로 사용합니다. [환경 변수 예제](lab.env.example)

   ~~~bash
   python3 --version
   if [ ! -f labs/03-ecs/.env ]; then
     cp labs/03-ecs/lab.env.example labs/03-ecs/.env
   fi
   ~~~

3. `labs/03-ecs/.env`의 예시 값을 아래 표에 따라 바꿉니다. DB 연결값은 2A와 2B에서 채웁니다.

   | 설정 | 넣을 값 |
   |---|---|
   | `LAB_ACCOUNT_ID`, `AWS_REGION` | AWS 콘솔의 내 계정 ID와 리전 코드(서울은 `ap-northeast-2`) |
   | `ALB_DNS` | **EC2 → Load Balancers → 내 ALB → Details**의 **DNS name**. 호스트 이름만 복사 |
   | `ECS_CLUSTER` | **ECS → Clusters**에 표시된 내 클러스터 이름 |
   | `TASK_EXECUTION_ROLE_ARN` | **IAM → Roles → Task Execution Role** 상세 화면의 **ARN** |
   | `LOG_GROUP` | **CloudWatch → 로그 관리 → 로그 그룹**에서 만든 이름(예: `/sesac/day3/app`) |
   | `APP_SUBNET_IDS`, `APP_TASK_SG` | **VPC → Subnets**의 사설 서브넷 ID 두 개(공백 없이 쉼표로 구분), **Security groups**의 `sesac-d3-task` ID |
   | `EC2_TARGET_GROUP_ARN`, `FARGATE_TARGET_GROUP_ARN` | **EC2 → Target Groups**에서 각 대상 그룹을 열어 **ARN** 복사 |
   | `VPC_CIDR` | **VPC → Your VPCs → 내 VPC**의 IPv4 CIDR. 안내대로 만들었다면 `10.60.0.0/16` |
   | `ECR_REPOSITORY`, `EC2_SERVICE`, `FARGATE_SERVICE` | 다음 단계에서 만들 저장소와 두 Service의 이름. 예시 이름을 써도 됩니다. |

4. **로컬 터미널**에서 설정을 읽습니다.

   ~~~bash
   set -a
   source labs/03-ecs/.env
   set +a
   LAB=labs/03-ecs/scripts
   ~~~

### 1. 내 ECR에 이미지를 올리고 ECS on EC2에 배포

**ECR**은 컨테이너 이미지 저장소입니다. **AWS 콘솔 → Amazon ECR → Private repositories → Create repository**에서 `ECR_REPOSITORY` 이름으로 생성하고, 같은 커밋 태그가 덮어써지지 않도록 **Tag immutability → Immutable**을 선택합니다.

[GitHub에서 첫 이미지를 게시](automation.md#1-첫-이미지를-ecr에-게시)하고 실행 Summary의 `Image:` 주소를 복사합니다. **로컬 PC**에서 아래에 붙여넣고 **Task Definition**(이미지, 포트, 역할 등을 담은 실행 설정) JSON을 출력합니다. 주소의 **digest**는 이미지 내용을 식별하는 값입니다.

~~~bash
export IMAGE_URI='<1단계 Actions Summary의 이미지 digest 주소>'
TASK_FAMILY="$ECS_CLUSTER-ec2" python3 "$LAB/render.py" task ec2 stateless
~~~

위 JSON을 사용해 [ECS 콘솔에서 Task Definition과 EC2 Service 만들기](ecs-console.md#1-task-definition-등록)를 진행합니다. **ECS 콘솔**에서 Task 한 개가 `Running`인지 확인합니다. **브라우저**에서 `http://<ALB_DNS 값>`을 열어 화면과 `/health`의 `UP`을 확인합니다. **ALB**는 브라우저의 HTTP 요청을 앱에 전달하는 로드 밸런서입니다.

### 2A. 내 사설 서브넷에 PostgreSQL EC2 만들기

[DB EC2용 IAM 역할을 먼저 만듭니다](instructor.md#2a-postgresql-ec2-준비).

1. **AWS 콘솔 → Secrets Manager**에서 앞서 만든 앱 Secret을 열고 **Secret ARN**을 복사합니다. 로컬 `labs/03-ecs/.env`에서 `DB_SECRET_ARN=` 뒤의 예시 값을 복사한 ARN으로 바꿉니다. **로컬 터미널**에서 `.env`를 다시 읽고 EC2 부팅 스크립트(**User Data**)를 생성합니다. EC2는 부팅할 때 이 ARN으로 앱 비밀번호를 읽습니다. [User Data 생성기](scripts/render.py) · [PostgreSQL 부팅 스크립트](scripts/postgres-user-data.sh.in) · [공통 메시지 스키마](../01-ec2/postgres/schema.sql)

   ~~~bash
   set -a
   source labs/03-ecs/.env
   set +a
   python3 "$LAB/render.py" db-user-data > /tmp/db-init.sh
   ~~~

2. **AWS 콘솔 → EC2 → Instances → Launch instances**에서 아래와 같이 설정합니다.

   | 항목 | 설정 |
   |---|---|
   | 이름·AMI | 실습 ID를 포함한 이름 · Amazon Linux 2023 x86_64 |
   | 용량·스토리지 | 예: t3.small · gp3 8 GiB · Delete on termination 켜기 |
   | 네트워크 | **ECS 호스트와 같은 사설 서브넷**, **DB EC2 보안 그룹** · 공인 IP 끄기 |
   | 접속·역할 | 키 페어 없이 생성 · 앞에서 만든 DB IAM 인스턴스 프로파일 |
   | Advanced details → User data | `/tmp/db-init.sh` 내용 붙여넣기 |

3. 상태 검사 통과 후 **AWS 콘솔** 인스턴스 상세의 **Private IPv4 address**를 로컬 `.env`의 `DB_PRIVATE_IP`에 넣습니다. **로컬 PC**에서 설정을 다시 읽고 같은 이미지를 사용하는 Task Definition JSON을 출력합니다.

   ~~~bash
   set -a
   source labs/03-ecs/.env
   set +a
   TASK_FAMILY="$ECS_CLUSTER-ec2" python3 "$LAB/render.py" task ec2 postgres
   ~~~

[ECS 콘솔에서 기존 EC2 Service에 새 리비전 적용](ecs-console.md#3-기존-service-갱신)을 마칩니다. **브라우저**에서 `http://<ALB_DNS 값>`을 다시 열고 **실습 메시지 불러오기**를 누릅니다. 입력칸이 열리면 **EC2 DB용 메시지**를 한 건 저장합니다. 목록에 보이면 성공입니다. 앱은 사설 PostgreSQL EC2의 5432번 포트에 연결합니다.

DB 기동 상태를 확인해야 하면 **AWS 콘솔 → EC2 → 내 DB 인스턴스 → Connect → Session Manager**를 엽니다. **Session Manager**는 Systems Manager에서 인스턴스 셸에 접속하는 기능입니다. **DB EC2 셸**에서 부팅 초기화와 PostgreSQL이 각각 `status: done`, `active`인지 확인합니다.

~~~bash
sudo cloud-init status --wait
sudo systemctl is-active postgresql
~~~

### 2B. 같은 ECS Service를 내 RDS로 전환

**RDS**는 AWS가 백업·패치 등 DB 운영을 맡는 서비스입니다. [내 RDS를 생성하고 콘솔의 CloudShell에서 초기화](instructor.md#2b-내-rds-postgresql-생성과-초기화)한 뒤 **AWS 콘솔 → RDS → Databases**에서 DB가 `Available`, 공개 접근 `No`인지 확인합니다. **Connectivity & security**의 호스트 이름과 `.env`의 `RDS_ENDPOINT`가 같은지 봅니다. 같은 앱 Secret을 사용합니다.

2A에서 사용한 **로컬 Bash 터미널**로 돌아와 저장소 루트에서 아래 명령을 실행합니다. `.env`를 다시 읽어 방금 입력한 `RDS_ENDPOINT`를 반영하고, RDS 연결을 포함한 Task Definition JSON을 출력합니다. 앱은 RDS의 호스트 이름과 TLS 인증서를 검증합니다.

~~~bash
set -a
source labs/03-ecs/.env
set +a
TASK_FAMILY="$ECS_CLUSTER-ec2" python3 "$LAB/render.py" task ec2 rds
~~~

[ECS 콘솔에서 새 리비전](ecs-console.md#3-기존-service-갱신)을 적용합니다. **브라우저**에서 `http://<ALB_DNS 값>`을 새로고침하고 **실습 메시지 불러오기**를 누릅니다. 처음 전환했다면 2A 메시지는 이전 DB에 남고 여기에는 나타나지 않습니다. **RDS용 메시지**를 한 건 저장하고 목록에서 확인합니다.

#### 2B 관찰 · ECS on EC2 롤링 배포

[자동배포를 켠](automation.md#2-2b-롤링에서-자동배포-켜기) 뒤 [롤링 관찰](rolling.md)을 진행합니다. `main` 변경에 따라 **같은 RDS를 사용한 채 앱 Task가 교체**되는 과정을 확인합니다.

### 3. Fargate에서 같은 이미지와 RDS 사용

**Fargate**는 AWS가 호스트 용량을 관리하는 컨테이너 실행 방식입니다. 롤링 실습의 Actions 실행 **Summary**에서 `Image:`에 나온 digest 주소를 복사해 **기존 로컬 터미널**의 `IMAGE_URI`에 넣습니다.

~~~bash
export IMAGE_URI='<2B 롤링 실행 Summary의 이미지 digest 주소>'
TASK_FAMILY="$ECS_CLUSTER-fargate" python3 "$LAB/render.py" task fargate rds
~~~

같은 [Task Definition 등록](ecs-console.md#1-task-definition-등록)과 [Service 생성](ecs-console.md#2-service-생성) 절차에서 Fargate 열을 따릅니다. 2B에서 본 롤링 설정을 확인합니다. **브라우저**에서 `http://<ALB_DNS 값>`(80, ECS on EC2)과 `http://<ALB_DNS 값>:8080`(Fargate)을 열고 각각 **실습 메시지 불러오기**를 누릅니다. 두 화면의 앱 버전과 2B에서 만든 **RDS용 메시지**가 일치하면 성공입니다.

[Actions 배포 대상을 Fargate로 바꿉니다](automation.md#3-이후--자동배포-대상을-fargate로-변경). 이후에도 같은 워크플로가 `main`의 변경을 배포합니다.

| 문제가 생긴 곳 | 먼저 확인할 것 |
|---|---|
| 2A DB 기동 실패 | DB EC2 셸의 `sudo journalctl -u cloud-final -n 60 --no-pager` |
| Task가 Pending이거나 종료됨 | ECS Service Events, Task 종료 이유, ECR 이미지와 실행 역할 |
| 브라우저 연결 실패 | 대상 그룹의 `Healthy`, ALB 포트와 내 공인 IP 허용 여부 |
| `/health`가 503 | 앱 로그, DB 호스트 이름·5432 보안 그룹·TLS·앱 계정 |

### 4. Terraform 모의 계획 비교 · 전원

**Terraform**은 인프라를 코드로 정의하고 `plan`으로 바뀔 항목을 보여 줍니다.

#### Terraform 설치

**로컬 PC**에서 [Terraform 1.12.2 공식 다운로드](https://releases.hashicorp.com/terraform/1.12.2/)를 열고 운영체제에 맞는 ZIP을 받습니다. 실습 검증에서 사용하는 버전입니다.

- **macOS**는 Apple Silicon이면 `darwin_arm64`, Intel이면 `darwin_amd64`를 받습니다.
- **Windows**는 64비트 Intel·AMD PC라면 `windows_amd64`를 받습니다.
- **Linux**는 Intel·AMD 64비트면 `linux_amd64`, ARM 64비트면 `linux_arm64`를 받습니다.

macOS·Linux에서는 ZIP을 풀어 나온 `terraform` 파일을 홈 폴더 아래 `.local/bin`에 넣습니다. 폴더가 없다면 `mkdir -p "$HOME/.local/bin"`으로 만든 뒤, 실습을 진행할 Bash 터미널에서 아래 명령을 실행합니다.

~~~bash
export PATH="$HOME/.local/bin:$PATH"
~~~

Windows에서는 ZIP을 풀어 `terraform.exe`가 들어 있는 폴더를 **사용자 환경 변수 → Path**에 추가하고 실습용 Bash를 다시 엽니다.

실습에 사용할 **로컬 Bash**에서 설치를 확인합니다.

~~~bash
terraform version
~~~

`Terraform v1.12.2`가 표시되면 모의 계획으로 넘어갑니다.

#### 모의 계획 실행

**로컬 Bash에서 저장소 루트**로 이동한 뒤 [모의 계획](terraform/tests/architecture.tftest.hcl)을 실행합니다. `init`은 AWS 공급자를 내려받고, 모의 계획에는 AWS 인증이 필요 없습니다.

~~~bash
iac() { terraform -chdir=labs/03-ecs/terraform "$@"; }
iac init -backend=false -input=false
iac test -no-color -verbose
~~~

두 테스트가 `pass`하고 아래 차이가 보이면 성공입니다. 두 계획 모두 수동 실습과 같이 공개 서브넷 2개와 사설 서브넷 2개를 사용합니다. `desired_count`는 Service가 유지할 Task 수입니다.

| 계획 | `desired_count` | 초기화용 ECS 호스트 → RDS 5432 |
|---|---:|---|
| `bootstrap_private_rds` | 0 | `db_bootstrap` 규칙이 있음 |
| `serve_without_the_db_bootstrap_path` | 1 | `db_bootstrap` 규칙이 없음 |

실제 AWS에 적용해 보고 싶다면 [선택 실습](terraform/README.md)을 따릅니다.

### 실습 종료 · 내 리소스 정리

1. 실제 Terraform을 적용했다면 [선택 스택 정리](terraform/README.md#4-선택-스택-정리)를 먼저 마칩니다. Actions 배포를 켰다면 `ECS_LAB_DEPLOY_ENABLED`를 삭제하고 진행 중인 실행이 끝났는지 확인합니다.
2. **GitHub Settings**에서 `day3-ecs` 환경을 삭제해 두 키를 지우고, [등록한 Actions 배포 변수](automation.md)도 정리합니다. 저장소의 다른 워크플로가 공유하는 변수는 유지합니다.
3. **AWS 콘솔 → ECS → Services**에서 내가 만든 두 Service의 원하는 Task 수를 0으로 바꾸고, 실행 중인 Task가 0이면 Service를 삭제합니다.
4. **EC2 → Instances**에서 내 2A DB EC2의 ID를 대조해 종료하고 남은 실습 볼륨을 확인합니다. 다른 실습 환경이 내 이미지를 사용하지 않으면 **ECR**에서 만든 저장소와 이미지를 정리합니다.
5. [정리 절차](instructor.md#정리)를 따라 내 Actions용 IAM 액세스 키와 ECS 호스트·ALB·NAT·RDS·Secret을 정리합니다.
