#!/bin/sh
# sync-layer.sh — .layers/<層>/ の symlink を、あるべき一覧との差だけ直す（変わっていなければ何も書かない）。
#
# 使い方: bin/sync-layer.sh <根の絶対パス> <layers の置き場> <engine のフォルダ> <層>...
#   層ごとに: flix.toml・src/<engine>/・src/<層>/・test/（層の test と <engine>/testkit の *.flix）。
#   .layers/<層>/ の src・test・flix.toml の外（lib/ など）は触らない。
#
# WhyNot: rm -rf して張り直さない — 毎回 1,200 本を作り直して 6〜7 秒かかる。差だけなら 1 秒未満。
# WhyNot: link-tree.sh を呼ばない — あれは 1 ファイルごとに dirname・ln を起こす。ここは一覧を作って比べるだけ。
set -eu

root="$1"; layers="$2"; engine="$3"; shift 3
tab=$(printf '\t')

tmp=$(mktemp -d "${TMPDIR:-/tmp}/sync-layer.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

# あるべき一覧: 「<link><TAB><先>」。同じ link が複数の元から出たら後の元が勝つ（ln -sfn と同じ）。
for pkg in "$@"; do
  dir="$layers/$pkg"
  for part in "$engine/src:src/$engine" "$pkg/src:src/$pkg" "$pkg/test:test" "$engine/testkit:test:*.flix"; do
    from="${part%%:*}"; rest="${part#*:}"; to="${rest%%:*}"; glob=""
    case "$rest" in *:*) glob="${rest#*:}" ;; esac
    [ -d "$root/$from" ] || continue
    if [ -n "$glob" ]; then
      (cd "$root/$from" && find . -name "$glob")
    else
      (cd "$root/$from" && find . -type f)
    fi | sed -e 's|^\./||' | awk -v d="$dir/$to" -v r="$root/$from" '{ printf "%s/%s\t%s/%s\n", d, $0, r, $0 }'
  done
  printf '%s\t%s\n' "$dir/flix.toml" "$root/$pkg/flix.toml"
done | awk -F'\t' '{ t[$1] = $2 } END { for (k in t) printf "%s\t%s\n", k, t[k] }' | LC_ALL=C sort > "$tmp/want"

# 今ある物（先の古い物・先の消えた物も含む）。
: > "$tmp/have"
for pkg in "$@"; do
  for sub in src test flix.toml; do
    p="$layers/$pkg/$sub"
    { [ -e "$p" ] || [ -L "$p" ]; } || continue
    find "$p" -type l -exec stat -f "%N${tab}%Y" {} +
  done
done | LC_ALL=C sort > "$tmp/have"

# 先が違うだけの物は add 側の ln -sfn が上書きするので、消すのは want に無い link だけ。
cut -f1 "$tmp/want" | LC_ALL=C sort > "$tmp/want.paths"
cut -f1 "$tmp/have" | LC_ALL=C sort | LC_ALL=C comm -23 - "$tmp/want.paths" | while IFS= read -r p; do rm -f "$p"; done

LC_ALL=C comm -13 "$tmp/have" "$tmp/want" > "$tmp/add"
while IFS="$tab" read -r link target; do
  mkdir -p "$(dirname "$link")"
  ln -sfn "$target" "$link"
done < "$tmp/add"

# 空になったフォルダを畳む（消えた・動いた元の跡）。
for pkg in "$@"; do
  for sub in src test; do
    [ -d "$layers/$pkg/$sub" ] || continue
    find "$layers/$pkg/$sub" -mindepth 1 -type d -empty -delete
  done
done
