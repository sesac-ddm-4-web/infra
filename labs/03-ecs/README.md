# 3회차 · ECS on EC2 → DB 분리와 RDS → Fargate → Terraform

2회차와 같은 Spring 앱을 ECR 이미지 하나로 만들고, 단계마다 한 가지 실행 조건을 바꿉니다. 3회차 Dockerfile에는 RDS 서버를 검증할 AWS 공개 CA만 추가합니다. 1~3단계는 이 이미지의 같은 digest를 씁니다.

| 순서 | 실습 | 비교할 것 |
|---|---|---|
| 1 | ECS on EC2에 앱만 배포 | ECS가 Task를 배치하고 팀이 EC2 용량을 관리한다. |
| 2A | 별도 PostgreSQL EC2 연결 | 앱과 DB가 다른 서버에 있을 때 사설 주소, 보안 그룹, 설치와 운영을 확인한다. |
| 2B | 같은 ECS 서비스에서 RDS로 전환 | PostgreSQL 스키마를 유지하고 RDS DNS와 TLS로 연결한다. DB 운영 책임의 차이를 비교한다. |
| 3 | 같은 이미지·RDS를 Fargate에서 사용 | DB를 유지하고 앱 실행 서버를 관리하는 방식만 바꾼다. |
| 4 | Terraform으로 ECS on EC2 + **새 RDS** 재현 | 2B 구성을 다른 VPC에 코드로 만든다. EC2 용량도 IaC에 포함한다. |

컨테이너 기반 AWS 서비스 비교는 1단계 앞, 서버리스 이론은 3단계 앞에 진행합니다. 8시간 운영 예: 개요 30분 → 1단계 80분 → 2A·2B 합계 75분 → 서버리스 20분 → Fargate 60분 → Terraform 95분 → 정리 55분. 나머지 65분은 휴식과 기동 대기용입니다.

### 준비

[강사 준비](instructor.md)대로 팀 값과 미리 생성한 RDS를 확인합니다. Docker, Git, Bash, Python 3와 AWS CLI v2를 사용합니다. RDS 초기화 담당자에게는 psql과 AWS Session Manager 플러그인, 지정 Secret 두 개를 읽을 권한이 필요합니다. Terraform은 1.12를 권장합니다.

~~~bash
cp labs/03-ecs/lab.env.example labs/03-ecs/.env
# .env에서 팀별 AWS 값 편집 후:
set -a
source labs/03-ecs/.env
set +a
aws sts get-caller-identity
~~~

.env에는 Secret ARN만 적습니다. AWS 실습용 이미지는 Linux x86_64로 빌드합니다.

### 1. ECS on EC2에서 앱을 실행

~~~bash
export IMAGE_URI
IMAGE_URI=$(bash labs/03-ecs/scripts/publish-image.sh)
printf '%s\n' "$IMAGE_URI"
bash labs/03-ecs/scripts/deploy-service.sh ec2 stateless
curl -fsS http://TEAM_ALB_DNS/health
curl -fsS http://TEAM_ALB_DNS/version
~~~

커밋 SHA 태그로 ECR에 올리고 Task Definition은 digest URI를 참조합니다. 이 단계에서는 DB 없이 화면과 버전을 확인합니다. ECR에 이미지가 있는 것, ECS가 Task를 실행한 것, ALB로 응답이 오는 것은 각각 확인합니다.

### 2A. PostgreSQL을 별도 EC2에 분리

[PostgreSQL EC2 준비](instructor.md#2a-postgresql-ec2)에 따라 DB 사설 서브넷에 공개 IP 없는 EC2를 띄웁니다. User Data에 실제 비밀번호는 들어가지 않습니다.

~~~bash
python3 labs/03-ecs/scripts/render.py db-user-data > /tmp/sesac-postgres-user-data.sh
# 이 파일로 DB EC2를 준비하고 .env의 DB_PRIVATE_IP를 확인한 뒤:
TASK_FAMILY="$ECS_CLUSTER-ec2" python3 labs/03-ecs/scripts/render.py task ec2 postgres
bash labs/03-ecs/scripts/deploy-service.sh ec2 postgres
curl -fsS http://TEAM_ALB_DNS/api/messages
~~~

브라우저에서 **EC2 DB에 쓴 메시지**를 하나 저장합니다. 요청은 브라우저 → ALB :80 → ECS Task :8080 → 별도 EC2 :5432로 갑니다. Task 보안 그룹에서 온 5432 연결만 DB에 허용합니다. PostgreSQL 설치와 패치는 EC2 운영자가 맡습니다.

### 2B. ECS on EC2의 DB를 RDS로 바꾸기

[사전 준비한 RDS](instructor.md#2b-rds-postgresql)의 **DNS 엔드포인트**와 앱 계정으로 연결합니다. 2A와 같은 DB 이름·스키마이며, RDS 접속은 TLS 인증서와 서버 이름을 검증합니다. 강사가 스키마와 앱 계정 초기화를 마쳤는지 확인합니다. 초기화 과정을 직접 할 경우 강사 준비의 터널·스크립트를 사용합니다.

~~~bash
# .env에 실제 RDS_ENDPOINT를 넣고 다시 불러온 뒤:
TASK_FAMILY="$ECS_CLUSTER-ec2" python3 labs/03-ecs/scripts/render.py task ec2 rds
bash labs/03-ecs/scripts/deploy-service.sh ec2 rds
curl -fsS http://TEAM_ALB_DNS/health
curl -fsS http://TEAM_ALB_DNS/api/messages
~~~

ECS Service와 이미지 digest는 유지하고 DB 연결 설정만 바꿉니다. **EC2 DB의 행은 RDS에 자동 복사되지 않습니다.** RDS에서 목록이 비어 있는 것을 확인하고, 다음 단계에서 확인할 **RDS 메시지**를 하나 저장합니다. RDS가 맡는 백업·패치와 팀이 맡는 계정·스키마·네트워크를 나눠 설명합니다.

### 3. Fargate에서 동일한 RDS 연결

~~~bash
bash labs/03-ecs/scripts/deploy-service.sh fargate rds
curl -fsS http://TEAM_ALB_DNS:8080/version
curl -fsS http://TEAM_ALB_DNS:8080/api/messages
~~~

EC2와 Fargate가 각각 다른 ALB 대상 그룹을 쓰되 **같은 이미지 digest와 2B의 RDS**에 연결합니다. /version과 2B 메시지가 같은지 확인합니다. ECS 등록 인스턴스는 EC2 쪽에서만 직접 관리합니다.

### 4. Terraform으로 ECS on EC2 + 새 RDS 재현

수동 환경과 **다른 이름·VPC**를 씁니다. IaC는 VPC, 서브넷, NAT, SG, ALB, ECS EC2 용량, Service, 로그와 사설 Single-AZ RDS PostgreSQL을 만듭니다. RDS용 사설 서브넷은 두 AZ에 하나씩 둡니다. 수동 실습의 데이터는 복사되지 않습니다. 이미 올린 ECR digest와 앱 비밀번호 Secret의 ARN을 참조합니다. RDS 관리자 비밀번호 값은 RDS가 별도 Secret으로 관리하며 Terraform에서 읽지 않습니다.

먼저 initialize_db=true로 인프라를 만들고, ECS 앱은 0개로 둡니다.

~~~bash
iac() { terraform -chdir=labs/03-ecs/terraform "$@"; }
cp labs/03-ecs/terraform/lab.tfvars.example labs/03-ecs/terraform/lab.tfvars
# lab.tfvars에 이름, ECR digest, 앱 Secret ARN, 접속 CIDR을 입력
iac init
iac validate
iac plan -var-file=lab.tfvars -out=lab.tfplan
iac show lab.tfplan
iac apply lab.tfplan

export RDS_ENDPOINT RDS_ADMIN_SECRET_ARN SSM_HOST_ID
RDS_ENDPOINT=$(iac output -raw db_endpoint)
RDS_ADMIN_SECRET_ARN=$(iac output -raw db_admin_secret_arn)
SSM_HOST_ID=$(aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names "$(iac output -raw ecs_asg)" \
  --query 'AutoScalingGroups[0].Instances[?LifecycleState==`InService`].InstanceId | [0]' \
  --output text)
~~~

이 명령은 랩에 맞는 AWS_REGION 환경을 쓰는 상태에서 실행합니다. SSM 관리 노드가 Online이 된 뒤 터널을 열어 둡니다. 새 터미널에 같은 AWS 프로필, 리전, DB_SECRET_ARN, RDS_ENDPOINT, RDS_ADMIN_SECRET_ARN을 준비하고 초기화합니다.

~~~bash
# 첫 번째 터미널
bash labs/03-ecs/scripts/open-rds-tunnel.sh

# 두 번째 터미널
bash labs/03-ecs/scripts/bootstrap-rds.sh
~~~

앱 계정의 조회까지 성공하면 터널을 닫고, lab.tfvars의 initialize_db를 **false**로 바꿉니다. 새 plan에서 ECS Task가 0 → 1로 늘고 임시 ECS 호스트 → RDS 접속 규칙은 제거되는 것을 확인합니다.

~~~bash
iac plan -var-file=lab.tfvars -out=lab.tfplan
iac show lab.tfplan
iac apply lab.tfplan
iac output -raw app_url
~~~

새 ALB에서 /health, /version, 메시지 저장·조회로 검증합니다. 수동 환경의 배포 자동화는 이 Terraform Service에 연결하지 않습니다. 버전을 바꾸는 확장 실습은 Terraform의 image_uri digest를 수정합니다.

### 정리와 확장

- 수동 환경 선택 CI/CD는 [강사 안내](instructor.md#선택-수동-환경의-배포-자동화)대로 실행합니다. EC2와 Fargate 모두 RDS 프로필만 배포합니다.
- 장애 진단: ECS 이벤트 → Task 종료 이유 → ALB 대상 상태 → 앱 로그 순서로 확인합니다. /health가 503이면 DB DNS·5432 보안 그룹·TLS·앱 계정을 확인합니다.
- 팀 IaC 스택은 iac plan -destroy -var-file=lab.tfvars -out=destroy.tfplan으로 대상 목록을 확인한 뒤 iac apply destroy.tfplan을 적용합니다. 폐기용 랩 RDS 데이터도 삭제됩니다. 수동 환경은 [정리 안내](instructor.md#정리)를 따릅니다.
- PR 검증은 AWS 계정 없이 입력 생성, 셸, RDS 이미지, Terraform 모의 plan을 확인합니다.
