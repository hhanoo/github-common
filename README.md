# github-common

GitHub Actions 기반의 재사용 가능한 공용 워크플로우

[![GitHub Actions](https://img.shields.io/badge/GitHub_Actions-2088FF?logo=githubactions&logoColor=white)](https://docs.github.com/en/actions)
[![Bash](https://img.shields.io/badge/Bash-4.0+-4EAA25?logo=gnubash&logoColor=white)](https://www.gnu.org/software/bash/)
[![License](https://img.shields.io/badge/License-MIT-yellow?logo=opensourceinitiative&logoColor=white)](LICENSE)

---

## 목차

- [개요](#개요)
- [프로젝트 구조](#프로젝트-구조)
- [워크플로우](#워크플로우)
  - [Docker Build](#docker-build)
  - [Release](#release)
- [버전 정책](#버전-정책)
- [패키지 버전 검사](#패키지-버전-검사)
- [라이선스](#라이선스)
- [Maintainer](#maintainer)

---

## 개요

### 목적

`github-common`은 여러 저장소에서 공통으로 사용할 수 있는 GitHub Actions 워크플로우를 제공하는 공용 저장소입니다.

- Docker 이미지 빌드 및 Docker Hub 푸시를 자동화
- 릴리즈 노트 생성과 GitHub Release 생성을 자동화
- 하나의 저장소에서 CI/CD 로직을 관리하여 여러 프로젝트에 동일한 동작 보장

### 주요 구성요소

- **Reusable Workflow** (YAML): Docker 빌드/푸시, 릴리즈 생성을 오케스트레이션
- **Script** (Bash): 커밋 기반 릴리즈 노트 생성, 패키지 버전 검사, 이동 태그 계산
- **Self-managed Workflow** (YAML): 이동 태그 자동 갱신(`move-major-tag.yml`), 자체 검사(`ci.yml`)

---

## 프로젝트 구조

```
github-common/
├── .github/
│   ├── dependabot.yml                  # Actions 버전 월간 갱신
│   └── workflows/
│       ├── docker-build-reusable.yml   # Docker 빌드/푸시 워크플로우
│       ├── release-reusable.yml        # 릴리즈 생성 워크플로우
│       ├── move-major-tag.yml          # vX 이동 태그 자동 갱신
│       └── ci.yml                      # actionlint, shellcheck, 시험
├── scripts/
│   ├── generate_release_notes.sh       # 릴리즈 노트 생성
│   ├── check_package_versions.sh       # package.xml 버전 검사
│   └── major_tag.sh                    # vX.Y.Z → vX 계산
├── tests/                              # 스크립트 시험
└── README.md
```

---

## 워크플로우

| 워크플로우   | 파일                        | 용도                                  |
| ------------ | --------------------------- | ------------------------------------- |
| Docker Build | `docker-build-reusable.yml` | Docker 이미지 빌드 및 Docker Hub 푸시 |
| Release      | `release-reusable.yml`      | 태그 기반 GitHub Release 생성         |

---

### Docker Build

Docker 이미지를 빌드하고 Docker Hub에 푸시하는 재사용 워크플로우입니다.

```
┌──────────────────────────────────┐
│       Calling Repository         │
│  (Dockerfile change → workflow)  │
└────────────────┬─────────────────┘
                 │
                 v
┌──────────────────────────────────┐
│    docker-build-reusable.yml     │
│                                  │
│  1. Checkout source              │
│  2. Set up Docker Buildx         │
│  3. Login to Docker Hub          │
│  4. Build & Push (matrix)        │
└──────────────────────────────────┘
```

<details>
<summary><b>사전 준비</b></summary>

#### 1. GitHub Secrets 등록

호출할 저장소의 **Settings > Secrets and variables > Actions**에 등록합니다.

| Secret               | 값                                                                                                    |
| -------------------- | ----------------------------------------------------------------------------------------------------- |
| `DOCKERHUB_USERNAME` | Docker Hub 사용자명                                                                                   |
| `DOCKERHUB_TOKEN`    | Docker Hub Access Token ([생성 방법](https://docs.docker.com/security/for-developers/access-tokens/)) |

#### 2. 이미지 설정 파일 생성

호출할 저장소에 `.github/docker-images.json` 파일을 생성합니다.

```json
[
  {
    "tag": "my-image",
    "repo": "username/my-repo",
    "path": "path/to/dockerfile/dir"
  }
]
```

| 필드   | 설명                                                                  |
| ------ | --------------------------------------------------------------------- |
| `tag`  | Docker Hub 이미지 태그                                                |
| `repo` | Docker Hub 레지스트리 (`username/repo`)                               |
| `path` | Dockerfile이 위치한 디렉토리 경로 (변경 감지 및 빌드 컨텍스트로 사용) |

</details>

<details>
<summary><b>호출 워크플로우 예시</b></summary>

호출할 저장소에 `.github/workflows/docker-build.yml` 파일을 추가합니다.

```yaml
name: Docker Build

on:
  push:
    branches: [main]
    paths: ["path/to/**"]

  workflow_dispatch:
    inputs:
      images:
        description: 'Image tags to build (comma-separated or "all")'
        required: false
        default: "all"

concurrency:
  group: docker-build-${{ github.ref }}
  cancel-in-progress: true

jobs:
  detect-changes:
    runs-on: ubuntu-22.04
    outputs:
      matrix: ${{ steps.matrix.outputs.matrix }}
      has_images: ${{ steps.matrix.outputs.has_images }}

    steps:
      - uses: actions/checkout@v4

      - name: Detect changes and build matrix
        id: matrix
        env:
          EVENT: ${{ github.event_name }}
          INPUT: ${{ github.event.inputs.images }}
        run: |
          DEFS=$(cat .github/docker-images.json)

          if [[ "${EVENT}" == "workflow_dispatch" ]]; then
            if [[ "${INPUT}" == "all" ]]; then
              SELECTED="${DEFS}"
            else
              TAGS=$(echo "${INPUT}" | tr ',' '\n' | sed 's/^ *//;s/ *$//' | jq -R . | jq -sc .)
              SELECTED=$(echo "${DEFS}" | jq --argjson t "${TAGS}" \
                '[.[] | select(.tag as $t | $ARGS.named.t | index($t))]' --jsonargs)
            fi
          else
            CHANGED_FILES=$(git diff --name-only HEAD~1 HEAD 2>/dev/null || git diff --name-only HEAD)
            SELECTED=$(echo "${DEFS}" | jq --arg files "${CHANGED_FILES}" '
              ($files | split("\n") | map(select(length > 0))) as $f |
              [.[] | select(.path as $p | $f | any(startswith($p)))]')
          fi

          MATRIX=$(echo "${SELECTED}" | jq -c .)
          echo "matrix=${MATRIX}" >> $GITHUB_OUTPUT
          echo "has_images=$(echo "${MATRIX}" | jq -r 'if length > 0 then "true" else "false" end')" >> $GITHUB_OUTPUT

  build:
    needs: detect-changes
    if: needs.detect-changes.outputs.has_images == 'true'
    uses: hhanoo/github-common/.github/workflows/docker-build-reusable.yml@v1
    with:
      images: ${{ needs.detect-changes.outputs.matrix }}
    secrets:
      DOCKERHUB_USERNAME: ${{ secrets.DOCKERHUB_USERNAME }}
      DOCKERHUB_TOKEN: ${{ secrets.DOCKERHUB_TOKEN }}
```

</details>

<details>
<summary><b>사용법</b></summary>

#### 자동 빌드

Dockerfile을 수정하고 main에 push하면 변경된 이미지만 자동으로 빌드/푸시됩니다.

```bash
git add .
git commit -m "[build] Docker 이미지 업데이트"
git push origin main
```

#### 수동 빌드

GitHub Actions 탭에서 **Run workflow**로 실행합니다.

- **전체 빌드**: `all` (기본값)
- **특정 이미지만**: 쉼표로 구분 (예: `my-image,other-image`)

#### 이미지 추가

`.github/docker-images.json`에 항목만 추가하면 됩니다. 워크플로우 파일은 수정할 필요 없습니다.

```json
{
  "tag": "new-image",
  "repo": "username/my-repo",
  "path": "path/to/new-image"
}
```

#### Runner 커스터마이징

```yaml
build:
  uses: hhanoo/github-common/.github/workflows/docker-build-reusable.yml@v1
  with:
    images: ${{ needs.detect-changes.outputs.matrix }}
    runner: ubuntu-24.04
  secrets:
    DOCKERHUB_USERNAME: ${{ secrets.DOCKERHUB_USERNAME }}
    DOCKERHUB_TOKEN: ${{ secrets.DOCKERHUB_TOKEN }}
```

</details>

---

### Release

태그 푸시 또는 Run workflow 버튼 실행 시 커밋 메시지를 분석하여 GitHub Release를 자동 생성하는 재사용 워크플로우입니다.

```
┌──────────────────────────────────┐
│       Calling Repository         │
│    (tag push → workflow_call)    │
└────────────────┬─────────────────┘
                 │
                 v
┌──────────────────────────────────┐
│      release-reusable.yml        │
│                                  │
│  1. Checkout (full history)      │
│  2. Extract tag name             │
│  3. Generate release notes ──────┼──┐
│  4. Create GitHub Release        │  │
└──────────────────────────────────┘  │
                                      │
                  ┌───────────────────┘
                  v
┌──────────────────────────────────┐
│ scripts/generate_release_notes.sh│
│                                  │
│  - Find previous tag             │
│  - Collect commits               │
│  - Classify by type              │
│  - Build RELEASE_NOTES.md        │
└──────────────────────────────────┘
```

<details>
<summary><b>호출 워크플로우 예시</b></summary>

호출할 저장소에 `.github/workflows/release.yml` 파일을 추가합니다.

```yaml
name: Release

on:
  push:
    tags:
      - "v*"

concurrency:
  group: release-${{ github.ref }}
  cancel-in-progress: true

permissions:
  contents: write

jobs:
  release:
    uses: hhanoo/github-common/.github/workflows/release-reusable.yml@v1
```

태그를 푸시하면 자동으로 릴리즈가 생성됩니다.

```bash
git tag v1.0.0
git push origin v1.0.0
```

</details>

<details>
<summary><b>버튼 릴리즈 (Run workflow)</b></summary>

Actions 탭의 **Run workflow** 버튼으로 버전 계산, 버전 파일 수정, 커밋, 태그, 빌드 검증, 푸시, GitHub Release 생성을 한 번에 수행합니다.  
버튼은 기본 브랜치에서만 동작하며, 다른 브랜치에서 실행하면 실패합니다.

#### 호출 워크플로우 예시

```yaml
name: Release
run-name: "${{ github.event_name == 'push' && format('Tag release {0}', github.ref_name) || inputs['e.g. 1.5.0 makes tag v1.5.0'] != '' && format('Manual release: version {0}', inputs['e.g. 1.5.0 makes tag v1.5.0']) || format('Manual release: {0} bump', (startsWith(inputs['from latest tag, ▲ goes up by 1'], 'major') && 'major' || startsWith(inputs['from latest tag, ▲ goes up by 1'], 'minor') && 'minor' || 'patch')) }}"

on:
  push:
    tags:
      - "v*"
  workflow_dispatch:
    inputs:
      "from latest tag, ▲ goes up by 1":
        description: "Bump type"
        type: choice
        options:
          - "patch: fix (x.y.▲)"
          - "minor: feature (x.▲.0)"
          - "major: breaking (▲.0.0)"
        default: "patch: fix (x.y.▲)"
      "e.g. 1.5.0 makes tag v1.5.0":
        description: "Exact version (optional)"
        type: string
        required: false

concurrency:
  group: release-${{ github.repository }}
  cancel-in-progress: false

permissions:
  contents: write

jobs:
  release:
    uses: hhanoo/github-common/.github/workflows/release-reusable.yml@v1
    with:
      bump: ${{ startsWith(inputs['from latest tag, ▲ goes up by 1'], 'major') && 'major' || startsWith(inputs['from latest tag, ▲ goes up by 1'], 'minor') && 'minor' || 'patch' }}
      version: ${{ inputs['e.g. 1.5.0 makes tag v1.5.0'] }}
```

#### 입력

| 입력      | 기본값          | 설명                                                    |
| --------- | --------------- | ------------------------------------------------------- |
| `runner`  | `ubuntu-latest` | 릴리즈 job을 실행할 runner 라벨                         |
| `bump`    | `patch`         | 올릴 자리(`patch`, `minor`, `major`), 빈 값이면 `patch` |
| `version` | 빈 값           | 정확한 `X.Y.Z`(`v` 제외), 값이 있으면 `bump`보다 우선   |
| `test`    | `false`         | `true`이면 빌드 검증 뒤 `colcon test` 실행              |

`bump`와 `version`은 버튼 실행에서만 쓰며, 태그 푸시에서는 무시합니다.

호출 워크플로우의 버튼 입력 이름(`from latest tag, ▲ goes up by 1`, `e.g. 1.5.0 makes tag v1.5.0`)은 버튼 창에서 칸 아래 안내 문구로 보이도록 지은 것입니다.  
올릴 자리 항목은 최신 태그에서 ▲ 자리가 1 오르고 그 아래 자리가 0이 된다는 뜻이며, 직접 지정하는 버전은 `v` 없이 `1.5.0`처럼 입력합니다.  
호출 워크플로우는 선택한 항목의 첫 단어를 `bump`로, 직접 입력한 값을 `version`으로 넘깁니다.  
명령줄에서는 `gh workflow run release.yml -f "from latest tag, ▲ goes up by 1=minor: feature (x.▲.0)"`처럼 항목 문구 전체를 넘깁니다.

#### 실행 순서

1. 기본 브랜치인지 확인합니다.
2. 이전 정식 태그에서 새 버전을 계산합니다.
3. 버전 파일을 수정하고, 바뀐 것이 있으면 github-actions[bot]이 `[chore] Bump package versions to X.Y.Z` 커밋을 만듭니다.
4. `vX.Y.Z` 태그를 로컬에 만들고 패키지 버전 검사를 합니다.
5. 빌드 검증을 합니다.
6. 브랜치와 태그를 `git push --atomic` 한 번으로 푸시합니다.
7. 릴리즈 노트를 만들고 GitHub Release를 생성합니다.

**수정하는 버전 파일**

이전 정식 태그의 버전과 같은 값만 새 버전으로 바꿉니다. git이 추적하는 파일만 대상입니다.

| 파일             | 수정 위치                                |
| ---------------- | ---------------------------------------- |
| `package.xml`    | `<version>`                              |
| `setup.py`       | `version=`                               |
| `pyproject.toml` | `[project]`, `[tool.poetry]`의 `version` |
| Qt `.pro`        | `VERSION =`                              |
| `CMakeLists.txt` | `project(... VERSION ...)`               |

#### 빌드 검증

푸시 전에 `docker/commands.sh`의 `build()`를 컨테이너에서 실행합니다. 태그 푸시 실행에서도 같은 검증을 합니다.

| 모드    | 조건                                                                                                             | 동작                          |
| ------- | ---------------------------------------------------------------------------------------------------------------- | ----------------------------- |
| `skip`  | `docker/commands.sh`에 `build()`가 없음                                                                          | 검증을 건너뜀                 |
| `pull`  | `hhanoo/docker_images`의 `.github/docker-images.json`에 저장소가 있고, `source_ref` 이후 `docker/`가 바뀌지 않음 | Docker Hub 이미지를 받아 사용 |
| `build` | 그 외                                                                                                            | `docker/Dockerfile`로 빌드    |

- 저장소를 `/ros2_ws`에 마운트하고 entrypoint를 거치지 않습니다.
- `import-deps`가 있으면 먼저 실행하고, 이어서 `build`를 실행합니다. `test: true`이면 `colcon test`까지 실행합니다.
- `docker/config.sh`가 없으면 빈 파일을 만듭니다.

`import-deps`는 `docker/commands.sh`에 두는 선택 함수로, 저장소 자신의 위치로 `vcs import`를 실행합니다.

```bash
import-deps() {
  vcs import src < deps.repos
}
```

#### 실패했을 때

푸시 전에 실패하면(버전 계산, 버전 검사, 빌드 검증) 아무것도 푸시되지 않으므로 원인을 고치고 버튼을 다시 누르면 됩니다.  
푸시 중 기본 브랜치가 바뀌어 거절되어도 `--atomic`이므로 태그가 올라가지 않습니다.  
버튼을 연달아 눌러 앞 실행이 끝나기 전에 다음 실행이 대기하면, 다음 실행은 버튼을 누른 시점의 커밋으로 작업하므로 푸시에서 거절되고 아무것도 바뀌지 않습니다. 앞 실행이 끝난 뒤 버튼을 다시 누르세요.  
버튼 실행에서 푸시 뒤 단계(릴리즈 생성)가 실패하면 커밋과 태그는 이미 올라가 있습니다. 버튼을 다시 누르면 다음 patch 버전이 새로 만들어지고 Re-run은 "Tag already exists" 오류로 실패합니다.  
이때는 이미 올라간 태그에 `gh release create vX.Y.Z --title vX.Y.Z --generate-notes` 또는 GitHub의 Releases 화면으로 릴리즈를 직접 만드세요.  
태그 푸시 실행이 빌드 검증에서 실패한 경우도 태그는 남아 있으므로 Re-run으로 릴리즈를 만드세요.  
빌드 검증의 `docker build`가 Ubuntu apt 미러의 일시적 오류(`404 Not Found`, `Mirror sync in progress?`)로 실패할 수 있으며, 이때는 잠시 뒤 Re-run 하세요.  
같은 저장소의 실행은 하나씩 처리되며 대기 중인 실행은 하나만 유지되므로, 짧은 시간에 태그를 3개 이상 연달아 푸시하면 중간 실행이 취소될 수 있습니다. 취소된 실행은 Re-run 하세요.  
버튼 릴리즈 뒤에는 봇이 커밋을 만들었으므로 로컬 저장소에서 `git pull`이 필요합니다.

</details>

<details>
<summary><b>커밋 컨벤션</b></summary>

릴리즈 노트가 정확하게 분류되려면 커밋 메시지가 다음 형식 중 하나를 따라야 합니다.

```
[type] Subject
```

```
type: Subject
```

예시:

```
[feature] 사용자 인증 기능 추가
fix: 로그인 시 토큰 만료 오류 수정
[!hotfix] 결제 금액 계산 오류 긴급 수정
```

#### 커밋 타입 분류표

| 커밋 타입                      | 릴리즈 노트 섹션 |
| ------------------------------ | ---------------- |
| `feature`, `feat`              | Features         |
| `fix`                          | Fixes            |
| `perf`                         | Improvements     |
| `refactor`                     | Improvements     |
| `cleanup`                      | Improvements     |
| `docs`, `doc`                  | Documentation    |
| `!breaking change`, `breaking` | Breaking Changes |
| `!hotfix`, `hotfix`            | Hotfix           |
| `build`                        | Maintenance      |
| `design`                       | Maintenance      |
| `style`                        | Maintenance      |
| `comment`                      | Maintenance      |
| `test`, `tests`                | Maintenance      |
| `chore`                        | Maintenance      |
| `rename`                       | Maintenance      |
| `remove`                       | Maintenance      |
| `setting`, `settings`          | Maintenance      |
| `merge`                        | 넣지 않음        |

`merge` 커밋, 형식을 따르지 않는 커밋, 버튼 릴리즈가 만드는 `Bump package versions to …` 커밋은 노트에 넣지 않습니다.  
`Maintenance`를 뺀 절이 하나도 없으면 첫 줄 아래에 `No user-facing changes in this release.`를 적습니다.

</details>

<details>
<summary><b>릴리즈 노트 출력 구조</b></summary>

생성되는 `RELEASE_NOTES.md`는 다음 구조를 따르며, 각 절의 항목은 오래된 커밋부터 나열하고 끝에 커밋으로 이동하는 짧은 해시 링크를 붙입니다.

```markdown
Changes since `v1.1.0`.

## Breaking Changes

- Change API response format ([a1b2c3d](https://github.com/<owner>/<repo>/commit/a1b2c3d...))

## Features

- Add user authentication ([b2c3d4e](https://github.com/<owner>/<repo>/commit/b2c3d4e...))

## Fixes

- Fix token expiry on login ([c3d4e5f](https://github.com/<owner>/<repo>/commit/c3d4e5f...))

## Maintenance

- Pin base image tag ([d4e5f6a](https://github.com/<owner>/<repo>/commit/d4e5f6a...))

---

**Full Changelog**: https://github.com/<owner>/<repo>/compare/v1.1.0...v1.2.0
```

</details>

<details>
<summary><b>설정</b></summary>

#### Runner 커스터마이징

호출 측에서 `runner` 입력값으로 실행 환경을 지정할 수 있습니다.

```yaml
jobs:
  release:
    uses: hhanoo/github-common/.github/workflows/release-reusable.yml@v1
    with:
      runner: ubuntu-24.04
```

#### Pre-release 자동 감지

태그에 `-beta` 또는 `-rc`가 포함되면 GitHub Release가 pre-release로 생성됩니다.

```bash
git tag v1.0.0-beta.1   # pre-release
git tag v1.0.0-rc.1     # pre-release
git tag v1.0.0          # 정식 release
```

</details>

---

## 버전 정책

개발은 `main`에서 진행하고, 배포는 `vX.Y.Z` 태그 푸시로 수행합니다.  
`vX.Y.Z` 태그를 푸시하면 `move-major-tag.yml`이 `vX` 태그를 같은 커밋으로 자동 이동합니다.  
호출 측은 `@v1`처럼 이동 태그를 지정하여 호환되는 최신 버전을 사용합니다.  
`-rc`, `-beta` 같은 사전 릴리즈 태그는 이동 태그를 변경하지 않습니다.  
고정 태그 `vX.Y.Z`는 한번 푸시하면 옮기지 않으며, 고칠 것이 있으면 다음 번호로 새로 찍습니다.

이동 태그를 이전 버전으로 되돌리려면 다음 명령을 실행하세요.

```bash
git tag -f v1 'vX.Y.Z^{}' && git push -f origin v1
```

---

## 패키지 버전 검사

릴리즈 워크플로우는 태그 푸시와 버튼 실행 시 모든 `package.xml`의 `<version>`을 이전 정식 릴리즈 태그의 버전과 비교합니다.

**실패 조건**

- `<version>`이 이전 정식 릴리즈 태그의 버전(`v` 제외)과 같은 `package.xml`이 존재하는 경우

**건너뛰는 경우**

- 푸시한 태그가 `-rc`, `-beta` 같은 사전 릴리즈 태그인 경우
- 이전 정식 릴리즈 태그(`vX.Y.Z`, 하이픈 없음)가 없는 경우
- 저장소에 `package.xml`이 없는 경우

실패한 뒤 버전을 올려 같은 태그를 다시 찍으려면 다음 명령을 실행하세요.

```bash
git tag -d vX.Y.Z
git push origin :refs/tags/vX.Y.Z
# package.xml 버전을 올려 커밋한 뒤
git tag vX.Y.Z
git push origin vX.Y.Z
```

---

## 라이선스

이 프로젝트는 MIT 라이선스로 배포됩니다. 자세한 내용은 [LICENSE](LICENSE) 파일을 참조하세요.

---

## Maintainer

hhanoo (woo980711@gmail.com)
