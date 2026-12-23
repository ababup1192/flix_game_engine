#!/bin/bash
# このリポジトリ（engine なら main と全部の worktree・ゲームならそのリポ）から起こされて、親がいなくなったまま残っている
# プロセスを一覧にする。KILL=1 で止める。make strays（mk/common.mk）から呼ぶ。
#
# usage: strays.sh <作業場のフォルダ>
#   環境変数: KILL=1（止める）・AGE=<分>（止めるのはこれより長く走っている物だけ。既定 30）・ROOT=<フォルダ>（根を差し替える）
#             CLAUDE_AGE=<分>（下の claude-sh を止めるのはこれより長く走っている物だけ。既定 360）
#
# 拾う物（どれも「親が launchd（ppid 1）」= 起こした shell や道具が先に終わった物だけ）:
#   chrome   … ヘッドレスの Chrome（--headless と、engine の道具が作る使い捨ての --user-data-dir: fge-web-capture-* / hd2d_cdp_*）
#   server   … python3 -m http.server・jwebserver（今いるフォルダか --directory が根の下）
#   web-serve … bin/fge web-serve（実機の頁を受ける常駐。push・tail は数えない。今いるフォルダが根の下）
#   java など … java・python・bash・fge-go・ffmpeg・Blender で、コマンドの字か今いるフォルダが根の下にある物（ゲームのウィンドウ・描き出し・測り）
#   claude-sh … 親が生きている Claude Code の Bash のシェル（~/.claude/shell-snapshots/ を source する zsh）で、子孫に根か
#               このリポの Claude の scratchpad（/private/tmp/claude-<uid>/<根の道を - でつないだ名>）の物がいる物
#
# WhyNot: 親のいるプロセスは拾わない — make run・make explore-serve を人が端末で流している間は親（make・shell）がいる。
# 取り残された物だけが launchd の子になる。macOS では普段のアプリも ppid 1 なので、名前（java・python…）と根の下かで絞る。
# WhyNot: 止めるのを AGE 分より古い物に限る — ほかの担当が裏で起こしたばかりのウィンドウや測りを止めない。一覧には全部出す。
# WhyNot: claude-sh を親が launchd の物と同じ AGE で止めない — 生きている会話が裏で流す web-serve・監視・門は 1 時間を超える。
# 終わった担当の残りは半日居座る（12 時間・18.9 GB の python3 があった）ので、閾値を別に長く取る。
# WhyNot: 自分の先祖のシェルは拾わない — Claude が make strays を流すシェル自身も claude-sh の形をしている。
set -uo pipefail

dir=$(cd "${1:-.}" && pwd -P)
age_min=${AGE:-30}
root=${ROOT:-}
if [ -z "$root" ]; then
  common=$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)
  if [ -n "$common" ] && [ "$(basename "$common")" = .git ]; then
    root=$(dirname "$common")
  else
    root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null || echo "$dir")
  fi
fi
root=$(cd "$root" 2>/dev/null && pwd -P || echo "$root")
# WhyNot: /private を外した字も見る — macOS の /tmp・/var は /private の別名で、コマンドの字にはどちらでも出る。
root_alt=${root#/private}
# Claude Code の scratchpad は根の道の / と _ と . を - にした名の下に置かれる（担当の測りの道具がここから走る）。
scratch="/private/tmp/claude-$(id -u)/$(printf '%s' "$root" | sed 's#[/_.]#-#g')"
scratch_alt=${scratch#/private}
claude_age_min=${CLAUDE_AGE:-360}

secs_of() { # ps の etime（[[dd-]hh:]mm:ss）を秒に
  awk -v t="$1" 'BEGIN { d = 0; if (index(t, "-")) { split(t, a, "-"); d = a[1]; t = a[2] }
    n = split(t, p, ":"); s = 0; for (i = 1; i <= n; i++) s = s * 60 + p[i]; print d * 86400 + s }'
}
human() { local s=$1; if [ "$s" -ge 86400 ]; then echo "$((s / 86400))d$(((s % 86400) / 3600))h"; elif [ "$s" -ge 3600 ]; then echo "$((s / 3600))h$(((s % 3600) / 60))m"; else echo "$((s / 60))m"; fi; }
under() { case "$1" in "$root"|"$root"/*|"$root_alt"|"$root_alt"/*|"$scratch"|"$scratch"/*|"$scratch_alt"|"$scratch_alt"/*) return 0 ;; esac; return 1; }
mentions() { [[ "$1" == *"$root"* || "$1" == *"$root_alt"* || "$1" == *"$scratch_alt"* ]]; }

# 今いるフォルダを全部のプロセスについて 1 回で引く（1 つずつ lsof を呼ぶと数十秒かかる）。
cwds=$(lsof -a -d cwd -Fpn 2>/dev/null | awk '/^p/ { pid = substr($0, 2) } /^n/ { print pid "\t" substr($0, 2) }')
cwd_of() { printf '%s\n' "$cwds" | awk -F'\t' -v p="$1" '$1 == p { print $2; exit }'; }

found=()
while IFS= read -r line; do
  read -r pid ppid pgid etime cmd <<<"$line"
  [ "$ppid" = 1 ] || continue
  [ "$pid" = "$$" ] && continue
  kind=""; where=""
  case "$cmd" in
    *--type=*) continue ;;
    *--headless*--user-data-dir=*)
      udd=$(printf '%s' "$cmd" | sed -n 's/.*--user-data-dir=\([^ ]*\).*/\1/p')
      case "$udd" in */fge-web-capture-*|*/hd2d_cdp_*) kind=chrome; where=$udd ;; *) under "$udd" && { kind=chrome; where=$udd; } ;; esac ;;
    *fge-go\ web-serve\ *|*fge\ web-serve\ *)
      # 実機の頁を受ける web-serve（push・tail は短く終わる）。今いるフォルダが根の下なら取り残しとして出す。
      case "$cmd" in *web-serve\ push*|*web-serve\ tail*) continue ;; esac
      c=$(cwd_of "$pid")
      if [ -n "$c" ] && under "$c"; then kind=web-serve; where=$c; else continue; fi ;;
    *http.server*|*jwebserver*|*SimpleHTTPServer*)
      d=$(printf '%s' "$cmd" | sed -n 's/.*--directory[ =]\([^ ]*\).*/\1/p')
      c=$(cwd_of "$pid")
      case "$d" in /*) ;; ?*) d="$c/$d" ;; esac
      if { [ -n "$d" ] && under "$d"; } || { [ -n "$c" ] && under "$c"; }; then kind=server; where=${d:-$c}; else continue; fi ;;
  esac
  if [ -z "$kind" ]; then
    exe=${cmd%% *}; exe=${exe##*/}
    case "$exe" in
      java|python|python3|python3.*|Python|bash|sh|zsh|fge-go|flix|ffmpeg|Blender|blender|make|gmake) ;;
      *) continue ;;
    esac
    c=$(cwd_of "$pid")
    if mentions "$cmd"; then kind=$exe; where=$c
    elif [ -n "$c" ] && under "$c"; then kind=$exe; where=$c
    else continue; fi
  fi
  found+=("$pid	$pgid	$(secs_of "$etime")	$kind	$where	$cmd")
done < <(ps -axww -o pid=,ppid=,pgid=,etime=,command=)

# claude-sh: 親が生きている Claude のシェルで、子孫に根か scratchpad の物がいる物。
table=$(ps -axww -o pid=,ppid=,pgid=,etime=,command=)
ancestors=" "; a=$$
while [ -n "$a" ] && [ "$a" != 1 ] && [ "$a" != 0 ]; do ancestors+="$a "; a=$(ps -o ppid= -p "$a" 2>/dev/null | tr -d ' '); done
kids_of() { printf '%s\n' "$table" | awk -v p="$1" '$2 == p { print $1 }'; }
while IFS= read -r line; do
  read -r pid ppid pgid etime cmd <<<"$line"
  [ "$ppid" != 1 ] || continue
  case "$cmd" in *zsh*/.claude/shell-snapshots/snapshot-*|*bash*/.claude/shell-snapshots/snapshot-*) ;; *) continue ;; esac
  case "$ancestors" in *" $pid "*) continue ;; esac
  where=""; queue=$(kids_of "$pid")
  while [ -n "$queue" ] && [ -z "$where" ]; do
    next=""
    for k in $queue; do
      kcmd=$(printf '%s\n' "$table" | awk -v p="$k" '$1 == p { $1 = $2 = $3 = $4 = ""; sub(/^ +/, ""); print; exit }')
      kc=$(cwd_of "$k")
      if mentions "$kcmd" || { [ -n "$kc" ] && under "$kc"; }; then where=${kc:-$(printf '%s' "$kcmd" | cut -c1-100)}; break; fi
      next+=" $(kids_of "$k")"
    done
    queue=$(printf '%s' "$next" | xargs)
  done
  [ -n "$where" ] || continue
  found+=("$pid	$pgid	$(secs_of "$etime")	claude-sh	$where	$cmd")
done <<<"$table"

if [ ${#found[@]} -eq 0 ]; then
  echo "[strays] $root から起こして取り残された物は無い"
  exit 0
fi
echo "[strays] $root から起こして取り残された物（親がいない物と、長く居座る Claude のシェル）: ${#found[@]} 個"
printf '  %-7s %-7s %-9s %s\n' PID 経過 種類 場所
for f in "${found[@]}"; do
  IFS=$'\t' read -r pid pgid s kind where cmd <<<"$f"
  printf '  %-7s %-7s %-9s %s\n' "$pid" "$(human "$s")" "$kind" "${where:-$(printf '%s' "$cmd" | cut -c1-100)}"
done

if [ "${KILL:-}" != 1 ]; then
  echo "  止めるのは make strays KILL=1（${age_min} 分より長く走っている物だけ。AGE=<分> で変える。claude-sh は ${claude_age_min} 分・CLAUDE_AGE=<分>）"
  exit 0
fi

# 止める: chrome とプロセスの組の頭は組ごと、ほかは子ごと。TERM → 3 秒 → まだ居れば KILL（ウィンドウのあるゲームは除く）。
tree() { local p=$1; echo "$p"; for c in $(pgrep -P "$p"); do tree "$c"; done; }
targets=()
for f in "${found[@]}"; do
  IFS=$'\t' read -r pid pgid s kind where cmd <<<"$f"
  limit=$age_min; [ "$kind" = claude-sh ] && limit=$claude_age_min
  [ "$s" -ge $((limit * 60)) ] || { echo "  残す（${limit} 分より新しい）: $pid $kind"; continue; }
  if [ "$pgid" = "$pid" ]; then
    targets+=($(ps -axo pid=,pgid= | awk -v g="$pgid" '$2 == g { print $1 }'))
  else
    targets+=($(tree "$pid"))
  fi
done
if [ ${#targets[@]} -eq 0 ]; then echo "[strays] 止めた物は無い"; exit 0; fi
kill -TERM "${targets[@]}" 2>/dev/null
sleep 3
left=()
for p in "${targets[@]}"; do
  kill -0 "$p" 2>/dev/null || continue
  # WhyNot: ウィンドウを持つ java（-XstartOnFirstThread）は KILL しない — 描画中に消すと macOS の WindowServer が落ちることがある。
  case "$(ps -o command= -p "$p" 2>/dev/null)" in *-XstartOnFirstThread*) echo "  後片付けを待つ（残っていたらウィンドウを閉じる）: $p"; continue ;; esac
  left+=("$p")
done
[ ${#left[@]} -eq 0 ] || { kill -KILL "${left[@]}" 2>/dev/null; sleep 1; }
still=()
for p in "${targets[@]}"; do kill -0 "$p" 2>/dev/null && still+=("$p"); done
if [ ${#still[@]} -eq 0 ]; then
  echo "[strays] 止めた: ${#targets[@]} 個（ps で消えたのを確かめた）"
else
  echo "[strays] 止まらない物が残った: ${still[*]}"; exit 1
fi
