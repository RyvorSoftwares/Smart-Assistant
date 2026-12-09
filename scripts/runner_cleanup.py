"""Only touch isolated Smart Assistant directories in this runner's temp area."""
import argparse
import os
from pathlib import Path
import re
import shutil
import time

PATTERN = re.compile(r"smart-ci-[0-9]+-[0-9]+-(?:mac-native|armv7-smoke)")
MAX_AGE = 24 * 3600

def root_dir():
    raw = os.environ.get("RUNNER_TEMP")
    if not raw:
        raise SystemExit("RUNNER_TEMP missing")
    root = Path(raw).resolve(strict=True)
    if not root.is_dir() or root == Path(root.anchor):
        raise SystemExit("Unsafe runner temp directory")
    return root

def job_dir(root):
    raw = os.environ.get("LIK_JOB_DIR")
    if not raw:
        raise SystemExit("LIK_JOB_DIR missing")
    path = Path(raw)
    if path.parent.resolve() != root or not PATTERN.fullmatch(path.name):
        raise SystemExit("Refusing non-Smart Assistant path")
    return root / path.name

def remove(path):
    if path.is_symlink():
        path.unlink()
    elif path.is_dir():
        shutil.rmtree(path)
    elif path.exists():
        raise SystemExit("Unexpected non-directory: " + str(path))

def sweep(root, now=None):
    now = time.time() if now is None else now
    for item in root.iterdir():
        if PATTERN.fullmatch(item.name) and now - item.lstat().st_mtime > MAX_AGE:
            print("Removing stale assistant directory:", item.name)
            remove(item)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["prepare", "finish", "sweep"])
    args = parser.parse_args()
    root = root_dir()
    if args.mode == "sweep":
        sweep(root)
    else:
        path = job_dir(root)
        remove(path)
        if args.mode == "prepare":
            # Runner services execute one job at a time in their own RUNNER_TEMP.
            sweep(root)
            path.mkdir(mode=0o700)
    usage = shutil.disk_usage(root)
    print(f"Runner volume: {usage.free / 2**30:.1f} GiB free")

if __name__ == "__main__":
    main()
