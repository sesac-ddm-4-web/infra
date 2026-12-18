# ECS 콘솔에서 Task Definition과 Service 설정

내 AWS 계정과 같은 리전에서 진행합니다. 로컬의 `render.py`는 콘솔에 붙여넣을 JSON을 만듭니다. ECS에서 설정을 등록하고 적용하는 작업은 아래 콘솔에서 합니다.

## 1. Task Definition 등록

**ECS → Task definitions → Create new task definition → Create new task definition with JSON**을 엽니다. 학생 README의 해당 단계에서 출력한 JSON을 붙여넣고 등록합니다. 2A·2B에서는 기존 EC2 Task Definition의 **Create new revision with JSON**을 사용합니다.

JSON에서 이미지 주소, `8080` 컨테이너 포트, `executionRoleArn`(ECS가 이미지를 받고 로그·Secret을 읽는 역할)을 확인합니다. 2A·2B·3의 JSON에서는 DB 연결 URL과 `DB_PASSWORD` Secret 참조도 확인합니다.

- Service를 처음 만드는 1·3은 [Service 생성](#2-service-생성)으로 갑니다.
- Service의 DB 설정을 바꾸는 2A·2B는 [기존 Service 갱신](#3-기존-service-갱신)으로 갑니다.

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

**ECS → Clusters → 내 클러스터 → Services → EC2 Service → Update**에서 방금 등록한 EC2 리비전을 선택하고 적용합니다. 네트워크와 대상 그룹은 기존 값을 사용합니다. **Deployments**에서 새 리비전으로 안정화되면 확인합니다.

**이어서 진행** · [2A PostgreSQL 메시지 확인](README.md#2a-내-사설-서브넷에-postgresql-ec2-만들기) 또는 [2B RDS 메시지 확인](README.md#2b-같은-ecs-service를-내-rds로-전환)
