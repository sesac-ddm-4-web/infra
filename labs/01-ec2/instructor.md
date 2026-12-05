# 강사 준비 · 1회차 EC2 실습

빌드와 테스트는 AWS 없이 돌아갑니다. AWS 배포를 켜려면 각 팀 저장소(또는 강사 시연 저장소)와 그 팀의 인스턴스·버킷·IAM 역할을 연결합니다. 공용 학생 브랜치에 동일한 배포 권한을 주는 대신 팀별 저장소 또는 강사 공유 시연을 선택합니다.

## 1. AWS와 GitHub 설정

1. 팀별 비공개 일반 S3 버킷과 Amazon Linux 2023 EC2 인스턴스를 준비합니다. 실습의 IAM 예시는 SSE-S3를 전제로 합니다. 인스턴스에 **AmazonSSMManagedInstanceCore** 및 [S3 읽기 정책](iam/ec2-read-release.json)을 붙이고, Systems Manager에서 관리형 노드가 온라인인지 확인합니다. 인스턴스가 SSM와 S3에 나갈 수 있어야 합니다. 접속 확인은 Session Manager 세션 안에서 할 수 있으므로 SSH·8080 인바운드를 공개할 필요가 없습니다.
2. 인스턴스에 Java 21, AWS CLI v2, curl, SSM Agent **3.3.2746.0 이상**을 준비합니다. 아래 설치 명령은 실습 저장소의 파일을 강사가 검토해 인스턴스로 전달한 상태를 가정합니다.
3. AWS 콘솔 **Systems Manager → Documents → Create document → Command**에서 [deploy-document.json](ssm/deploy-document.json)으로 전용 명령 문서를 등록합니다. 예: `SesacDay1DeployApi`. GitHub 역할에는 해당 문서와 지정 EC2만 실행할 수 있도록 [배포 역할 정책](iam/github-role-permissions.json)을 적용합니다. `GetCommandInvocation`은 리소스 단위 지정이 없어 `*`를 사용합니다.
4. GitHub 저장소의 **Settings → Environments**에 `day1-ec2`를 만들고 Deployment branches에 **main**만 허용합니다. 이후 AWS IAM에서 `token.actions.githubusercontent.com` OIDC 공급자(대상 `sts.amazonaws.com`)와 [역할 신뢰 정책](iam/oidc-trust.json)을 설정합니다. 신뢰 정책은 대상 저장소와 환경의 정확한 `sub`로 제한합니다.

   - 일반 형태: `repo:OWNER/REPO:environment:day1-ec2`
   - 변경 불가 ID를 쓰는 저장소: `repo:OWNER@OWNER_ID/REPO@REPO_ID:environment:day1-ec2`
   - 2026년 7월 15일 이후 생성 등 ID 형식 적용 여부는 [GitHub OIDC 문서](https://docs.github.com/en/actions/reference/security/oidc#immutable-subject-claims)를 확인합니다. 팀이 저장소를 복제했으면 각 팀의 저장소 이름과 ID를 사용합니다.

## 2. 실습 인스턴스에 배포 스크립트 준비

```bash
# labs/01-ec2 디렉터리에서 실행. 아래 값을 실제 팀 버킷 이름으로 바꾼다.
S3_BUCKET='team-lab-bucket-name'
sudo dnf install -y java-21-amazon-corretto-headless
id sesac-api >/dev/null 2>&1 || sudo useradd --system --no-create-home --shell /sbin/nologin sesac-api
sudo install -d -m 0755 /opt/sesac-api /opt/sesac-api/releases
sudo install -d -m 0700 /etc/sesac-api
printf "S3_BUCKET='%s'\n" "$S3_BUCKET" | sudo tee /etc/sesac-api/deploy.conf >/dev/null
sudo chmod 0600 /etc/sesac-api/deploy.conf
sudo install -m 0755 ssm/deploy.sh /usr/local/sbin/sesac-api-deploy
sudo install -m 0644 ssm/sesac-api.service /etc/systemd/system/sesac-api.service
sudo systemctl daemon-reload
sudo systemctl enable sesac-api
```

첫 배포 전에 unit을 실행하면 JAR가 없는 상태입니다. 수동 배포 실습에서 직접 실행한 Java 프로세스는 첫 자동 배포 전 중지합니다.

## 3. 저장소 변수와 배포 켜기

**Settings → Secrets and variables → Actions → Variables**에서 다음을 **repository variable**로 등록합니다. 환경에만 두면 job의 활성화 조건에서 `EC2_DEPLOY_ENABLED`를 읽지 못합니다.

| 변수 | 예시 / 의미 |
|---|---|
| `AWS_REGION` | `ap-northeast-2` 등 EC2와 문서의 리전 |
| `AWS_ROLE_ARN` | GitHub OIDC가 맡을 IAM 역할 ARN |
| `S3_BUCKET` | 팀별 버킷 이름 (EC2 설정과 동일) |
| `INSTANCE_ID` | 팀별 `i-…` |
| `SSM_DOC` | AWS에 생성한 Command 문서 이름 |
| `EC2_DEPLOY_ENABLED` | 다른 설정을 모두 마친 뒤 `true` |

배포 흐름은 **GitHub Actions → S3 → SSM → EC2/systemd → /health, /version**입니다. JAR 업로드와 SSM 접수만으로 성공 처리하지 않습니다. 서버에서 두 응답을 확인하고, 실패 시 직전 JAR로 링크를 돌려 서비스 재시작을 시도한 후 실행에는 실패를 반환합니다. 학생들에게는 Actions 또는 AWS의 장기 자격 증명을 공유하지 않습니다.

## 수동 배포용 첫 JAR

AWS CLI의 업로드 권한이 있는 강사용 PC에서, 배포할 소스가 커밋되고 작업 디렉터리가 깨끗한 상태로 저장소 루트에서 실행합니다.

```bash
S3_BUCKET='team-lab-bucket-name'
RELEASE_SHA=$(git rev-parse HEAD)
mkdir -p backend/src/main/resources
printf '%s\n' "$RELEASE_SHA" > backend/src/main/resources/version.txt
(cd backend && ./gradlew --no-daemon test bootJar)
aws s3api put-object --bucket "$S3_BUCKET" \
  --key "releases/$RELEASE_SHA/app.jar" --body backend/build/libs/app.jar --if-none-match '*'
rm backend/src/main/resources/version.txt
```

학생에게 배포 키의 SHA를 전달합니다. 배포가 이미 활성화된 공용 저장소에서는 동일한 SHA가 S3에 존재할 수 있으니 새로 덮어쓰지 말고 기존 키를 전달합니다.

수업 전 강사 시연 저장소 또는 조별 환경 하나에서 **PR의 CI → main 배포 → 수동 롤백**을 실제로 한 번 확인합니다. 실습 종료 뒤 배포를 끄고 팀 리소스의 정리 담당자를 확인합니다.
