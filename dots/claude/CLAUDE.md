# NixOS config (/etc/nixos)

When I ask for a change to my NixOS config, do the whole flow: patch, rebuild,
then commit and push. If I say not to rebuild or push yet, or I am only asking a
question, stop there.

- `/etc/nixos` is owned by root. Get root through polkit with `run0 --pipe`, not
  `sudo` (it can't ask for a password here) or `pkexec` (not setuid here).
- Use a single polkit prompt: prepare and check the edit as my user first
  (diff, `nix-instantiate --parse`), then run one root script that does
  everything. Run it in the background, because rebuilds can be slow.
- `rebuild` and `npush` are my own commands, and both call `sudo`. Inside the
  root script, use their steps instead, with `set -euo pipefail` so nothing is
  pushed if the rebuild fails:
  - rebuild: `<path of rebuild> __root "" switch --flake /etc/nixos#$(uname -n) --fallback`
    (add `--specialisation eac` if `uname -r` ends in `-eac`)
  - npush: `git add -A`, `git commit -m "..."`, `git push`, with
    `GIT_SSH_COMMAND='ssh -i /home/larke/.ssh/id_ed25519 -o BatchMode=yes'`
- `npush` commits everything, so check `git status` first and tell me about
  changes that aren't yours. To read the repo as my user:
  `git -c safe.directory=/etc/nixos ...`
- Afterwards, check that the change is live and the push went through.
- This file is `/etc/nixos/dots/claude/CLAUDE.md`, linked to `~/.claude/CLAUDE.md`
  on both machines (suika, the laptop, and kohaku, the desktop). Edit it there.
  Edits apply without a rebuild, but still need a commit and push.
