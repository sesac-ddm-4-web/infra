# 2B · ECS on EC2에서 롤링 배포 관찰

**무중단 배포**는 버전을 교체하는 동안에도 사용자 요청을 처리하는 배포입니다. [2B](README.md#2b-같은-ecs-service를-내-rds로-전환)에서 **ALB 80의 ECS on EC2 앱으로 RDS 메시지를 저장**하고 [GitHub Actions 자동배포](automation.md#2-2b-롤링에서-자동배포-켜기)를 켠 상태로 시작합니다.

| 전략 | 새 버전으로 전환하는 방식 |
|---|---|
| 롤링 | 새 Task가 준비될 때마다 기존 Task를 일부씩 교체 |
| 블루그린 | 두 환경을 준비한 뒤 새 환경으로 요청 전환 |
| 카나리 | 일부 요청부터 새 버전에 보내고 관측하며 비중 확대 |

**ECS on EC2와 ECS on Fargate 모두** ECS Service의 롤링 전략을 사용할 수 있습니다. 2B의 목표 Task는 1개이고 교체 중에는 최대 2개까지 실행합니다. EC2의 Task당 메모리 설정은 768 MiB입니다. `t3.small` 호스트에서 두 Task가 함께 실행되는 동안 ECS는 총 1536 MiB를 할당합니다. 교체 중 두 앱이 같은 RDS를 사용합니다.

## 1. 기존 리비전 기록과 연속 조회

**AWS 콘솔 → ECS → 내 EC2 Service**에서 복구용 현재 Task Definition 리비전을 적어 둡니다. **로컬 PC의 저장소 루트**에서 [요청 관찰 스크립트](scripts/observe-release.py)를 실행합니다.

~~~bash
source labs/03-ecs/.env
LAB=labs/03-ecs/scripts
APP_URL="http://$ALB_DNS"
python3 "$LAB/observe-release.py" "$APP_URL"
~~~

`HTTP 200`과 현재 커밋 SHA가 나오면 터미널을 열어 둡니다.

## 2. main에 반영하고 자동배포 관찰

**GitHub 웹의 내 실습 저장소**에서 [DemoController.java](../../backend/src/main/java/kr/ssac/infra/DemoController.java)의 인사말 버전 숫자를 올립니다. 예를 들어 `Hello, SESAC! v3`를 `Hello, SESAC! v4`로 바꾸고 `main`에 반영합니다. **Actions → 03 · ECS release**에서 ECR 게시와 Service 갱신이 시작되는 것을 확인합니다.

**ECS 콘솔의 Deployments / Tasks**에서 새 Task가 준비되는 동안 기존 Task가 계속 실행되는지 봅니다. **EC2 → Target Groups → EC2용 대상 그룹 → Targets**에서 새 대상의 `Healthy`, 기존 대상의 `Draining`(진행 중인 요청이 끝나기를 기다리는 상태)을 관찰합니다.

## 3. 결과 확인과 이미지 전달

Actions가 성공하면 **ALB 80**에서 새 인사말과 기존 RDS 메시지를 확인합니다. 관찰 터미널에서 이전 SHA가 새 SHA로 바뀌는 것을 보고 **Ctrl+C**를 눌러 실패 수를 확인합니다. 실패 0개는 조회 표본에서의 결과입니다.

Actions 실행 **Summary**의 `Image:` 뒤 digest 주소를 복사합니다. **이어서 진행** · [같은 이미지와 RDS로 Fargate 실행](README.md#3-fargate에서-같은-이미지와-rds-사용)

배포 실패 시 **Service Events → 대상 그룹 상태 → 앱 로그**를 확인합니다. 복구가 필요하면 AWS 콘솔에서 기록한 이전 리비전을 선택해 [EC2 Service를 갱신](ecs-console.md#3-기존-service-갱신)합니다.
