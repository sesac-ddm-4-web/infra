# 선택 · Terraform으로 실제 AWS 환경 만들기

[학생 README의 모의 계획](../README.md#4-terraform-모의-계획-비교--전원)을 마친 뒤 진행합니다. 수동 실습과 다른 이름·VPC를 사용합니다. 새 VPC에도 공개 서브넷 2개와 사설 서브넷 2개를 만들고, ECS와 RDS는 사설 서브넷을 함께 사용합니다. 새 VPC·NAT·ALB·ECS 호스트·RDS를 만들 수 있는 권한, 비용과 정리 시간을 확인합니다. 이 환경이 참조하는 **ECR 이미지와 앱 Secret**은 선택 스택을 지울 때까지 유지합니다.

## 1. 별도 인프라 계획과 첫 적용

**로컬 PC의 저장소 루트**에서 학생 README의 `iac` 함수를 사용합니다. 같은 계정·리전인지 다시 확인합니다. [lab.tfvars 예제](lab.tfvars.example)를 복사해 새 이름, 수동 실습과 겹치지 않는 VPC CIDR, 내 공인 IPv4 `/32`, ECR 이미지 digest, 앱 Secret ARN을 넣습니다. 처음에는 `initialize_db=true`로 두어 ECS Task를 0개로 유지합니다.

~~~bash
if [ ! -f labs/03-ecs/terraform/lab.tfvars ]; then
  cp labs/03-ecs/terraform/lab.tfvars.example labs/03-ecs/terraform/lab.tfvars
fi
~~~

`lab.tfvars`를 편집한 뒤 아래 명령으로 계획을 확인합니다. 계획에 내 선택 스택만 보이면 `iac apply lab.tfplan`을 실행합니다.

~~~bash
aws sts get-caller-identity --output table
iac init
iac plan -var-file=lab.tfvars -out=lab.tfplan
iac show lab.tfplan
~~~

## 2. 새 RDS 초기화

콘솔에서 새 RDS가 `Available`, 새 ECS 호스트가 `InService`이고 Systems Manager에 관리형 노드로 등록됐는지 확인합니다. **로컬 PC의 기존 터미널**에서 다음 값을 가져옵니다.

~~~bash
export RDS_ENDPOINT RDS_ADMIN_SECRET_ARN SSM_HOST_ID
RDS_ENDPOINT=$(iac output -raw db_endpoint)
RDS_ADMIN_SECRET_ARN=$(iac output -raw db_admin_secret_arn)
SSM_HOST_ID=$(aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names "$(iac output -raw ecs_asg)" \
  --query 'AutoScalingGroups[0].Instances[?LifecycleState==`InService`].InstanceId | [0]' \
  --output text)
printf '%s\n' "$RDS_ENDPOINT" "$RDS_ADMIN_SECRET_ARN" "$SSM_HOST_ID"
~~~

새 RDS 주소, 관리자 Secret ARN, 호스트 ID가 각각 출력돼야 합니다. **로컬 터미널 두 개**에 같은 AWS 인증·리전, 위 세 값, 개인 앱의 `DB_SECRET_ARN`을 설정합니다. 여기에 쓰는 `RDS_ENDPOINT`는 위에서 얻은 새 주소입니다. 내 로컬 환경에는 PostgreSQL 클라이언트 `psql`, AWS Session Manager 플러그인, 호스트 세션 권한과 관리자·앱 Secret 읽기 권한이 필요합니다.

**터미널 1**에서 [SSM 터널 스크립트](../scripts/open-rds-tunnel.sh)를 실행하고 열어 둡니다.

~~~bash
bash labs/03-ecs/scripts/open-rds-tunnel.sh
~~~

**터미널 2**에서 [RDS 초기화 스크립트](../scripts/bootstrap-rds.sh)를 실행합니다.

~~~bash
bash labs/03-ecs/scripts/bootstrap-rds.sh
~~~

앱 계정의 테이블 조회가 성공하면 터미널 1의 터널을 **Ctrl+C**로 닫습니다.

## 3. 앱 시작과 확인

`lab.tfvars`의 `initialize_db=false`로 바꾸고 **`iac`를 정의한 로컬 터미널**에서 계획을 다시 봅니다. Task 수가 0→1로 바뀌고 임시 DB 연결 규칙이 제거되면 적용합니다.

~~~bash
iac plan -var-file=lab.tfvars -out=lab.tfplan
iac show lab.tfplan
~~~

~~~bash
iac apply lab.tfplan && iac output -raw app_url
~~~

출력된 주소를 **브라우저**에서 열어 화면과 `/health` 응답을 확인합니다. **실습 메시지 불러오기**를 누른 뒤 새 메시지를 저장하고 목록에 표시되는지 확인합니다.

## 4. 선택 스택 정리

**같은 로컬 터미널**에서 계정·리전을 대조하고 삭제 계획을 확인합니다. 새 RDS의 데이터도 삭제됩니다.

~~~bash
aws sts get-caller-identity --output table
iac plan -destroy -var-file=lab.tfvars -out=destroy.tfplan
iac show destroy.tfplan
~~~

계획에 내가 만든 별도 스택만 있는지 확인한 뒤 `iac apply destroy.tfplan`을 실행합니다. **이어서 진행** · [학생 README에서 수동 실습 리소스 정리](../README.md#실습-종료--내-리소스-정리)
