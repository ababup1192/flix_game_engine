#!/bin/sh
# link-tree.sh — フォルダの中のファイルを、別のフォルダへファイル単位の symlink で並べる（フォルダの形はそのまま）。
#
# 使い方: bin/link-tree.sh [--relative] [--only-missing] [--name <glob>] <元> <先>
#   --relative      symlink の中身を相対パスにする（<元> と <先> はリポの根からの相対で渡し、根で流す）。
#                   無い時は <元> をそのまま前に付ける（絶対パスで渡す）。
#   --only-missing  もう symlink がある所は触らない。
#   --name <glob>   当たる名前の物だけ（例 '*.flix'）。無い時はファイル全部。
#
# WhyNot: フォルダごとの symlink 1 本にしない — Flix のソースの走査がフォルダの symlink をたどらない。
# WhyNot: 相対の深さを realpath で求めない — macOS の古い realpath に --relative-to が無い。<先> の / の数から数える。
set -eu

relative=0
only_missing=0
name=""
while [ $# -gt 0 ]; do
  case "$1" in
    --relative) relative=1; shift ;;
    --only-missing) only_missing=1; shift ;;
    --name) name="$2"; shift 2 ;;
    --) shift; break ;;
    -*) echo "link-tree.sh: 知らない旗 $1" >&2; exit 2 ;;
    *) break ;;
  esac
done
if [ $# -ne 2 ]; then
  echo "使い方: bin/link-tree.sh [--relative] [--only-missing] [--name <glob>] <元> <先>" >&2
  exit 2
fi
from="$1"
to="$2"

# 1 ファイルごとに dirname・mkdir・ln を起動すると、全ソースの同期で数千プロセスになる。
exec perl - "$from" "$to" "$name" "$relative" "$only_missing" <<'PERL'
use strict;
use warnings;
use File::Path qw(make_path);
use File::Basename qw(dirname);

my ($from, $to, $name, $relative, $missing) = @ARGV;
my @filter = length($name) ? ('-name', $name) : ('-type', 'f');
open my $files, '-|', 'find', $from, @filter, '-print0' or die "find: $!";
local $/ = "\0";
while (my $source = <$files>) {
    chomp $source;
    my $file = substr($source, length($from));
    $file =~ s{^/}{};
    next unless length $file;
    my $link = "$to/$file";
    next if $missing && -l $link;
    my $dir = dirname($link);
    make_path($dir) unless -d $dir;
    my $target = $source;
    if ($relative) {
        my $depth = 1 + ($dir =~ tr{/}{/});
        $target = ('../' x $depth) . $source;
    }
    if (-l $link || -e $link) {
        next if -l $link && readlink($link) eq $target;
        unlink $link or die "unlink $link: $!";
    }
    symlink $target, $link or die "symlink $link: $!";
}
close $files or die "find $from failed";
PERL
