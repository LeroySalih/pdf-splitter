# Working on pdf-splitter (PDF Splitter)

Teachers upload a big scanned PDF, fix upside-down pages and download it split and zipped.
FastAPI app in `app/`, tests in `tests/`. See `README.md`.

- `pytest`: the tests.
- `PDF_SPLITTER_PIN=x docker compose config -q`: checks the deployment config.
- `scripts/release-test.sh`: everything a release must pass (tests, config check, then the real
  container with a smoke test).
- `scripts/preview.sh`: the preview on coding; `scripts/deploy.sh`: the live deploy on dino.ksa
  (pull, build, health check; a failed check goes back to the previous image).

## How work moves in this repo (Leroy's rules)

1. **You work on your own branch** `claude/<topic>` (a cloud thread's own `claude/...` branch counts), started from an up-to-date `origin/main`.
2. **Every push to a `claude/*` branch shows on the preview, pdf-splitter-preview.mr-salih.org, within about 2 minutes** (the most recently pushed `claude/*` branch; `scripts/preview.sh`; its pin is `preview`). Commit and push often, and after each push tell Leroy it is on the preview, with the branch name and short commit id.
3. **Leroy releases.** When he is happy with the preview he runs the **Release** workflow (Actions tab) with your branch: he approves first, then it merges the branch into main, runs `scripts/release-test.sh`, and if that passes moves `prod`, which goes live. You never push `main` or `prod`, merge into them, open pull requests into them, or rebase or force-push anything shared.

- Add or update tests with every change: a fix gets a test that failed before it.
- Work is not finished until it is committed and pushed. Never end a turn with uncommitted changes; if you can't finish, push what you have and say so.
- If your branch falls behind main, merge `origin/main` into it (no rebase) and push, so the preview and the release test what will really ship.
- Keep `scripts/release-test.sh` passing: run it (or at least `pytest` and the compose check) before you tell Leroy something is ready, and say which you ran.
- Never commit secrets: `.env` files, the pin, keys, tokens, passwords. No real pupils' work in tests.
