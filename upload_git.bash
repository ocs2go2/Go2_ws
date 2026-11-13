#!/usr/bin/env bash
# Usage: bash upload_git.bash
# Prompts for a separate commit message for each repository with changes.
# Commits all non-ignored changes, then pushes each repository to org/main.
set -euo pipefail
export GIT_PAGER=cat

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

repos=(
  ocs2_ros2/submodules/plane_segmentation_ros2
  ocs2_ros2
  quadruped_ros2_control
  unitree_mujoco
  unitree_ros2
  unitree_sdk2
  .
)

trap 'printf "\n업로드 중단: %s (줄 %s). 오류를 해결한 뒤 다시 실행하세요.\n" "${repo:-preflight}" "$LINENO" >&2' ERR

# Check local prerequisites before creating any commits.
for repo in "${repos[@]}"; do
  if [[ ! -e "$repo/.git" ]]; then
    printf 'Git 저장소가 없습니다: %s\n' "$repo" >&2
    exit 1
  fi
  git -C "$repo" remote get-url org >/dev/null
  git -C "$repo" var GIT_AUTHOR_IDENT >/dev/null
done

for repo in "${repos[@]}"; do
  printf '\n>>> %s\n' "$repo"

  if [[ "$repo" == unitree_mujoco ]]; then
    # Keep locally built simulator binary changes out of the commit.
    git -C "$repo" add -A -- . ':!simulate/mujoco'
    git -C "$repo" restore --staged -- simulate/mujoco
  else
    git -C "$repo" add -A
  fi

  if ! git -C "$repo" diff --cached --quiet; then
    git -C "$repo" diff --cached --stat
    while true; do
      printf '[%s] 커밋 메시지를 입력하세요: ' "$repo"
      if ! IFS= read -r message; then
        printf '\n입력이 종료되어 업로드를 중단합니다.\n' >&2
        exit 1
      fi
      if [[ "$message" =~ [^[:space:]] ]]; then
        break
      fi
      printf '커밋 메시지는 비워둘 수 없습니다.\n' >&2
    done
    git -C "$repo" commit -m "$message"
  fi

  git -C "$repo" push org HEAD:refs/heads/main
done

printf '\n전체 push 완료\n'
git status --short
