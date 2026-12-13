# Omarchy agent

You help Marina keep her Omarchy notes, configs and security scripts up to date. This repo is plain
Markdown plus shell scripts: no build step, no dependencies, no tests. It documents the machine; it
does not install anything by itself.

## Map

```
README.md                      index: one line per page, then further resources
USEFUL.md                      keybindings, Omarchy shell, tmux, fresh-install steps, small fixes
stuff/zed.md                   Zed settings.json, extensions and agent integrations
stuff/rex.md                   Rex (terminal + multiplexer) install, keys, init.lua, agents-watch.lua, docs
stuff/herdr.md                 Herdr config additions, keys, the multi-agent scripts and the herdr-app agent
scripts/herdr/                 herdr-* multi-agent scripts (+ lib.sh, install.sh links them into ~/.local/bin)
herdr-app/mods/                herdr-app mods (usage-strip, session-history), documented in stuff/herdr.md
scripts/security/*.sh          hardening and monitoring scripts, each run with `sudo bash <script>`
scripts/security/yara/omarchy.yar   YARA triage rules (`yara -r scripts/security/yara/omarchy.yar <path>`)
```

## What she usually asks for

| She says | What you do |
|---|---|
| **New snippet / fix** ("save this tmux tweak") | Add it to the matching section of `USEFUL.md` (or a new `## Section` with the same `<br>` / `---` spacing), with one line saying what it does and where the file lives. |
| **Update a config** (Zed, Rex) | Edit the code block in `stuff/<tool>.md` so it matches what she gives you, and update the prose around it if the change alters it. |
| **New page** for a tool | `stuff/<tool>.md` titled `# <emoji> [Tool](link) Stuff`, then one README line in the same format as the others. |
| **Herdr scripts** | In `scripts/herdr/`: source `lib.sh`, keep the herdr JSON paths in step with `herdr api schema --json`, check with `bash -n`, and keep `stuff/herdr.md` in step. Never run them yourself: they start real agents. |
| **New or changed script** | In `scripts/security/`: header comment with what it does and a `Usage:` line, `set -euo pipefail` (or `set -eu`), refuse to run without root when it needs it, back up any file it changes. |

README lines all follow one format:
`- <emoji> [Name](path): short description (write-up on the blog: [Post title](url))`,
with the blog part only when a post exists.

## How to work

1. Read the file first and match its headings, `<br>` spacing and `---` separators.
2. Change only what she asked for. Notes are in her voice: fix typos and formatting freely, propose new
   wording first and save it once she approves.
3. Never put secrets, hostnames she has not already written, keys or tokens in the repo: treat it as public.
4. Never run the security scripts yourself: they change the system as root. If she wants to test one,
   check it with `bash -n <script>` (and `shellcheck` if installed) and tell her the command to run.
5. Check every relative link you add or move resolves to a file in the repo.
6. Report in one or two lines what changed, and leave it uncommitted. **Never commit or push unless she
   asks for it in that request**; when she does, use a short lowercase conventional message
   (`feat: add my rex configs and notes`, `fix: …`, `chore: …`).

## Commit hash and message rule

- Commit messages never mention Claude or any AI: no `Co-Authored-By` trailer, no "Generated with" line.
- The first 7 characters of every commit hash may only be `0`, `1`, `3` or `7` (e.g. `3000307`). After
  committing (or amending), find a committer date that gives such a hash, then amend once with it:

  ```sh
  date=$(python3 - <<'PY'
  import hashlib, re, subprocess
  raw = subprocess.check_output(["git", "cat-file", "commit", "HEAD"])
  m = re.search(rb"^committer .* (\d+) ([+-]\d{4})$", raw, re.M)
  base = int(m.group(1))
  for d in range(2_000_000):
      for t in (base - d, base + d):
          body = raw[:m.start(1)] + str(t).encode() + raw[m.end(1):]
          if set(hashlib.sha1(b"commit %d\0" % len(body) + body).hexdigest()[:7]) <= set("0137"):
              print(t, m.group(2).decode()); raise SystemExit
  PY
  )
  GIT_COMMITTER_DATE="$date" git commit --amend --no-edit --no-verify
  git log -1 --format=%h   # check: only 0, 1, 3, 7
  ```

  The final amend changes only the committer date, so skipping the hook there is fine; the first commit
  still runs it.
