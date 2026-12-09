"""Weekly retention for this repository's ci.yml only, never active runs."""
import datetime as dt
import json
import os
import urllib.parse
import urllib.request

def api(path, method="GET"):
    base = os.environ.get("GITHUB_API_URL", "https://api.github.com").rstrip("/")
    request = urllib.request.Request(base + path, method=method, headers={
        "Authorization": "Bearer " + os.environ["GH_TOKEN"],
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
    })
    with urllib.request.urlopen(request, timeout=30) as response:
        payload = response.read()
        return json.loads(payload) if payload else None

def prune_candidates(runs, now, current_id):
    # Keep the newest successful run per branch/event as a known-good baseline.
    latest = {}
    for run in sorted(runs, key=lambda r: r["created_at"], reverse=True):
        if run["status"] == "completed" and run["conclusion"] == "success":
            latest.setdefault((run["head_branch"], run["event"]), run["id"])
    protected = set(latest.values()) | {current_id}
    for run in runs:
        if run["id"] in protected or run["status"] != "completed":
            continue
        age = now - dt.datetime.fromisoformat(run["updated_at"].replace("Z", "+00:00"))
        if age > dt.timedelta(days=30) or (run["conclusion"] == "cancelled" and age > dt.timedelta(days=7)):
            yield run["id"]

def main():
    repo = os.environ["GITHUB_REPOSITORY"]
    if repo.lower() != "ryvorsoftwares/smart-assistant":
        raise SystemExit("Cleanup restricted to Smart-Assistant")
    root = "/repos/" + repo + "/actions"
    runs = []
    for page in range(1, 101):
        result = api(root + "/workflows/ci.yml/runs?" + urllib.parse.urlencode({"per_page":100, "page":page}))
        batch = result["workflow_runs"]
        runs.extend(batch)
        if len(batch) < 100:
            break
    else:
        raise SystemExit("Too many runs to safely calculate retention")
    for run_id in prune_candidates(runs, dt.datetime.now(dt.timezone.utc), int(os.environ["GITHUB_RUN_ID"])):
        # Recheck before deleting in case somebody has re-run the job.
        fresh = api(root + "/runs/" + str(run_id))
        if fresh["status"] == "completed" and fresh["updated_at"] == next(r["updated_at"] for r in runs if r["id"] == run_id):
            api(root + "/runs/" + str(run_id), "DELETE")
            print("Removed expired CI run", run_id)

if __name__ == "__main__":
    main()
