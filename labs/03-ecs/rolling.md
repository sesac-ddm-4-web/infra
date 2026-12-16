# 무중단 배포와 롤링 배포 관찰

## 목표와 시작 상태

무중단 배포는 새 버전으로 교체하는 동안에도 사용자 요청을 계속 처리하는 배포입니다. 새 실행 대상이 준비되면 요청을 전달하고, 기존 대상은 처리 중인 요청을 마친 뒤 종료합니다. 기존 앱과 새 앱이 함께 동작하는 동안 같은 DB의 데이터와 스키마를 사용할 수 있어야 합니다.

[3단계 Fargate 실습](README.md#3-fargate에서-같은-이미지와-rds-사용)까지 마친 환경에서 진행합니다. 내 Fargate Service와 ALB의 8080 경로가 정상이고, RDS에 저장한 메시지가 보여야 합니다. 새 버전의 표시는 인사말과 커밋 SHA로 확인합니다. 전체 소요 시간은 빌드·기동 대기를 포함해 약 25분입니다.

## 세 방식 비교

| 방식 | 새 버전으로 바꾸는 과정 | 확인할 점과 비용 |
|---|---|---|
| 롤링 | 기존 실행 대상을 조금씩 교체. 새 대상이 준비되는 동안 기존 대상을 유지 | 교체 중 두 버전이 함께 응답. 새 대상을 추가할 자원과 버전 간 호환 필요 |
| 블루그린 | 기존 환경 Blue와 새 환경 Green을 함께 준비하고 검증 후 요청 경로 전환 | 되돌릴 기존 환경을 유지할 수 있음. 두 환경을 함께 실행하는 자원 필요 |
| 카나리 | 새 버전에 일부 요청을 보내고 오류율·응답 시간을 확인하며 비중 확대 | 예를 들어 5% → 20% → 100%. 비율을 조절하는 요청 분기와 관측 지표 필요 |

롤링은 실행 대상의 교체 순서, 카나리는 새 버전에 노출하는 요청의 범위를 조절합니다. 두 환경을 사용하는 블루그린 구성에서도 점진적으로 요청을 전환할 수 있습니다. 앱을 이전 버전으로 돌려도 DB에 기록한 데이터는 남으므로, 배포 전후 앱이 같은 스키마와 호환되는지 확인합니다.

## 1. 실행 위치와 이전 버전 기록

명령은 모두 **로컬 PC의 실습 저장소 루트**에서 실행합니다. 터미널 두 개를 열고 **각 터미널**에서 아래 준비를 합니다.

~~~bash
set -a
source labs/03-ecs/.env
set +a
LAB=labs/03-ecs/scripts
APP_URL="http://$ALB_DNS:8080"
~~~

이 문서의 배포 대상은 이미 RDS에 연결된 Fargate Service입니다. **터미널 B**에서 이전 버전과 Task Definition을 기록합니다. Task Definition은 이미지와 실행 설정을 담은 명세입니다.

~~~bash
PREVIOUS_SHA=$(curl -fsS "$APP_URL/version")
PREVIOUS_TASK_DEFINITION=$(aws ecs describe-services \
  --cluster "$ECS_CLUSTER" --services "$FARGATE_SERVICE" \
  --query 'services[0].taskDefinition' --output text)
printf '%s\n%s\n' "$PREVIOUS_SHA" "$PREVIOUS_TASK_DEFINITION"
~~~

40자리 SHA와 이전 Task Definition ARN이 출력되는지 확인합니다. **AWS 콘솔 → ECS → 내 클러스터 → Services → 내 Fargate Service**에서 서비스의 배포 설정이 `minimumHealthyPercent=100`, `maximumPercent=200`인지 확인합니다. 실습 스크립트로 만든 서비스는 이 설정을 사용합니다. 목표 Task가 1개일 때 기존 1개를 유지하면서 최대 2개까지 실행할 수 있습니다. 두 Task를 동시에 실행할 Fargate 할당량과 서브넷의 IP 여유가 필요합니다.

## 2. 배포 전부터 연속 요청 시작

**터미널 A**에서 실행합니다. 먼저 현재 SHA의 `HTTP 200`이 출력되는지 확인한 뒤 다음 단계로 갑니다.

~~~bash
python3 "$LAB/observe-release.py" "$APP_URL"
~~~

[관찰 스크립트](scripts/observe-release.py)는 `/version`에 1초 간격으로 요청하고 시간·HTTP 상태·전체 SHA를 출력합니다. HTTP 오류, 연결·시간 초과, 잘못된 SHA는 실패로 집계합니다. 기본 최대 표본은 900개이며 **Ctrl+C**로 끝내면 버전별 표본 수와 실패 수를 보여 줍니다.

## 3. 새 버전 이미지 빌드와 배포

**터미널 B**에서 `backend/src/main/java/kr/ssac/infra/DemoController.java`의 인사말을 `Hello, SESAC! rolling-v2`처럼 구분할 수 있는 값으로 바꾸고 저장합니다. RDS 연결 설정과 DB 스키마는 그대로 사용합니다. 앱 변경을 커밋한 뒤 빌드·배포합니다.

~~~bash
git add backend/src/main/java/kr/ssac/infra/DemoController.java
git commit -m "Change greeting for rolling deployment"
EXPECTED_SHA=$(git rev-parse HEAD)
IMAGE_URI=$(bash "$LAB/publish-image.sh") && export IMAGE_URI
ECS_UPDATE_ONLY=1 bash "$LAB/deploy-service.sh" fargate rds
~~~

이미지 빌드 중에는 이전 앱이 응답합니다. 마지막 명령은 기존 Service에 새 Task Definition을 적용하고 서비스가 안정화될 때까지 기다립니다. 배포가 실패해 이전 리비전으로 자동 복구됐다면 스크립트는 실패로 종료합니다.

**AWS 콘솔**에서 다음 순서를 관찰합니다.

1. **ECS → Services → 내 Fargate Service → Deployments / Tasks**에서 새 Task가 준비되는 동안 기존 Task가 실행되는지 봅니다.
2. **EC2 → Target Groups → 내 Fargate 대상 그룹 → Targets**에서 새 대상의 `Healthy`와 기존 대상의 `Draining`을 확인합니다. Draining은 기존 대상으로 새 요청을 보내는 것을 중단하고 진행 중 요청을 마무리하는 과정입니다.
3. **터미널 A**에서 이전 SHA에서 새 SHA로 응답이 바뀌는지 봅니다. 교체 구간에는 두 SHA가 함께 관찰될 수 있습니다. 이는 롤링 교체 중 버전이 공존하는 모습이며, 요청 비율을 지정한 카나리 배포와 구분해 설명합니다.

## 4. 성공을 판단할 증거

배포 스크립트가 정상 종료한 뒤 **터미널 B**에서 확인합니다.

~~~bash
printf '기대 버전 %s\n' "$EXPECTED_SHA"
curl -fsS "$APP_URL/health"
curl -fsS "$APP_URL/version"
curl -fsS "$APP_URL/api/messages"
~~~

`/health`가 UP이고 `/version`이 `EXPECTED_SHA`와 일치해야 합니다. 브라우저에서 새 인사말과 2B에서 저장한 RDS 메시지를 확인합니다. 콘솔에서는 새 Task Definition이 현재 배포이고, 이전 대상의 Draining이 끝난 뒤 목표 Task 1개가 유지되는지 확인합니다.

**터미널 A**를 Ctrl+C로 종료해 실패 수와 이전·신규 SHA의 표본 수를 기록합니다. 이번 관찰 구간에서 실패가 0개였는지를 결과로 적습니다. 1초 간격의 표본 사이에서 발생한 짧은 오류와 장시간 요청까지 검증하려면 별도 측정이 필요합니다.

## 실패 시 확인과 복구

| 현상 | 다음 확인 |
|---|---|
| Task가 계속 Pending | Service Events, Fargate 할당량, 서브넷 IP와 CPU·메모리 설정 |
| 새 대상이 Unhealthy | 앱 로그, `/health`, RDS DNS·TLS·보안 그룹·앱 계정 |
| 관찰 중 연결 오류나 HTTP 5xx | 발생 시각의 ALB 대상 상태, 새 앱의 준비 확인, 기존 대상 Draining, 앱의 정상 종료 시간 |
| 이전 SHA로 다시 안정화 | 배포 이벤트와 종료 이유, 요청했던 Task Definition과 현재 리비전 비교 |
| 새 인사말인데 메시지가 없음 | 같은 RDS와 DB Secret을 사용했는지, 앱의 DB 조회 응답 |

새 앱의 문제가 확인되면 **터미널 B**에서 기록한 Task Definition으로 되돌릴 수 있습니다. 수업용 기존 Service를 대상으로 합니다.

~~~bash
aws ecs update-service --cluster "$ECS_CLUSTER" \
  --service "$FARGATE_SERVICE" --task-definition "$PREVIOUS_TASK_DEFINITION"
aws ecs wait services-stable --cluster "$ECS_CLUSTER" --services "$FARGATE_SERVICE"
curl -fsS "$APP_URL/version"
~~~

`/version`이 `PREVIOUS_SHA`인지 확인하고 RDS 메시지도 조회합니다. 관찰을 끝냈으면 터미널 A를 종료하고 [Terraform 실습](README.md#4-terraform-모의-계획-비교--전원)으로 이동합니다. 수업 종료 시에는 [기존 정리 절차](README.md#실습-종료--내-리소스-정리)를 따릅니다.
