import pathlib
import subprocess
import sys
import tomllib


root = pathlib.Path(__file__).resolve().parent.parent
with (root / "mise.lock").open("rb") as lock:
    pins = tomllib.load(lock)["tools"]

status = 0
for request in ("delve", "gopls", "goimports", "goimports-reviser", "ax", "java@temurin-21", "android-sdk"):
    tool = request.partition("@")[0]
    pinned = pins[tool][0]["version"]
    result = subprocess.run(["mise", "latest", request], cwd=root, capture_output=True, text=True)
    latest = result.stdout.strip()
    if result.returncode or not latest:
        print(f"{tool}: upstream lookup failed", file=sys.stderr)
        status = 1
    elif pinned != latest:
        print(f"{tool}: review {pinned} -> {latest}")
        status = 1
    else:
        print(f"{tool}: {pinned}")
sys.exit(status)
