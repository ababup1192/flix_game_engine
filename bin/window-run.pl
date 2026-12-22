#!/usr/bin/env perl
# 窓のあるゲームを 1 本見守る。--seconds は指定秒数で閉じる。--timeout は上限で、超えたら失敗。
# --marker は撮影や検査が終わった印。指定が無ければ自分で閉じるまで待つ。
use strict;
use warnings;
use Fcntl qw(O_WRONLY O_CREAT O_EXCL);
use File::Path qw(remove_tree);
use File::Spec;
use File::Temp qw(tempdir);
use Getopt::Long qw(GetOptions);
use POSIX qw(WNOHANG);
use Time::HiRes qw(clock_gettime CLOCK_MONOTONIC sleep);

my ($seconds, $timeout, $marker, $grace) = (undef, undef, undef, 30);
GetOptions('seconds=f' => \$seconds, 'timeout=f' => \$timeout, 'marker=s' => \$marker, 'grace=f' => \$grace)
    && @ARGV && !grep { defined && $_ <= 0 } ($seconds, $timeout, $grace)
    or die "usage: window-run.pl [--seconds N] [--timeout N] [--marker file] [--grace N] -- command ...\n";

sub now { clock_gettime(CLOCK_MONOTONIC) }

my $parent = getppid;
my $interrupt = 0;
$SIG{INT} = sub { $interrupt = 130 };
$SIG{TERM} = $SIG{HUP} = sub { $interrupt = 143 };
my $dir = File::Spec->rel2abs(tempdir('fge-window-XXXXXXXX', TMPDIR => 1));
sub request_stop {
    return 1 if sysopen(my $file, "$dir/stop", O_WRONLY|O_CREAT|O_EXCL, 0600) || $!{EEXIST};
    warn "[window-run] 停止要求を送れません: $!\n";
    return 0;
}
my $pid = fork;
die "fork: $!" unless defined $pid;
if (!$pid) {
    # 端末からの割り込みは親が stop に変える。Java に直接届くと窓の後片付けが走らない。
    setpgrp(0, 0) or die "setpgrp: $!";
    $SIG{INT} = $SIG{TERM} = $SIG{HUP} = 'DEFAULT';
    $ENV{FGE_WINDOW_CONTROL} = $dir;
    exec { $ARGV[0] } @ARGV or die "exec: $!";
}

my $start = now();
my ($stop_at, $failed, $status);
while (1) {
    my $child = waitpid($pid, WNOHANG);
    if ($child == $pid) { $status = $?; last }
    next if $child < 0 && $!{EINTR};
    die "[window-run] waitpid: $!\n" if $child < 0;

    $interrupt ||= 143 if getppid != $parent;
    my $elapsed = now() - $start;
    if (!defined $stop_at) {
        if ($interrupt || (defined $marker && -f $marker) || (defined $seconds && $elapsed >= $seconds)) {
            $stop_at = now();
        } elsif (defined $timeout && $elapsed >= $timeout) {
            warn "[window-run] 起動・実行の上限 ${timeout} 秒を超えました\n";
            $failed = 1;
            $stop_at = now();
        }
        $failed = 1 if defined $stop_at && !request_stop();
    } elsif (now() - $stop_at >= $grace) {
        # 旧版と起動中は区別できない。どちらも強制終了せず、遅れて stop を読む子のため印を残す。
        my $stage = -f "$dir/done" ? "プロセス終了" : -f "$dir/started" ? "GPU 解放" : "起動通知";
        warn "[window-run] $stage を $grace 秒待ちました。再起動を中止します。ゲームが残った場合は手動で閉じてください（pid=$pid, $dir）\n";
        exit 124;
    }
    sleep 0.05;
}

# 画像だけでは、撮った後の例外や解放の中断を見逃す。旧版の自発的な終了は終了コードを使う。
my $exit = ($status & 127) ? 128 + ($status & 127) : $status >> 8;
if (defined $marker && !-f $marker) {
    warn "[window-run] 完了の印がありません: $marker\n";
    $failed = 1;
}
if ((defined $stop_at || defined $marker || -f "$dir/started") && !-f "$dir/done") {
    # 直接の子だけが終了し、孫のゲームがまだ動いている可能性がある。
    request_stop();
    warn "[window-run] ゲームの解放完了を確認できません（pid=$pid, $dir）\n";
    exit 124;
}
remove_tree($dir);
exit($interrupt || $exit || ($failed ? 1 : 0));
