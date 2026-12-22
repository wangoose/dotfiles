#!/usr/bin/env bash
# ~/.INTENT.md [강제] 항목 가드(yadm dotfiles 전용). Claude Code PreToolUse(Bash) Hook으로 실행한다.
# 연결: yadm bootstrap이 ~/.agents/clients/claude-code-anthropic/hooks/pre-bash/에 이 파일을 가리키는 링크를 만들고 ~/.agents의 .git/info/exclude에 추가한다.
# 입력: stdin JSON. 종료 코드 2 = 차단(stderr가 Claude에게 전달), 0 = 통과.
# yadm 명령과 ~/Library 삭제에만 반응하므로 다른 프로젝트에는 사실상 영향이 없다.
# 문자열 매칭 가드다. 보안 경계가 아니라 에이전트 실수 방지 장치다.
set -euo pipefail

# jq가 없으면 검사할 수 없다. 조용히 통과시키지 않고 비차단 오류(종료 코드 1)로 알린다.
command -v jq >/dev/null 2>&1 || { echo "dotfiles-guard: jq가 없어 ~/.INTENT.md [강제] 항목을 검사하지 못했다" >&2; exit 1; }

input=$(cat)
[[ $(jq -r '.tool_name // ""' <<<"$input") == "Bash" ]] || exit 0
cmd=$(jq -r '.tool_input.command // ""' <<<"$input")

block() {
  echo "~/.INTENT.md [강제] 항목 위반: $1" >&2
  exit 2
}

# [강제] yadm의 원격 이력이나 로컬 파일을 강제로 덮어쓰거나 지우지 않는다.
if [[ $cmd == *"yadm "* ]]; then
  case "$cmd" in
    *"yadm push"*" --force"* | *"yadm push"*" -f"*)
      block "yadm 원격 이력을 강제로 덮어쓰지 않는다" ;;
    *"yadm reset"*" --hard"* | *"yadm checkout -- "* | *"yadm checkout ." | *"yadm checkout . "* | *"yadm clean"*)
      block "yadm 로컬 파일을 강제로 덮어쓰지 않는다" ;;
  esac
  if [[ $cmd == *"yadm rm "* && $cmd != *"--cached"* ]]; then
    block "yadm rm은 --cached로만 쓴다(작업 트리 파일 삭제 금지)"
  fi
  if [[ $cmd == *"yadm restore "* && $cmd != *"--staged"* ]]; then
    block "yadm restore로 로컬 파일을 덮어쓰지 않는다"
  fi
fi

# [강제] macOS ~/Library 아래 기존 앱 설정을 삭제하지 않는다(mv로 백업·이동은 허용).
# 명령 시작 또는 ; & | ( 공백 뒤에 오는 rm·rmdir·unlink만 본다("perform " 같은 부분 문자열 오탐 방지).
delete_re='(^|[;&|([:space:]])(rm|rmdir|unlink)[[:space:]][^;&|]*Library'
if [[ $cmd =~ $delete_re ]]; then
  block "~/Library 아래 앱 설정을 삭제하지 않는다(백업·이동은 mv 사용)"
fi

# [강제] SSH 키·GPG 키·토큰·인증 파일 같은 비밀값을 저장소에 추가하지 않는다.
if [[ $cmd == *"yadm add"* ]]; then
  case "$cmd" in
    *"yadm add"*" -A"* | *"yadm add"*" --all"* | *"yadm add ." | *"yadm add . "*)
      block "홈 전체 일괄 추가 금지(비밀값 유입 위험). 파일을 하나씩 지정한다" ;;
    *".ssh"* | *".gnupg"* | *"id_rsa"* | *"id_ed25519"* | *".pem"* | *".p12"* | *".key"* | *".env"* | *".netrc"* | *".aws/"* | *"credentials"* | *"token"* | *"secret"*)
      block "비밀값으로 보이는 파일을 저장소에 추가하지 않는다" ;;
  esac
fi

exit 0
