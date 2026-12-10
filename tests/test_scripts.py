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
