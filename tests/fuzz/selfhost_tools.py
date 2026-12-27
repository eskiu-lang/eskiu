"""Seeded formatter parity and JSON diagnostic location checks for the self-host."""
import argparse
import json
import os
from pathlib import Path
import random
import tempfile

from fuzz_util import default_eskiuc_esk, run_limited

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
# Error fixture, original line and byte column, diagnostic identifier.
ERRORS = [
    ("constraint_inferred_unsat", 5, 39, "type-does-not-satisfy-constraint"),
    ("closure_captured_assign", 4, 46, "cannot-assign-to-captured-variable"),
    ("question_type_args", 5, 16, "can-only-be-used-in"),
    ("generic_uninferable", 3, 29, "cannot-infer-type-argument"),
]


def invoke(cmd, expected=0):
    status, rc, out, err = run_limited(list(map(str, cmd)), 20)
    if (status != "OK" or rc != expected or "AddressSanitizer" in err
            or "runtime error:" in err):
        raise RuntimeError(f"{cmd[0]} {status} exit={rc}: {(out + err)[-1500:]}")
    return err


def format_input(rng):
    # Vary wrap boundaries and commas inside strings, nested calls and comments.
    sep = rng.choice([",", ", ", ",   "])
    values = [str(rng.randrange(100000)) for _ in range(rng.randint(2, 14))]
    values[rng.randrange(len(values))] = "add(3, add(10, 20))"
    args = sep.join(values)
    label = rng.choice(['"a,b"', '"(a),[b]"', r'"a\",b"', '"// , /*"'])
    return ('extern int printf(string fmt, ...);\nint add(int a,int b){return a+b;}\n'
            f'int main(){{\n  printf({label}{sep}{args}); // comma, here\nreturn 0;\n}}\n')


def diagnose(driver, work, rng):
    name, line, col, code = rng.choice(ERRORS)
    lines = (ROOT / "tests/errors" / f"{name}.esk").read_text().splitlines(True)
    message = lines[0].split("// EXPECT-ERROR: ", 1)[1].strip()
    before, indent = rng.randrange(12), rng.randrange(48)
    lines[line - 1] = " " * indent + lines[line - 1]
    file = work / rng.choice(['input.esk', 'with spaces.esk', 'quote"here.esk'])
    file.write_text("\n" * before + "".join(lines))
    err = invoke([driver, "--diagnostics=json", "-c", file, "-o", work / "bad.o"], 1)
    diag = json.loads(err)
    if (diag["severity"] != "error" or diag["id"] != code or message not in diag["message"]
            or diag["file"] != str(file) or diag["line"] != line + before
            or diag["col"] != col + indent):
        raise ValueError(f"{name}: {err}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=35)
    parser.add_argument("--iterations", type=int, default=100)
    parser.add_argument("--start", type=int, default=0)
    parser.add_argument("--selfhost", default=default_eskiuc_esk())
    parser.add_argument("--eskiuc", default=os.getenv("ESKIUC", str(ROOT / "build/eskiuc")))
    args = parser.parse_args()
    if args.iterations < 1 or args.start < 0:
        parser.error("expected a positive iteration count and nonnegative start")
    os.environ.update(ESKIU_ROOT=str(ROOT), ESKIU_NO_CACHE="1")
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        seed, candidate = work / "seed.esk", work / "candidate.esk"
        for i in range(args.start, args.start + args.iterations):
            rng = random.Random(f"{args.seed}:{i}")
            width = str(rng.randint(20, 120))
            text = format_input(rng)
            try:
                for compiler, path in [(args.eskiuc, seed), (args.selfhost, candidate)]:
                    path.write_text(text)
                    invoke([compiler, "fmt", "--width", width, path])
                if candidate.read_bytes() != seed.read_bytes():
                    raise ValueError(f"formatter mismatch at width {width}")
                invoke([args.selfhost, "fmt", "--check", "--width", width, candidate])
                diagnose(args.selfhost, work, rng)
            except (RuntimeError, ValueError, KeyError) as exc:
                raise SystemExit(f"Replay --seed {args.seed} --start {i} --iterations 1: {exc}") from exc
    print(f"seed {args.seed}: {args.iterations} formatter comparisons, fixed points and JSON diagnostics passed")


if __name__ == "__main__":
    main()
