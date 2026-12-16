# 3회차 · 내 AWS 환경에서 ECS on EC2, RDS, Fargate 실습

배정받은 개인 실습 계정에서 이미지 업로드부터 앱·DB 전환까지 진행합니다. **AWS 콘솔**에서 리소스를 만들고 상태를 확인합니다. **로컬 PC**의 Docker와 AWS CLI로 이미지를 올리고 ECS Service를 배포합니다. ECS Service는 지정한 수의 컨테이너 작업(Task)을 유지합니다.

2회차와 같은 Spring 앱을 3회차 Dockerfile로 빌드합니다. 이 Dockerfile은 RDS 서버의 TLS 인증서를 확인하는 AWS 공개 CA 번들을 추가합니다. 1~3단계는 같은 **이미지 digest**(이미지 내용을 식별하는 해시)를 사용합니다.

| 순서 | 실습 | 확인할 것 |
|---|---|---|
| 1 | 내 ECR에 이미지 올리고 ECS on EC2에 앱 배포 | 이미지 digest, 실행 중인 Task, 로드 밸런서 응답 |
| 2A | 내 사설 EC2에 PostgreSQL 설치 후 앱 연결 | 같은 앱으로 EC2 DB에 메시지 저장 |
| 2B | 같은 ECS Service를 배정받은 내 RDS로 전환 | 새 DB에 메시지 저장, 2A의 데이터는 별도 DB에 남음 |
| 3 | Fargate에서 같은 이미지와 RDS 사용 | 두 서비스의 SHA와 2B 메시지가 일치 |
| 배포 전략 | 롤링·블루그린·카나리 비교 후 새 버전의 롤링 배포 관찰 | 연속 요청의 오류·버전과 신구 Task 교체, RDS 메시지 유지 |
| 4 | Terraform으로 AWS 모의 계획 비교 | 초기화용 접속 규칙과 Task 수가 조건에 따라 달라짐 |

### 시작 전 · 개인 실습 계정과 도구 확인

- **AWS 콘솔**에서 배정받은 **계정 ID와 리전**을 확인합니다. VPC·서브넷·보안 그룹, ECS 클러스터와 호스트, 로드 밸런서, IAM 역할, 로그 그룹, 초기화된 사설 RDS와 앱 Secret이 배정되어 있는지 실습 안내표와 대조합니다. AWS에서 확인할 이름과 ID의 목록은 [강사 안내](instructor.md)에 있습니다.
- **로컬 PC**에 Docker Engine 또는 Docker Desktop, Git, Bash, Python 3, AWS CLI v2, Terraform 1.12를 준비합니다. AWS CLI는 수업에서 안내한 임시 인증으로 로그인합니다. named profile을 받았다면 해당 프로필을 `AWS_PROFILE`로 선택합니다. IAM Identity Center를 쓰는 프로필은 `aws sso login --profile <프로필명>`으로 로그인합니다.
- 다음 명령은 모두 **로컬 PC의 저장소 루트** 기준입니다. `.env`에는 배정값과 이름, ARN(AWS 리소스 식별자)을 넣습니다. 비밀번호 원문은 Secrets Manager에 보관합니다.

~~~bash
docker info
aws --version
python3 --version
terraform version
cp labs/03-ecs/lab.env.example labs/03-ecs/.env
# .env에 배정받은 값과 만들 ECR 저장소 이름을 입력한 뒤:
set -a
source labs/03-ecs/.env
set +a

aws sts get-caller-identity --output table
~~~

CLI가 출력한 **Account**가 `LAB_ACCOUNT_ID` 및 콘솔의 계정 ID와 일치하는지 확인합니다. 리전은 `AWS_REGION`을 따릅니다. 계정이 다르면 콘솔과 CLI 인증을 맞춘 뒤 진행합니다. `ALB_DNS`는 Application Load Balancer(HTTP 요청을 앱 Task에 전달하는 AWS 서비스)의 호스트 이름입니다. `http://`, 포트, 경로는 붙이지 않습니다.

### 1. 내 ECR에 이미지를 올리고 ECS on EC2에 배포

1. **AWS 콘솔 → Amazon ECR → Private repositories → Create repository**에서 `ECR_REPOSITORY`로 정한 이름의 비공개 저장소를 만들고 **Tag immutability → Immutable**을 선택합니다. 같은 커밋 태그의 이미지를 덮어쓰지 않는 설정입니다.
2. **로컬 PC · 저장소 루트**에서 빌드·업로드합니다. 앱이나 Dockerfile을 바꿨다면 먼저 커밋합니다. 스크립트는 ECS 실습에 맞춰 Linux x86_64 이미지를 빌드하고, 같은 SHA 태그가 있으면 기존 digest를 반환합니다.

~~~bash
LAB=labs/03-ecs/scripts
IMAGE_URI=$(bash "$LAB/publish-image.sh") && export IMAGE_URI
printf '%s\n' "$IMAGE_URI"
~~~

3. `IMAGE_URI`가 내 ECR 저장소의 주소이고 `@sha256:` 뒤에 64자리 해시가 있는지 확인합니다. **로컬 PC**에서 DB가 없는 `stateless` 프로필로 배포합니다.

~~~bash
bash "$LAB/deploy-service.sh" ec2 stateless
curl -fsS "http://$ALB_DNS/health"
curl -fsS "http://$ALB_DNS/version"
~~~

스크립트가 Task Definition ARN(컨테이너 실행 설정의 식별자)을 출력하면 콘솔에서 **ECR → Images**의 digest, **ECS → 내 클러스터 → Services → Tasks**의 `Running` 한 개, **EC2 → Target Groups → 내 EC2용 대상 그룹 → Targets**의 `Healthy`를 차례로 확인합니다. 브라우저에서 `http://<ALB_DNS 값>`을 열고, `/health`는 UP, `/version`은 `git rev-parse HEAD`와 일치해야 합니다. 첫 단계에서 DB 조회 기능은 아직 활성화되지 않습니다.

### 2A. 내 사설 서브넷에 PostgreSQL EC2 만들기

1. **로컬 PC · 저장소 루트**에서 EC2 부팅 때 실행할 **User Data**를 생성합니다. 실제 앱 비밀번호는 인스턴스가 시작된 뒤 개인 앱 Secret에서 읽습니다.

~~~bash
python3 "$LAB/render.py" db-user-data > /tmp/db-init.sh
~~~

2. **AWS 콘솔 → EC2 → Instances → Launch instances**에서 이름에 실습 ID를 넣고 Amazon Linux 2023 x86_64와 안내받은 유형을 선택합니다. **배정된 DB 사설 서브넷·DB EC2 보안 그룹·IAM 인스턴스 프로파일**을 지정하고, 공개 IP 자동 할당은 끕니다. 키 페어 없이 시작하고 **Advanced details → User data**에 생성한 파일 내용을 넣습니다. DB 보안 그룹은 내 앱 Task 보안 그룹에서 오는 TCP 5432만 받도록 준비되어 있습니다. 루트 볼륨의 **Delete on termination**을 확인합니다.
3. 인스턴스 상태 검사가 통과하면 **Connect → Session Manager**에서 셸을 엽니다. Session Manager는 브라우저에서 EC2 셸에 연결하는 기능입니다. **DB EC2 셸**에서 부팅 스크립트와 PostgreSQL 상태를 확인합니다.

~~~bash
sudo journalctl -u cloud-final -n 60 --no-pager
sudo systemctl is-active postgresql
sudo -u postgres psql -d sesac_lab -c 'SELECT count(*) FROM public.infra_messages;'
~~~

4. PostgreSQL이 `active`이고 테이블 조회가 성공하면 EC2 상세의 **Private IPv4 address**를 로컬 `.env`의 `DB_PRIVATE_IP`에 넣습니다. **로컬 PC**에서 다시 불러오고, 1단계와 같은 Service 및 이미지를 PostgreSQL 프로필로 배포합니다.

~~~bash
set -a
source labs/03-ecs/.env
set +a
bash "$LAB/deploy-service.sh" ec2 postgres
curl -fsS "http://$ALB_DNS/health"
curl -fsS "http://$ALB_DNS/api/messages"
~~~

브라우저에서 **EC2 DB용 메시지**를 하나 쓰고 다시 조회합니다. 요청은 **ALB :80 → 앱 Task :8080 → 사설 PostgreSQL EC2 :5432**로 갑니다.

### 2B. 같은 ECS Service를 내 RDS로 전환

RDS는 데이터베이스의 백업·패치 같은 운영 작업을 제공하는 AWS 관리형 서비스입니다. 배정받은 사설 RDS PostgreSQL에는 `sesac_lab`과 `sesac_app`이 초기화되어 있습니다.

1. **AWS 콘솔 → RDS → Databases → 내 DB → Connectivity & security**에서 `Available`, 공개 접근 `No`, DNS 엔드포인트를 확인합니다.
2. **로컬 PC**에서 `.env`의 `RDS_ENDPOINT`에 포트를 제외한 DNS 이름이 들어 있는지 확인합니다. `DB_SECRET_ARN`은 2A에서 사용한 개인 앱 Secret을 그대로 씁니다.

~~~bash
set -a
source labs/03-ecs/.env
set +a
bash "$LAB/deploy-service.sh" ec2 rds
curl -fsS "http://$ALB_DNS/health"
curl -fsS "http://$ALB_DNS/version"
curl -fsS "http://$ALB_DNS/api/messages"
~~~

같은 Service와 이미지에서 `/health`는 UP이고 `/version`은 1단계와 같아야 합니다. 앱은 RDS DNS 이름과 TLS 인증서를 검증해 연결합니다. 처음 전환했다면 2A에서 쓴 메시지가 목록에 없어야 합니다. 브라우저에서 **RDS용 메시지**를 하나 쓰고 내용을 기록합니다. 2A의 PostgreSQL에는 기존 행이 남아 있습니다.

### 3. Fargate에서 같은 이미지와 RDS 사용

Fargate는 AWS가 호스트 용량을 관리하는 컨테이너 실행 방식입니다. **로컬 PC**에서 같은 `IMAGE_URI`와 `RDS_ENDPOINT`로 두 번째 ECS Service를 배포합니다. 비교할 ECS on EC2 Service도 계속 실행합니다.

~~~bash
bash "$LAB/deploy-service.sh" fargate rds
curl -fsS "http://$ALB_DNS/version"
curl -fsS "http://$ALB_DNS:8080/version"
curl -fsS "http://$ALB_DNS:8080/api/messages"
~~~

브라우저에서 내 ALB의 **HTTP 80은 ECS on EC2**, **HTTP 8080은 Fargate**로 갑니다. 두 경로의 전체 SHA가 일치하고, Fargate에서 **2B의 RDS용 메시지**가 보이면 성공입니다. 콘솔에서 Fargate Task가 별도 대상 그룹에 등록됐고 두 Task Definition이 같은 이미지 digest를 참조하는지도 확인합니다.

| 증상 | 먼저 확인할 곳 |
|---|---|
| Task가 오래 Pending | ECS Service Events, 등록된 EC2 호스트, 가용 영역·CPU·메모리·네트워크 인터페이스 여유 |
| Task가 멈추거나 이미지 다운로드 실패 | ECS Task의 종료 이유, ECR의 이미지 digest, 실행 역할과 사설 서브넷의 외부 연결 |
| 브라우저 접속 실패 | 대상 그룹의 Healthy, 내 ALB 주소·포트, ALB 보안 그룹에 허용된 내 공인 IP |
| `/health`가 503 | 앱 로그, DB 주소와 TCP 5432 보안 그룹, RDS TLS, 앱 계정과 테이블 초기화 |

### 배포 전략 · 새 버전을 올리는 동안 요청 관찰

3단계까지 같은 이미지와 RDS로 실행 환경을 비교한 뒤, [무중단 배포와 롤링 관찰](rolling.md)을 진행합니다. 무중단 배포는 버전을 교체하는 동안에도 사용자 요청을 계속 처리하는 배포입니다. 롤링·블루그린·카나리의 차이를 먼저 비교하고, 이미 만든 Fargate Service에 새 앱 버전을 올리며 `/version` 응답과 ECS Task 상태를 관찰합니다. DB 주소와 스키마는 그대로 사용합니다.

### 4. Terraform 모의 계획 비교 · 전원

Terraform은 인프라의 원하는 구성을 코드로 기록하고 **plan**으로 변경할 항목을 보여 줍니다. 전원 실습에서는 AWS API를 흉내 내는 `mock_provider`가 들어 있는 테스트로 두 계획을 비교합니다. 실습 계정의 리소스 생성·변경 없이 실행할 수 있습니다.

**로컬 PC · 저장소 루트**에서 실행합니다. 최초 `init`에는 Terraform 공급자 다운로드를 위한 인터넷 연결이 필요합니다.

~~~bash
iac() { terraform -chdir=labs/03-ecs/terraform "$@"; }
iac init -backend=false -input=false
iac validate
iac test -no-color -verbose
~~~

두 모의 계획이 모두 `pass`하고, 출력에서 아래 값을 찾으면 성공입니다. `desired_count`는 ECS가 유지할 Task 수입니다.

| 모의 계획 | ECS `desired_count` | 임시 ECS 호스트 → RDS 5432 연결 |
|---|---:|---|
| `bootstrap_private_rds` | 0 | `db_bootstrap` 인바운드 규칙 생성 |
| `serve_without_the_db_bootstrap_path` | 1 | `db_bootstrap` 규칙이 계획에 없음 |

두 경우 모두 일반 앱 Task에서 RDS로 연결하는 규칙은 남습니다. `terraform test`는 [모의 AWS 공급자 설정](terraform/tests/architecture.tftest.hcl)을 사용합니다.

### 선택 실습 · Terraform으로 실제 환경 생성

실제 적용까지 진행하는 경우 개인 계정에서 VPC·NAT·ALB·ECS 호스트·새 RDS를 생성할 수 있는 권한, 예산과 정리 시간을 먼저 확인합니다. 수동 실습과 다른 이름·VPC를 사용합니다. IaC가 기존 ECR의 이미지 digest와 앱 Secret ARN을 참조하므로 실제 생성과 정리가 끝날 때까지 두 리소스를 유지합니다.

**로컬 PC · 저장소 루트**에서 위의 `iac` 함수를 사용합니다. `lab.tfvars`에 새 이름, 수동 실습에 사용하지 않은 VPC CIDR, 내 공인 IPv4 `/32`, ECR digest, 앱 Secret ARN을 입력합니다. `initialize_db=true`에서 먼저 Task를 0개로 둡니다.

~~~bash
cp labs/03-ecs/terraform/lab.tfvars.example labs/03-ecs/terraform/lab.tfvars
# 개인 계정, 리전과 lab.tfvars 내용을 확인한 뒤:
iac init
iac plan -var-file=lab.tfvars -out=lab.tfplan
iac show lab.tfplan
iac apply lab.tfplan
~~~

콘솔에서 새 RDS가 `Available`, 새 ASG(Auto Scaling Group, EC2 호스트 수를 유지하는 기능)의 ECS 호스트가 `InService`이고 Systems Manager에 관리형 노드로 등록됐는지 확인합니다. 새 리소스 값을 다음과 같이 가져옵니다.

~~~bash
export RDS_ENDPOINT RDS_ADMIN_SECRET_ARN SSM_HOST_ID
RDS_ENDPOINT=$(iac output -raw db_endpoint)
RDS_ADMIN_SECRET_ARN=$(iac output -raw db_admin_secret_arn)
SSM_HOST_ID=$(aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names "$(iac output -raw ecs_asg)" \
  --query 'AutoScalingGroups[0].Instances[?LifecycleState==`InService`].InstanceId | [0]' \
  --output text)
~~~

**로컬 터미널 두 개**에 같은 AWS 인증과 리전, 위의 새 출력값, `DB_SECRET_ARN`을 설정합니다. 초기화 담당자에게는 PostgreSQL 클라이언트 `psql`, AWS Session Manager 플러그인, 관리 호스트 세션 권한, 관리자·앱 Secret 읽기 권한이 필요합니다. 두 번째 터미널에서 수동 실습의 `.env`를 먼저 불러온 경우, `RDS_ENDPOINT`를 **새 RDS**의 출력으로 다시 설정합니다.

~~~bash
# 터미널 1 · 연결을 열어 둡니다.
bash labs/03-ecs/scripts/open-rds-tunnel.sh

# 터미널 2 · 새 RDS를 초기화합니다.
bash labs/03-ecs/scripts/bootstrap-rds.sh
~~~

앱 계정의 테이블 조회가 성공하면 터미널 1의 터널을 닫습니다. `lab.tfvars`의 `initialize_db=false`로 바꾸고, 계획에서 Task 수가 0→1로 바뀌며 임시 연결 규칙이 제거되는 것을 확인합니다.

~~~bash
iac plan -var-file=lab.tfvars -out=lab.tfplan
iac show lab.tfplan
iac apply lab.tfplan
iac output -raw app_url
~~~

출력된 새 URL에서 `/health`, `/version`, 메시지 저장·조회를 확인합니다. 새 RDS는 독립 DB로 시작합니다. 추가로 [GitHub Actions 배포](instructor.md#선택-개인-환경의-배포-자동화)를 해보는 경우 기존 수동 실습의 EC2 또는 Fargate Service를 사용합니다.

### 실습 종료 · 내 리소스 정리

1. **선택 실습에서 실제 Terraform 생성까지 했다면** 동일한 개인 계정과 작업 디렉터리에서 먼저 아래를 실행합니다. 삭제 계획에 내가 만든 **별도 Terraform 스택**만 있는지 확인합니다. RDS 데이터도 삭제됩니다.

   ~~~bash
   iac plan -destroy -var-file=lab.tfvars -out=destroy.tfplan
   iac show destroy.tfplan
   iac apply destroy.tfplan
   ~~~

2. 선택 Actions를 활성화했다면 먼저 `ECS_LAB_DEPLOY_ENABLED`를 지우고 실행이 끝났는지 확인합니다. **AWS 콘솔 → ECS → 내 클러스터 → Services**에서 내 EC2와 Fargate Service를 원하는 Task 수 0으로 바꾼 뒤 실행 중인 Task가 0이면 삭제합니다.
3. **EC2 → Instances**에서 2A에 만든 **내 DB EC2의 인스턴스 ID**를 대조하고 종료합니다. **Volumes**에서 실습용 볼륨이 남았는지 확인합니다. **ECR**에서 다른 스택이 더 이상 내 이미지를 참조하지 않을 때 만든 저장소와 이미지를 정리합니다.
4. 배정받은 ECS 호스트·ALB·NAT·RDS·Secret의 정리는 강사가 맡습니다. 완료한 **계정 ID와 실습 ID**를 알려 해당 환경의 정리가 확인될 수 있도록 합니다. [강사 정리 절차](instructor.md#정리)
