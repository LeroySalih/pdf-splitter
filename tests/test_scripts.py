"""Under `set -o pipefail`, `cmd | head` fails the whole pipeline with exit 141 (SIGPIPE) as soon
as cmd writes more than head reads. A deploy failed that way once (39 new commits, a pipe into head)."""
import re
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent.parent / "scripts"


def test_no_pipefail_script_pipes_into_head():
    offenders = [
        p.name
        for p in SCRIPTS.glob("*.sh")
        if "pipefail" in p.read_text() and re.search(r"\|\s*head\b", p.read_text())
    ]
    assert offenders == []


import os
import shutil
import subprocess


def _git(cwd, *args):
    return subprocess.run(["git", *args], cwd=cwd, check=True, capture_output=True, text=True).stdout.strip()


def _live_folder(tmp_path):
    """A made-up GitHub repo with main and prod, and a live folder cloned on prod (the old flow),
    with deploy.sh in it and a pretend docker that always succeeds."""
    origin, work, live, bin_ = (tmp_path / n for n in ("origin.git", "work", "live", "bin"))
    _git(tmp_path, "init", "-q", "--bare", "-b", "main", str(origin))
    _git(tmp_path, "clone", "-q", str(origin), str(work))
    for k, v in (("user.name", "t"), ("user.email", "t@example.invalid")):
        _git(work, "config", k, v)
    (work / "scripts").mkdir()
    shutil.copy(SCRIPTS / "deploy.sh", work / "scripts" / "deploy.sh")
    (work / ".gitignore").write_text(".deploy.lock\n")
    _git(work, "add", ".")
    _git(work, "commit", "-q", "-m", "first")
    _git(work, "push", "-q", "origin", "main", "main:prod")
    _git(tmp_path, "clone", "-q", "-b", "prod", str(origin), str(live))
    (work / "new.txt").write_text("merged after the switch\n")
    _git(work, "add", ".")
    _git(work, "commit", "-q", "-m", "merged into main")
    _git(work, "push", "-q", "origin", "main")
    bin_.mkdir()
    (bin_ / "docker").write_text("#!/bin/sh\nexit 0\n")
    (bin_ / "docker").chmod(0o755)
    env = {**os.environ, "PATH": f"{bin_}:{os.environ['PATH']}"}
    return origin, live, env


def test_deploy_switches_the_live_folder_from_prod_to_main(tmp_path):
    origin, live, env = _live_folder(tmp_path)
    r = subprocess.run(["bash", "scripts/deploy.sh"], cwd=live, env={**env, "DEPLOY_BRANCH": "main"},
                       capture_output=True, text=True)
    assert r.returncode == 0, r.stdout + r.stderr
    assert _git(live, "rev-parse", "--abbrev-ref", "HEAD") == "main"
    assert _git(live, "rev-parse", "HEAD") == _git(origin, "rev-parse", "main")
    assert (live / "new.txt").exists()


def test_deploy_refuses_a_branch_that_is_not_main(tmp_path):
    origin, live, env = _live_folder(tmp_path)
    r = subprocess.run(["bash", "scripts/deploy.sh"], cwd=live, env={**env, "DEPLOY_BRANCH": "claude/x"},
                       capture_output=True, text=True)
    assert r.returncode != 0
    assert "only main" in r.stderr
    assert _git(live, "rev-parse", "--abbrev-ref", "HEAD") == "prod"


import json


def test_live_places_follow_main_and_never_publish_a_port_to_the_internet():
    """Docker's published ports go round the firewall, so PORT must stay on 127.0.0.1. The UK server
    has 8 GB for everything, and makes its own pin (nobody types it)."""
    m = json.loads((SCRIPTS.parent / "deploy" / "dino-app.json").read_text())
    uk = m["installations"]["uk"]
    for place in (m["prod"], uk):
        assert place["branch"] == "main"
        assert place["env"]["PORT"].startswith("127.0.0.1:")
    assert uk["server"] == "prod-uk"
    assert uk["hostname"].endswith(".mr-salih.uk")
    assert uk["env"]["SCRATCH_SIZE"] == "1g"
    assert uk["generate"] == {"PDF_SPLITTER_PIN": "pin"}
    assert "PDF_SPLITTER_PIN" not in uk["env"]
