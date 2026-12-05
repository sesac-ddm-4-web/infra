# 3회차 · ECS on EC2 → DB 분리 → Fargate → Terraform

2회차 Spring Boot 앱을 **같은 ECR 이미지 digest**로 실행합니다. 누가 앱이 실행되는 서버를 관리하는지, 앱이 다른 컴퓨터의 DB에 어떻게 연결하는지, 같은 인프라를 어떻게 다시 만드는지 차례로 확인합니다.

| 순서 | 실습 | 비교할 것 |
|---|---|---|
| 1 | ECS on EC2에 앱만 배포 | 직접 Docker를 실행하던 일을 ECS Service가 맡고, 팀은 EC2 용량을 관리한다. |
| 2 | 별도 PostgreSQL EC2 연결 | DB 주소, 사설 서브넷, 보안 그룹이 바뀐다. 앱은 같은 이미지다. |
| 3 | 같은 앱·DB를 ECS on Fargate에서 사용 | ECS Service는 유지하고 Task를 실행할 서버의 관리 책임이 달라진다. |
| 4 | Terraform으로 EC2 기반 구성을 별도로 재현 | 콘솔의 VPC, ALB, EC2 용량, ECS Service, DB를 코드로 표현한다. |

컨테이너 기반 AWS 서비스 비교는 1단계 앞에서, 서버리스 이론은 3단계 앞에서 진행합니다. Terraform은 **EC2 실행 용량을 관리하는 구성**을 재현합니다. Fargate는 같은 이미지·DB로 호스트 관리가 달라지는 것을 비교하는 데 집중합니다.

8시간 운영 예: AWS 서비스 개요 30분 → EC2 기반 ECS 80분 → DB 분리와 네트워크 75분 → 서버리스 개요 20분 → Fargate 60분 → Terraform 95분 → 결과 비교·정리 55분. 나머지 65분은 휴식과 리소스 기동 대기용입니다. CI/CD는 여유가 있을 때 강사가 기존 서비스의 다음 커밋 배포로 시연합니다.

### 준비

[강사 수동 환경 구성](instructor.md)에서 네트워크, ECS 용량, ALB, 역할, ECR의 팀별 값을 받습니다. Docker, Git, Bash, Python 3, AWS CLI v2가 필요하며 IaC에는 Terraform 1.12를 권장합니다. Apple Silicon에서도 AWS용 이미지는 linux/amd64로 빌드하므로 Docker의 amd64 빌드를 사전 확인합니다.

저장소 루트에서 실행합니다. .env에는 Secret **ARN**만 넣습니다.

~~~bash
cp labs/03-ecs/lab.env.example labs/03-ecs/.env
# .env에서 팀별 AWS 값 편집 후:
set -a
source labs/03-ecs/.env
set +a
aws sts get-caller-identity
~~~

### 1. ECS on EC2에서 앱을 실행

~~~bash
export IMAGE_URI
IMAGE_URI=$(bash labs/03-ecs/scripts/publish-image.sh)
printf '%s\n' "$IMAGE_URI"
bash labs/03-ecs/scripts/deploy-service.sh ec2 stateless
curl -fsS http://TEAM_ALB_DNS/health
curl -fsS http://TEAM_ALB_DNS/version
~~~

2회차 Dockerfile로 테스트·빌드한 이미지에 전체 커밋 SHA를 태그로 붙여 ECR에 올리고, 출력된 digest URI를 Task Definition에 씁니다. 같은 SHA가 이미 저장돼 있으면 보관본을 사용합니다. DB는 이 단계에서 연결하지 않으므로 화면과 버전만 확인합니다.

ECR에 파일이 올라간 것, ECS가 Task를 실행한 것, ALB에서 요청이 성공한 것은 서로 다른 관찰 지점입니다.

### 2. PostgreSQL을 별도 EC2에 분리

[PostgreSQL EC2 준비](instructor.md#2-postgresql-ec2)에 따라 DB 사설 서브넷에 새 EC2를 만듭니다. User Data의 Secret ARN은 인스턴스가 부팅 후 비밀번호를 가져올 때 사용합니다.

~~~bash
python3 labs/03-ecs/scripts/render.py db-user-data > /tmp/sesac-postgres-user-data.sh
~~~

DB 준비가 끝나면 안에서 사설 IP를 확인하고 DB_PRIVATE_IP에 설정합니다. 배포할 Task Definition을 먼저 눈으로 읽은 뒤 업데이트합니다.

~~~bash
TASK_FAMILY="$ECS_CLUSTER-ec2" \
  python3 labs/03-ecs/scripts/render.py task ec2 postgres
bash labs/03-ecs/scripts/deploy-service.sh ec2 postgres
curl -fsS http://TEAM_ALB_DNS/api/messages
~~~

브라우저로 팀 메시지를 하나 저장합니다. 경로는 **브라우저 → ALB :80 → ECS Task :8080 → PostgreSQL EC2 :5432**입니다. DB에는 사설 IP를 사용하고, Task의 보안 그룹에서 온 PostgreSQL 연결만 허용합니다. 테이블과 앱 DB 계정은 2회차와 같습니다.

### 3. Fargate에서 같은 앱과 DB 연결

~~~bash
bash labs/03-ecs/scripts/deploy-service.sh fargate postgres
curl -fsS http://TEAM_ALB_DNS:8080/version
curl -fsS http://TEAM_ALB_DNS:8080/api/messages
~~~

두 ECS 서비스는 별도의 IP 대상 그룹을 사용하지만 같은 이미지와 PostgreSQL EC2를 씁니다. Fargate 쪽 응답에서 EC2 쪽과 같은 커밋과 메시지를 확인합니다. ECS on EC2에서는 Task가 등록된 컨테이너 인스턴스에 배치되고, Fargate에서는 팀이 그 인스턴스를 운영하지 않습니다.

### 4. Terraform으로 EC2 기반 환경 재현

수동 환경과 **다른 이름·VPC**를 사용합니다. Terraform에서 VPC, 공개·앱·DB 서브넷, NAT, 보안 그룹, ALB, ECS EC2 용량·Task·Service, 로그, PostgreSQL EC2와 역할을 선언합니다. ECR 이미지와 DB Secret ARN은 기존 팀 것을 참조하고 Secret의 원문은 Terraform에서 읽지 않습니다.

~~~bash
cd labs/03-ecs/terraform
cp lab.tfvars.example lab.tfvars
# lab.tfvars에서 이름, ECR digest, Secret ARN, 접속 CIDR 편집
terraform init
terraform validate
terraform plan -var-file=lab.tfvars -out=lab.tfplan
terraform show lab.tfplan
terraform apply lab.tfplan
terraform output -raw app_url
~~~

새 ALB 주소에서 /health, /version과 메시지 저장을 확인합니다. **새 DB 인스턴스이므로 수동 환경의 데이터는 복사되지 않습니다.** 첫 환경의 DB 패키지 설치, ECS 에이전트 등록, ALB 상태 확인에 시간이 걸릴 수 있습니다. 안정화를 기다리다 실패하면 ECS 이벤트와 DB User Data 로그를 확인하고 새 plan을 읽은 뒤 적용합니다.

앱 버전을 바꿀 때는 image_uri digest를 바꿔 plan을 비교합니다. Terraform이 관리하는 ECS Service에는 수동 환경용 Actions를 연결하지 않아, Terraform 상태와 실제 배포가 서로 덮어쓰지 않게 합니다.

### 확장과 정리

- 선택 배포 자동화: [강사 안내](instructor.md#선택-수동-환경의-배포-자동화)대로 커밋 테스트→이미지/ECR→새 Task Definition→기존 Service 갱신을 실행합니다. ALB를 통해 브라우저에서 /version을 확인합니다.
- 장애 진단: ECS 이벤트 → Task 정의·종료 사유 → 대상 그룹 상태 → CloudWatch 앱 로그 → DB EC2의 cloud-init 로그부터 봅니다. /health가 503이면 DB 사설 IP, Task→DB SG, postgres 부트스트랩을 확인합니다.
- 실습 종료: 팀의 IaC 스택은 terraform plan -destroy -var-file=lab.tfvars -out=destroy.tfplan 으로 삭제 목록을 확인한 뒤 terraform apply destroy.tfplan 을 적용합니다. 이 스택의 DB 데이터도 함께 삭제됩니다. 수동 환경은 [정리 순서](instructor.md#정리)를 따릅니다.
- AWS 없이 검토: Terraform validate·모의 plan과 Task Definition 생성 테스트가 PR에서 실행됩니다.
