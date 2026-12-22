#!/usr/bin/env perl
# perl bin/window-run.t — GPU を使わずに終了処理と終了コードを確かめる。
use strict;
use warnings;
use File::Temp qw(tempdir);
use FindBin;
use Test::More;
use Time::HiRes qw(sleep);

my $tmp = tempdir(CLEANUP => 1);
local $ENV{TMPDIR} = $tmp;
my $marker = "$tmp/frame-7.png";
my $child = <<'CHILD';
use strict;
use warnings;
use Time::HiRes qw(sleep);
my ($case, $marker) = @ARGV;
my $dir = $ENV{FGE_WINDOW_CONTROL};
die "control directory" unless $dir =~ m{^/} && -d $dir;
sub touch { open(my $out, '>', shift) or die $! }
alarm 6;
$SIG{TERM} = sub { touch("$marker.term"); exit 99 };
exit 0 if $case eq 'old';
sleep 0.2 if $case eq 'boot';
touch("$dir/started");
exit 0 if $case eq 'missing';
touch($marker) if $case eq 'capture';
kill 'TERM', getppid if $case eq 'interrupt';
until (-f "$dir/stop") { sleep 0.01 }
sleep 0.2 if $case eq 'slow';
sleep 0.5 if $case eq 'late';
touch("$dir/done");
touch("$marker.$case");
exit 7 if $case eq 'failed';
CHILD

sub run {
    my ($case, @flags) = @_;
    my $status = system($^X, "$FindBin::Bin/window-run.pl", @flags, '--', $^X, '-e', $child, $case, $marker);
    return $status & 127 ? -1 : $status >> 8;
}

is(run('slow', '--seconds', 0.1), 0, 'timer waits for cleanup');
ok(-f "$marker.slow", 'cleanup completed before parent returned');
is(run('boot', '--seconds', 0.1), 0, 'stop reaches the window after startup');
is(run('old', '--timeout', 1), 0, 'legacy normal exit');
is(run('capture', '--marker', $marker, '--timeout', 2), 0, 'capture closes at marker');
is(run('failed', '--marker', $marker, '--timeout', 2), 7, 'nonzero exit after writing done');
is(run('timeout', '--timeout', 0.1), 1, 'deadline is a failure even if cleanup succeeds');
ok(-f "$marker.timeout", 'timeout still requests cleanup');
is(run('interrupt', '--timeout', 2), 143, 'parent interrupted');
ok(-f "$marker.interrupt", 'parent interruption still waits for cleanup');
ok(!-f "$marker.term", 'no TERM delivered to the game');
is_deeply([glob "$tmp/fge-window-*"], [], 'no abandoned control directories');
is(run('missing', '--timeout', 1), 124, 'started without done is an error');
is(scalar(() = glob "$tmp/fge-window-*/stop"), 1, 'orphaned game can still receive stop');
is(run('late', '--seconds', 0.1, '--grace', 0.1), 124, 'cleanup deadline prevents another automatic launch');
for (1..100) { last if -f "$marker.late"; sleep 0.02 }
ok(-f "$marker.late" && !-f "$marker.term", 'late cleanup is allowed to finish without a signal');
done_testing;
