# GitHub Actions와 내 ECS Service 연결

2B에서 ECS on EC2로 RDS 메시지를 조회한 뒤 시작합니다. **OIDC**는 GitHub Actions가 배정받은 AWS 역할로 임시 자격 증명을 받는 데 쓰는 인증 방식입니다.

1. **GitHub → Settings → Environments**에서 `day3-ecs`를 만들고 **Deployment branches and tags → Selected branches and tags**에 `main` 브랜치 규칙을 추가합니다.
2. **GitHub → Settings → Secrets and variables → Actions → Variables**에서 다음 값을 등록합니다.

| 변수 | 입력 |
|---|---|
| `AWS_REGION`, `ECR_REPOSITORY`, `ECS_CLUSTER`, `EC2_SERVICE` | 로컬 `.env`의 값 |
| `ECS_DEPLOY_ROLE_ARN` | 개인 배정표의 GitHub Actions 배포 역할 ARN |
| `ECS_LAB_DEPLOY_ENABLED` | `true` |

설정을 마치면 [2B 롤링 관찰](rolling.md)에서 `main`의 앱 변경으로 첫 자동 배포를 시작합니다.

## 3 이후 · 자동배포 대상을 Fargate로 변경

3에서 Fargate의 화면과 RDS 메시지를 확인한 뒤 **GitHub Actions Variables**에 `FARGATE_SERVICE`와 `ECS_RELEASE_TARGET=fargate`를 추가합니다. 다음 `main` 변경부터 기존 배포 역할과 워크플로로 Fargate Service가 갱신됩니다. 수동 실행이 필요한 경우 **Run workflow → main**에서 대상을 고릅니다.

**이어서 진행** · [4 Terraform 모의 계획 실행](README.md#4-terraform-모의-계획-비교--전원)
