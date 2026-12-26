# ECS 콘솔에서 Task Definition과 Service 설정

내 AWS 계정과 같은 리전에서 진행합니다. 로컬의 `render.py`는 콘솔에 붙여넣을 JSON을 만듭니다. ECS에서 설정을 등록하고 적용하는 작업은 아래 콘솔에서 합니다.

## 1. Task Definition 등록

**ECS → Task definitions → Create new task definition → Create new task definition with JSON**을 엽니다. 실습 1·3에서 출력한 JSON을 붙여넣고 등록합니다. 이미 만든 Service의 DB 설정을 바꾸는 2A·2B는 [3번](#3-기존-service-갱신)부터 진행합니다.

JSON에서 이미지 주소, `8080` 컨테이너 포트, `executionRoleArn`(ECS가 이미지를 받고 로그·Secret을 읽는 역할)을 확인합니다. EC2용 JSON의 Task 메모리는 **768 MiB**입니다. 실습 3의 Fargate용 JSON에서는 **1024 MiB**, DB 연결 URL, `DB_PASSWORD` Secret 참조를 확인합니다. 등록이 끝나면 [Service 생성](#2-service-생성)으로 갑니다.

## 2. Service 생성

**ECS → Clusters → 내 클러스터 → Services → Create**에서 아래 값을 선택합니다.

| 설정 | 1 · ECS on EC2 | 3 · Fargate |
|---|---|---|
| Compute options | Launch type → EC2 | Launch type → FARGATE |
| Task Definition | 등록한 `<클러스터>-ec2` | 등록한 `<클러스터>-fargate` |
| Service 이름 | `EC2_SERVICE` | `FARGATE_SERVICE` |
| 기존 ALB의 리스너·대상 그룹 | HTTP 80 · `EC2_TARGET_GROUP_ARN` | HTTP 8080 · `FARGATE_TARGET_GROUP_ARN` |

- **Deployment**에서 desired tasks를 **1**, 배포 전략은 **Rolling update**, 최소 정상 Task 비율 100%, 최대 비율 200%로 지정합니다. 배포 실패 감지와 이전 정상 배포로의 자동 롤백을 켭니다.
- **Networking**에서 만든 VPC, 사설 서브넷 두 개(`APP_SUBNET_IDS`), 앱 Task 보안 그룹(`APP_TASK_SG`)을 선택합니다. 공인 IP를 선택할 수 있는 경우 끕니다.
- **Load balancing**에서 기존 Application Load Balancer, 표에 맞는 리스너와 **기존 대상 그룹**을 고릅니다. 컨테이너는 `app:8080`입니다. Health check grace period를 120초로 설정합니다.

Service가 준비되면 Task 한 개가 `Running`이며 대상 그룹에서 `Healthy`인지 확인합니다. **이어서 진행** · [1 ECS on EC2 확인](README.md#1-내-ecr에-이미지를-올리고-ecs-on-ec2에-배포) 또는 [3 Fargate 비교](README.md#3-fargate에서-같은-이미지와-rds-사용)

## 3. 기존 Service 갱신

### 새 Task Definition 리비전 등록

1. **ECS → Task definitions**에서 기존 `<클러스터>-ec2`를 엽니다. 현재 사용 중인 리비전을 선택하고 **Create new revision → Create new revision with JSON**을 누릅니다.
2. JSON 편집기의 내용을 2A 또는 2B에서 출력한 **Task Definition JSON 전체**로 교체합니다. `family`가 기존 `<클러스터>-ec2`인지 확인합니다. `DB_URL`에는 이번 단계의 DB 주소가, `DB_PASSWORD`에는 앱 Secret 참조가 들어 있는지 확인한 뒤 **Create**를 누릅니다.
3. 리비전 목록에서 새 번호를 확인합니다. 예를 들어 `sesac-d3-ec2:2` 다음에 `sesac-d3-ec2:3`이 생겼다면 아래에서 `3`을 선택합니다. [AWS의 Task Definition 리비전 등록 안내](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/update-task-definition-console-v2.html)

이전에 만든 EC2 Service에서 메모리만 줄일 때는 현재 리비전의 JSON에서 최상위 `"memory"` 값을 `"768"`로 바꿔 새 리비전을 등록합니다. 이후 아래에서 Service에 적용합니다.

### 기존 EC2 Service에 적용

1. **ECS → Clusters → 내 클러스터 → Services → EC2 Service → Update**를 엽니다. **Task definition**에서 기존 `<클러스터>-ec2`와 방금 등록한 **Revision** 번호를 선택합니다.
2. 기존 네트워크와 대상 그룹 설정을 사용하고 **Update**를 누릅니다. **Deployments**에서 선택한 리비전의 배포가 완료되고 **Tasks**에서 새 Task 한 개가 `Running`이면 앱에서 DB 연결을 확인합니다. [AWS의 Service 갱신 안내](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/update-service-console-v2.html)

**이어서 진행** · [2A PostgreSQL 메시지 확인](README.md#2a-내-사설-서브넷에-postgresql-ec2-만들기) 또는 [2B RDS 메시지 확인](README.md#2b-같은-ecs-service를-내-rds로-전환)
