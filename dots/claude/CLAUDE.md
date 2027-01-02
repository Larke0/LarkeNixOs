# NixOS config (/etc/nixos)

When I ask for a change to my NixOS config, do the whole flow: patch, rebuild,
then commit and push. If I say not to rebuild or push yet, or I am only asking a
question, stop there.

- `/etc/nixos` is owned by root. Get root through polkit with `run0 --pipe`, not
  `sudo` (it can't ask for a password here) or `pkexec` (not setuid here).
- Always name the task and describe it, so the prompt shows that Claude is
  asking and what for:
  `run0 --pipe --unit=claude-<what-it-does>-$(date +%H%M%S) --description="1. Edit ... 2. Rebuild 3. Push" ...`,
  for example `claude-rebuild-and-push-143005`. The time keeps the name unique.
  The description says in plain words what the task will do, in the order it
  happens, including anything I will notice (such as Caelestia restarting).
  The password prompt (Caelestia's, from `modules/caelestia-polkit.patch`) is
  titled "Claude is asking for root" and shows the description, so don't send
  a toast yourself.
- Use a single polkit prompt: prepare and check the edit as my user first
  (diff, `nix-instantiate --parse`), then run one root script that does
  everything. Run it in the background, because rebuilds can be slow.
- Put patches, preview images and other throwaway files in a new folder inside
  `~/.cache/claude-tmp` (`mkdir -p` it first), never directly in my home folder.
  Files there are deleted after 7 days without use (`home/dotfiles.nix`), so
  anything I should keep goes somewhere else.
- For cosmetic changes (how something looks or animates), show me before
  rebuilding: render the options to an image, open it on my screen, and ask which
  one I prefer. Wait for my answer. Skip this only if the choice is obvious, for
  example when I gave an exact value.
  Save previews in a temporary folder (`$CLAUDE_JOB_DIR/tmp`, or a new one from
  `mktemp -d`), never in `~/Pictures` or anywhere else in my home.
- `rebuild` and `npush` are my own commands, and both call `sudo`. Inside the
  root script, use their steps instead, with `set -euo pipefail` so nothing is
  pushed if the rebuild fails:
  - rebuild: `<path of rebuild> __root "" switch --flake /etc/nixos#$(uname -n) --fallback`
    (add `--specialisation eac` if `uname -r` ends in `-eac`)
  - npush: `<path of nixgit> push "..."`, with
    `GIT_SSH_COMMAND='ssh -i /home/larke/.ssh/id_ed25519 -o BatchMode=yes'`.
    As root it skips `sudo`. It commits everything, then pulls with a rebase
    before pushing, and stops without pushing if the rebase clashes.
- Calling `rebuild __root` skips the toast `rebuild` sends at the end. When the
  task rebuilt, send it yourself, as my user, in the same background command once
  `run0` returns: `caelestia shell ipc toaster success "Rebuild finished" "Took 1m02s" check`,
  or if it failed `caelestia shell ipc toaster error "Rebuild failed" "<what failed>" error`.
  If that fails, use `notify-send -a NixOS "<title>" "<text>"`, as `rebuild` does.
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

# YouTube videos

To read a YouTube video, run `yt-transcript <url> [language]`
(`scripts/yt-transcript.sh` in my NixOS config). If YouTube blocks it, it uses my
Zen cookies, so the request counts as my account: only run it for videos I ask
about, one at a time, never in bulk.
