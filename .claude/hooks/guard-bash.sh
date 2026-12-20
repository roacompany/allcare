#!/bin/bash
# 베이비케어 막기 규칙 — Claude Code 가 Bash 명령을 실행하기 전에 돈다(.claude/settings.json › PreToolUse).
#
# 막는 것
#   ① git 강제 푸시: git push 에 --force · --force-with-lease · -f(-uf 같은 묶음 포함) · +브랜치
#   ② 루트(/)나 홈(~)을 통째로 지우는 rm -r(-rf · -fr · -R · --recursive)
#      홈 아래 폴더를 지우는 것(예: ~/Library/Developer/Xcode/DerivedData/BabyCare-*)은 막지 않는다.
#
# Claude Code 훅 약속
#   받는 것: 표준 입력 JSON — 실행할 명령은 .tool_input.command
#   막을 때: 까닭을 표준 오류에 쓰고 종료 코드 2 → 명령은 실행되지 않고 까닭이 Claude 에게 간다.
#   그 밖  : 종료 코드 0 → 그대로 실행된다.
#   (옛 판은 $TOOL_INPUT 을 읽고 exit 1 로 끝나 아무것도 막지 못했다 — 2026-12-05 고침)
#
# 손으로 시험: echo '{"tool_input":{"command":"git push --force"}}' | bash .claude/hooks/guard-bash.sh; echo $?   # 2
# macOS 기본 bash(3.2)에서 돈다 — 연관 배열 · ${x,,} · set -u 와 빈 배열을 쓰지 않는다.

PUSH_MSG='force push 금지. 일반 push를 사용하세요.'
RM_MSG='위험한 삭제 명령 차단 — 루트(/)나 홈(~)을 통째로 지우는 명령입니다.'

block() {
  printf 'BLOCK: %s\n' "$1" >&2
  exit 2
}

# 루트(/)나 홈(~ · $HOME · 홈의 절대 경로 · ~다른사람) 자체를 가리키면 참.
is_root_or_home() {
  local p=$1
  case "$p" in
    '~' | '~/'*) p="$HOME${p:1}" ;;
    '${HOME}'*) p="$HOME${p:7}" ;;
    '$HOME'*) p="$HOME${p:5}" ;;
  esac
  while :; do # 끝의 / · /. · /* 를 걷는다 — "/*" 와 "~/" 도 통째다
    case "$p" in
      */) p=${p%/} ;;
      */.) p=${p%/.} ;;
      */\*) p=${p%/\*} ;;
      *) break ;;
    esac
  done
  [ -z "$p" ] && return 0
  [ -n "$HOME" ] && [ "$p" = "$HOME" ] && return 0
  case "$p" in
    '~'*) case "$p" in */*) ;; *) return 0 ;; esac ;;
  esac
  return 1
}

input=$(cat)
# 명령을 ; && || | & ( ) ` 줄바꿈에서 토막 낸다 — 토막마다 맨 앞 낱말이 실제로 도는 명령이다.
if ! segments=$(printf '%s' "$input" | jq -r '.tool_input.command // "" | splits("&&|\\|\\||[;&|()\n`]")' 2>/dev/null); then
  echo "막기 규칙: 명령을 읽지 못했습니다(jq). 강제 푸시·루트/홈 삭제 검사를 건너뜁니다." >&2
  exit 1
fi

dq='"'
sq="'"
while IFS= read -r seg; do
  seg=${seg//$dq/}
  seg=${seg//$sq/}
  read -ra toks <<<"$seg"
  n=${#toks[@]}
  [ "$n" -eq 0 ] && continue

  # 앞에 붙는 말(sudo · env · VAR=값 · bash -c 등)을 건너뛰어 실제 명령 낱말을 찾는다.
  i=0
  while [ "$i" -lt "$n" ]; do
    w=${toks[i]}
    case "$w" in
      sudo | env | command | exec | nohup | time | eval | '{' | '!') i=$((i + 1)) ;;
      sh | bash | zsh)
        if [ $((i + 1)) -lt "$n" ]; then
          case "${toks[i + 1]}" in
            -*c*) i=$((i + 2)) ;;
            *) break ;;
          esac
        else
          break
        fi
        ;;
      [A-Za-z_]*=*) i=$((i + 1)) ;;
      *) break ;;
    esac
  done
  [ "$i" -ge "$n" ] && continue
  word=${toks[i]}
  word=${word##*/} # /bin/rm → rm

  # ① git 강제 푸시
  if [ "$word" = git ]; then
    j=$((i + 1))
    sub=
    while [ "$j" -lt "$n" ]; do
      t=${toks[j]}
      case "$t" in
        -C | -c | --git-dir | --work-tree | --namespace | --config-env) j=$((j + 2)) ;;
        -*) j=$((j + 1)) ;;
        *)
          sub=$t
          break
          ;;
      esac
    done
    if [ "$sub" = push ]; then
      k=$((j + 1))
      while [ "$k" -lt "$n" ]; do
        t=${toks[k]}
        case "$t" in
          --force | --force=* | --force-with-lease | --force-with-lease=*) block "$PUSH_MSG" ;;
          --*) ;;
          -*f*) block "$PUSH_MSG" ;;
          +?*) block "$PUSH_MSG" ;;
        esac
        k=$((k + 1))
      done
    fi
  fi

  # ② 루트/홈 통째 삭제
  if [ "$word" = rm ]; then
    recursive=0
    ended=0
    hit=
    k=$((i + 1))
    while [ "$k" -lt "$n" ]; do
      t=${toks[k]}
      if [ "$ended" -eq 0 ]; then
        case "$t" in
          --)
            ended=1
            k=$((k + 1))
            continue
            ;;
          --recursive)
            recursive=1
            k=$((k + 1))
            continue
            ;;
          --*)
            k=$((k + 1))
            continue
            ;;
          -?*)
            case "$t" in *[rR]*) recursive=1 ;; esac
            k=$((k + 1))
            continue
            ;;
        esac
      fi
      if [ -z "$hit" ] && is_root_or_home "$t"; then hit=$t; fi
      k=$((k + 1))
    done
    if [ "$recursive" -eq 1 ] && [ -n "$hit" ]; then block "$RM_MSG"; fi
  fi
done <<<"$segments"

exit 0
