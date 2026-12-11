#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
: "${LIK_JOB_DIR:?use isolated job directory}"
work="$(mktemp -d "$LIK_JOB_DIR/model.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
git init -q "$work/llama"
git -C "$work/llama" fetch -q --depth=1 https://github.com/karpathy/llama2.c.git 350e04fe35433e6d2941dce5a1f53308f87058eb
git -C "$work/llama" checkout -q --detach FETCH_HEAD
python3 -m venv "$work/venv"
"$work/venv/bin/pip" install --disable-pip-version-check --no-cache-dir --index-url https://download.pytorch.org/whl/cpu --extra-index-url https://pypi.org/simple 'torch==2.5.1+cpu' 'numpy==1.26.4'
"$work/venv/bin/python" "$root/offline/train_assistant.py" "$work/llama"
mkdir -p "$root/app/generated"
# Use gettimeofday instead of iOS 10's clock_gettime.
python3 - "$work/llama/runq.c" "$root/app/generated/runq.c" <<'PY'
import pathlib,sys
s=pathlib.Path(sys.argv[1]).read_text()
old="struct timespec time;\n    clock_gettime(CLOCK_REALTIME, &time);\n    return time.tv_sec * 1000 + time.tv_nsec / 1000000;"
new="struct timeval time;\n    gettimeofday(&time, NULL);\n    return (long)((uint64_t)time.tv_sec * 1000 + time.tv_usec / 1000);"
assert s.count(old)==1
pathlib.Path(sys.argv[2]).write_text("#include <sys/time.h>\n"+s.replace(old,new))
PY
cp "$work/llama/LICENSE" "$root/Resources/LLAMA2C-LICENSE.txt"
cc -O2 -I"$root/app/generated" "$root/offline/llm.c" -lm -o "$work/llm-test"
printf 'who are you' > "$work/input"
"$work/llm-test" "$work/input" "$work/output" "$root/Resources/assistant.bin" "$root/Resources/tokenizer.bin" 128
test "$(sed -e 's/^ *//' -e 's/ *$//' "$work/output")" = 'I am your small offline assistant.'
printf 'Native quantised inference smoke test passed.\n'
