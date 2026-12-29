# NixOS config (/etc/nixos)

When I ask for a change to my NixOS config, do the whole flow: patch, rebuild,
then commit and push. If I say not to rebuild or push yet, or I am only asking a
question, stop there.

- `/etc/nixos` is owned by root. Get root through polkit with `run0 --pipe`, not
  `sudo` (it can't ask for a password here) or `pkexec` (not setuid here).
- Always name the task, so the prompt shows that Claude is asking and what for:
  `run0 --pipe --unit=claude-<what-it-does>-$(date +%H%M%S) ...`, for example
  `claude-rebuild-and-push-143005`. The time keeps the name unique.
- Right before the prompt, say in plain words what the task will do, in the order it
  happens, including anything I will notice (such as Caelestia restarting):
  a Caelestia toast, falling back to a notification if Caelestia isn't running:
  `caelestia shell ipc toaster info "Claude is asking for root" "1. Edit ... 2. Rebuild 3. Push" admin_panel_settings || notify-send -a Claude "Claude is asking for root" "..."`
- Use a single polkit prompt: prepare and check the edit as my user first
  (diff, `nix-instantiate --parse`), then run one root script that does
  everything. Run it in the background, because rebuilds can be slow.
- `rebuild` and `npush` are my own commands, and both call `sudo`. Inside the
  root script, use their steps instead, with `set -euo pipefail` so nothing is
  pushed if the rebuild fails:
  - rebuild: `<path of rebuild> __root "" switch --flake /etc/nixos#$(uname -n) --fallback`
    (add `--specialisation eac` if `uname -r` ends in `-eac`)
  - npush: `<path of nixgit> push "..."`, with
    `GIT_SSH_COMMAND='ssh -i /home/larke/.ssh/id_ed25519 -o BatchMode=yes'`.
    As root it skips `sudo`. It commits everything, then pulls with a rebase
    before pushing, and stops without pushing if the rebase clashes.
- The other machine may have pushed: before editing, run `nixgit state` as my
  user. If it says `behind`, pull in the root script before the edit is applied
  (`<path of nixgit> sync` after `<path of nixgit> fetch`), or ask me first if
  the new commits touch the same files.
- `npush` commits everything, so check `git status` first and tell me about
  changes that aren't yours. To read the repo as my user:
  `git -c safe.directory=/etc/nixos ...`
- Afterwards, check that the change is live and the push went through.
- This file is `/etc/nixos/dots/claude/CLAUDE.md`, linked to `~/.claude/CLAUDE.md`
  on both machines (suika, the laptop, and kohaku, the desktop). Edit it there.
  Edits apply without a rebuild, but still need a commit and push.
