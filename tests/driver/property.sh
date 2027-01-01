# Replaying a failing property must be independent of earlier cases and test filters.
set -eu
compiler=$(realpath "$1")
cd "$2"
cat >cases.marv <<'MARV'
use std.property

test "speed" {
    property("speed \"limit\"", fn(c: *PropertyCase) -> bool {
        return c.integer(-1000, 1000) < 42
    })
}
test "unrelated" { assert false }
MARV

expect_failure() {
    if "$@" >out 2>err; then
        echo "unexpected success $*"
        exit 1
    else
        test "$?" = 1
    fi
}

export MARVIN_TEST_CASES=1 MARVIN_TEST_SEED=42
expect_failure "$compiler" --seed 1 test cases.marv --cases 10 --filter speed --json -o saved
python3 - <<'PY'
import json
summary = json.load(open('out'))
failure = json.load(open('err'))
assert summary['failed'] == 1 and summary['skipped'] == 1
assert failure['property'] == 'speed "limit"'
assert failure['case'] == 2 and failure['seed'] == 2
assert failure['original'] == '(1000)' and failure['smallest'] == '(42)'
assert 0 < failure['reductions'] <= failure['attempts'] <= 512
assert failure['replay'] == '--seed 2 --cases 1 --shrinks 512'
PY
expect_failure "$compiler" test cases.marv --filter speed --seed 2 --cases 1 --shrinks 512 -o saved
grep -q 'failed at case 1' err
grep -q 'smallest (42)' err
grep -q 'original (1000)' err
grep -q 'replay with --seed 2 --cases 1 --shrinks 512' err
expect_failure env MARVIN_TEST_FILTER=speed MARVIN_TEST_SHRINKS=0 ./saved
grep -q 'smallest (1000)' err
grep -q '0 reductions in 0 attempts' err
expect_failure "$compiler" test cases.marv --seed 18446744073709551615 --filter speed -o saved
grep -q -- '--seed 18446744073709551615 --cases 1' err
for flags in '--cases 0' '--cases -1' '--shrinks -1' '--seed x' '--seed 18446744073709551616' '--cases 2 --cases 3' '--shrinks 9223372036854775808' '--seed'; do
    if "$compiler" test cases.marv $flags >out 2>err; then exit 1; fi
    grep -Eq -- '--(cases|seed|shrinks)' err
done
if "$compiler" build cases.marv --seed 7 >out 2>err; then exit 1; fi
grep -q 'requires marvin test' err
