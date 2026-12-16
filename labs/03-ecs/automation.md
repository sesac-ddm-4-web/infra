# GitHub Actions와 내 ECS Service 연결

2B에서 ECS on EC2로 RDS 메시지를 조회한 뒤 시작합니다. 1회차처럼 **IAM 액세스 키**로 GitHub Actions를 인증합니다. 내 3회차 ECR과 ECS 배포용으로 강사가 준비한 키를 사용합니다. Actions는 AWS API로 ECR에 이미지를 올리고 ECS Service를 갱신합니다.

1. **GitHub → Settings → Environments**에서 `day3-ecs`를 만들고 **Deployment branches and tags → Selected branches and tags**에 `main` 브랜치 규칙을 추가합니다.
2. 같은 화면의 **Environment secrets**에 배정받은 액세스 키 ID를 `AWS_ACCESS_KEY_ID`, 시크릿 액세스 키를 `AWS_SECRET_ACCESS_KEY`로 등록합니다.
3. **GitHub → Settings → Secrets and variables → Actions → Variables**에서 다음 값을 등록합니다.

| 변수 | 입력 |
|---|---|
| `AWS_REGION`, `ECR_REPOSITORY`, `ECS_CLUSTER`, `EC2_SERVICE` | 로컬 `.env`의 값 |
| `ECS_LAB_DEPLOY_ENABLED` | `true` |

설정을 마치면 [2B 롤링 관찰](rolling.md)에서 `main`의 앱 변경으로 첫 자동 배포를 시작합니다.

## 3 이후 · 자동배포 대상을 Fargate로 변경

3에서 Fargate의 화면과 RDS 메시지를 확인한 뒤 **GitHub Actions Variables**에 `FARGATE_SERVICE`와 `ECS_RELEASE_TARGET=fargate`를 추가합니다. 다음 `main` 변경부터 같은 키와 워크플로로 Fargate Service가 갱신됩니다. **Run workflow → main**에서는 두 Service 중 대상을 직접 고를 수 있습니다.

**이어서 진행** · [4 Terraform 모의 계획 실행](README.md#4-terraform-모의-계획-비교--전원)
