#!/usr/bin/env bash
# EARTH LIVE KOREA → GitHub Pages 배포 (idempotent)
# 사용법: bash projects/tjsgur0916-droid.github.io/deploy.sh
# 사전조건: GitHub 계정 tjsgur0916-droid 에 'tjsgur0916-droid.github.io' 저장소가 있어야 함
set -u
OWNER="tjsgur0916-droid"
REPO="${OWNER}.github.io"
SITE="https://${OWNER}.github.io/"
DIR="$(cd "$(dirname "$0")" && pwd)"
FAIL=0

say() { printf '%s\n' "$*"; }

# 1) 저장소 존재 확인 (없으면 여기서 안내하고 종료)
if ! gh repo view "${OWNER}/${REPO}" --json name,visibility,url >/tmp/repo.json 2>/tmp/repo.err; then
  say "BLOCKED: 저장소 ${OWNER}/${REPO} 가 아직 없습니다."
  say "  생성 링크: https://github.com/new?name=${REPO}  (Public, README 체크 불필요)"
  say "  gh 오류: $(head -c 300 /tmp/repo.err)"
  exit 3
fi
say "OK 저장소 확인: $(cat /tmp/repo.json)"

# 2) 로컬 커밋 상태 확인
cd "${DIR}" || exit 1
say "로컬 HEAD: $(git log --oneline -1)"
# 서버가 없어도 파일이 그대로인지 확인(치환 1곳 외 변경 없음)
if [ -f index.html ] && grep -q 'tjsgur0916-droid.github.io' index.html; then
  say "OK index.html 준비됨 ($(wc -c <index.html) bytes)"
else
  say "FAIL index.html 누락"; exit 5
fi

# 3) 푸시 (이미 푸시돼 있으면 no-op)
git remote remove origin >/dev/null 2>&1
git remote add origin "https://github.com/${OWNER}/${REPO}.git"
git fetch origin --prune >/dev/null 2>&1
# 저장소를 README로 만들었어도 충돌 없이 합치기(우리 파일 내용 우선)
if git rev-parse --verify origin/main >/dev/null 2>&1; then
  git merge --allow-unrelated-histories -X ours -m "Merge remote initial commit" origin/main >/dev/null 2>&1 \
    || { git checkout --ours . >/dev/null 2>&1; git add -A; git commit -q -m "Merge remote initial commit"; }
  say "OK 원격 초기 커밋 병합"
fi
git branch --set-upstream-to=origin/main main >/dev/null 2>&1
if git push -u origin main 2>/tmp/push.err; then
  say "OK push origin main"
else
  say "FAIL push: $(head -c 500 /tmp/push.err)"
  FAIL=1
fi

# 4) Pages 활성화 시도 (이미 켜져 있으면 409/200)
PAGES_SRC="$(gh api "repos/${OWNER}/${REPO}/pages" --jq '.source.branch + " " + .source.path + " " + .status' 2>/tmp/pages.err)"
if [ -n "${PAGES_SRC}" ]; then
  say "OK Pages 이미 설정됨: ${PAGES_SRC}"
else
  if gh api -X POST "repos/${OWNER}/${REPO}/pages" \
      -f 'source[branch]=main' -f 'source[path]=/' >/tmp/pages_post.json 2>/tmp/pages_post.err; then
    say "OK Pages 활성화 요청 성공"
  else
    say "WARN Pages API 실패: $(head -c 400 /tmp/pages_post.err)"
    say "  수동 1회: Settings → Pages → Source 'Deploy from a branch' → main / (root) → Save"
    FAIL=1
  fi
fi

# 5) 실제 HTTP 200 확인 (최대 4분)
for i in $(seq 1 24); do
  CODE="$(curl -s -o /tmp/site.html -w '%{http_code}' -L "${SITE}" 2>/dev/null)"
  if [ "${CODE}" = "200" ]; then
    say "LIVE HTTP ${CODE} ${SITE} ($(wc -c </tmp/site.html) bytes)"
    grep -o 'tjsgur0916-droid.github.io' /tmp/site.html | head -1
    exit ${FAIL}
  fi
  sleep 10
done
say "PENDING: 아직 HTTP ${CODE:-?} — Pages 첫 빌드는 보통 40초~2분, 최초 배포는 몇 분 걸릴 수 있음"
exit 4
