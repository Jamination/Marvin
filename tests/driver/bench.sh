# One warmup, three samples, a deterministic regression and a child failure.
set -eu
compiler=$(realpath "$1")
cd "$2"
cat >work.marv <<'MARV'
fn main() -> i64 {
    if args()[1] == "fail" { return 42 }
    print(args()[1])
    return 0
}
MARV
"$compiler" bench work.marv --runs 3 --save sample -- check >out 2>err
test "$(grep -cx check out)" = 4
grep -q 'median_ns .*min_ns .*max_ns' err
base=.marvin-bench/sample.txt
sed -i '2c1000000000000' "$base"
"$compiler" bench work.marv --runs 3 --compare sample -- check >out 2>err
sed -i '2c1' "$base"
status=0
"$compiler" bench work.marv --runs 3 --compare sample --limit-pct 0 -- check >out 2>err || status=$?
test "$status" = 2
grep -q regression err
if "$compiler" bench work.marv --compare sample -- different >out 2>err; then exit 1; fi
grep -q incompatible err
if "$compiler" bench work.marv --save sample -- fail >out 2>err; then exit 1; fi
grep -q 'status 42' err
test "$(tail -1 "$base")" = 1
for flags in '--runs 2' '--save ../x' '--compare x --save y' '--limit-pct -1' '--compare missing'; do
    if "$compiler" bench work.marv $flags -- check >out 2>err; then exit 1; fi
done
