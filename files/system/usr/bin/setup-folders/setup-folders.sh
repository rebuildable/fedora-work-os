#!/usr/bin/env bash
# setup-folders.sh – creates the folder structure and points the XDG user dirs at it.
#
#   ./setup-folders.sh                   create the structure
#   ./setup-folders.sh --dry-run         only show what would happen
#   ./setup-folders.sh --cleanup-timer   also install a weekly cleanup of ~/inbox
#
# Safe to run repeatedly. Never overwrites anything; only removes EMPTY old default folders.
set -euo pipefail

DRY=0
TIMER=0
for arg in "$@"; do
  case "$arg" in
    --dry-run|-n) DRY=1 ;;
    --cleanup-timer) TIMER=1 ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg (see --help)" >&2; exit 1 ;;
  esac
done

H="$HOME"
YEAR="$(date +%Y)"

run() {
  if (( DRY )); then printf '  [dry-run] %s\n' "$*"; else "$@"; fi
}

write_file() {   # write_file <path> <content> – only if the file does not exist yet
  local path="$1" content="$2"
  [[ -e $path ]] && return 0
  if (( DRY )); then
    printf '  [dry-run] create file: %s\n' "${path/#$H/\~}"
  else
    printf '%s\n' "$content" > "$path"
  fi
}

# ---------------------------------------------------------------------------
# 1. Folders
# ---------------------------------------------------------------------------
FOLDERS=(
  inbox/downloads
  inbox/screenshots

  code/work
  code/personal
  code/learning
  code/sandbox
  code/compose

  documents/work
  documents/personal/finance
  documents/personal/contracts
  documents/personal/government
  documents/personal/health
  documents/personal/housing
  documents/templates

  notes/00-inbox
  notes/work
  notes/knowledge
  notes/journal

  media/pictures
  media/videos
  media/music
  media/assets/wallpapers

  vms/isos
  vms/shared

  srv

  "archive/$YEAR"

  .local/bin
)

echo "==> Creating folders"
for f in "${FOLDERS[@]}"; do
  [[ -d "$H/$f" ]] || run mkdir -p -- "$H/$f"
done

# ---------------------------------------------------------------------------
# 2. Short READMEs so every folder explains itself
# ---------------------------------------------------------------------------
echo "==> Writing READMEs (only where none exist)"
write_file "$H/inbox/README.md" "# inbox
Everything new lands here: downloads, screenshots, files from others.
Rule: empty it once a week. Every file gets a permanent home or gets deleted.
Anything older than 30 days is moved to the archive by the cleanup timer (if installed)."

write_file "$H/code/README.md" "# code
ALL git repos live here and nowhere else.
- work/      company repos, mirroring the company git path: work/<group>/<repo>
- personal/  your own projects
- learning/  courses, tutorials, exercises
- sandbox/   throwaway experiments. May be wiped at any time."

write_file "$H/documents/README.md" "# documents
Finished documents worth keeping. No projects, no code, no notes.
- work/       job-related material (slides, docs, onboarding)
- personal/   finance, contracts, government, health, housing
- templates/  file templates (show up under \"New\" in the file manager)
File names: YYYY-MM-DD_topic_detail.pdf – everything sorts itself."

write_file "$H/notes/README.md" "# notes
Markdown notes in a single git repo (run git init in here).
- 00-inbox/   quick capture, sort later
- work/       meetings, tickets, decisions
- knowledge/  snippets, cheat sheets, how-tos – your personal wiki
- journal/    daily and weekly notes"

write_file "$H/media/README.md" "# media
Pictures, videos, music and assets (wallpapers, icons, logos).
Screenshots do NOT go here – they land in ~/inbox/screenshots."

write_file "$H/vms/README.md" "# vms
- isos/    installation media (Windows ISO, driver ISOs)
- shared/  mount as a shared folder inside the Windows VM
The VM disk images themselves are managed by libvirt."

write_file "$H/srv/README.md" "# srv
Persistent data of your container stacks (databases, Pi-hole, nginx, …).
One folder per stack: srv/<stack>/. Not in git, but in the backup.
The compose files themselves live in ~/code/personal/stacks (a git repo).
Fedora uses SELinux: add :Z to bind mounts, e.g. \${HOME}/srv/mariadb:/var/lib/mysql:Z"

write_file "$H/archive/README.md" "# archive
Finished things, sorted by year. Read only – no active work here.
Old projects, old copies, duplicate repos, leftovers."

# ---------------------------------------------------------------------------
# 3. Point the XDG user dirs at the new structure
# ---------------------------------------------------------------------------
echo "==> Redirecting default folders (~/.config/user-dirs.dirs)"
UD="$H/.config/user-dirs.dirs"
NEW_UD='XDG_DESKTOP_DIR="$HOME/inbox"
XDG_DOWNLOAD_DIR="$HOME/inbox/downloads"
XDG_DOCUMENTS_DIR="$HOME/documents"
XDG_PICTURES_DIR="$HOME/media/pictures"
XDG_VIDEOS_DIR="$HOME/media/videos"
XDG_MUSIC_DIR="$HOME/media/music"
XDG_TEMPLATES_DIR="$HOME/documents/templates"
XDG_PUBLICSHARE_DIR="$HOME"'

run mkdir -p -- "$H/.config"
if [[ -f $UD ]] && ! diff -q <(printf '%s\n' "$NEW_UD") "$UD" >/dev/null 2>&1; then
  run cp -- "$UD" "$UD.bak-$(date +%F-%H%M%S)"
fi
if (( DRY )); then
  echo "  [dry-run] write $UD"
else
  printf '%s\n' "$NEW_UD" > "$UD"
  # stops the desktop from resetting the folders (e.g. to localized names) at next login
  printf 'enabled=False\n' > "$H/.config/user-dirs.conf"
fi

# Apps that save to <Pictures>/Screenshots still end up in the inbox
for link in Screenshots Bildschirmfotos; do
  if [[ ! -e "$H/media/pictures/$link" && ! -L "$H/media/pictures/$link" ]]; then
    run ln -s ../../inbox/screenshots "$H/media/pictures/$link"
  fi
done

# ---------------------------------------------------------------------------
# 4. Remove EMPTY old default folders (non-empty ones are kept!)
# ---------------------------------------------------------------------------
echo "==> Removing empty old default folders"
NONEMPTY=()
for old in Schreibtisch Desktop Downloads Dokumente Documents Bilder Pictures Musik Music Videos Vorlagen Templates Öffentlich Public; do
  p="$H/$old"
  [[ -d $p && ! -L $p ]] || continue
  if [[ -z "$(ls -A -- "$p")" ]]; then
    run rmdir -- "$p"
  else
    NONEMPTY+=("$old")
  fi
done

# ---------------------------------------------------------------------------
# 5. Optional: weekly cleanup of ~/inbox
# ---------------------------------------------------------------------------
if (( TIMER )); then
  echo "==> Installing cleanup timer"
  SCRIPT="$H/.local/bin/inbox-cleanup"
  if (( DRY )); then
    echo "  [dry-run] create $SCRIPT + systemd user timer"
  else
    cat > "$SCRIPT" <<'EOF'
#!/usr/bin/env bash
# inbox-cleanup [DAYS] – moves everything in ~/inbox older than DAYS (default 30)
# to ~/archive/<year>/inbox-<year-month>/. Never deletes, never overwrites.
set -euo pipefail
DAYS="${1:-30}"
IN="$HOME/inbox"
DEST="$HOME/archive/$(date +%Y)/inbox-$(date +%Y-%m)"
n=0
move() {   # <source> <target dir>
  mkdir -p -- "$2"
  mv -n -- "$1" "$2/" && [[ ! -e $1 ]] && n=$((n+1))
  [[ -e $1 ]] && echo "skipped (name already exists in archive): $1" >&2
  return 0
}
for sub in downloads screenshots; do
  [[ -d "$IN/$sub" ]] || continue
  while IFS= read -r -d '' f; do move "$f" "$DEST/$sub"; done \
    < <(find "$IN/$sub" -mindepth 1 -maxdepth 1 ! -name '.*' -ctime +"$DAYS" -print0)
done
# loose files directly in ~/inbox (e.g. saved to the "desktop")
while IFS= read -r -d '' f; do move "$f" "$DEST/loose"; done \
  < <(find "$IN" -mindepth 1 -maxdepth 1 -type f ! -name '.*' ! -name README.md -ctime +"$DAYS" -print0)
echo "inbox-cleanup: archived $n entries to ${DEST/#$HOME/\~}"
EOF
    chmod +x "$SCRIPT"

    SD="$H/.config/systemd/user"
    mkdir -p "$SD"
    cat > "$SD/inbox-cleanup.service" <<'EOF'
[Unit]
Description=Move old files from ~/inbox to the archive

[Service]
Type=oneshot
ExecStart=%h/.local/bin/inbox-cleanup 30
EOF
    cat > "$SD/inbox-cleanup.timer" <<'EOF'
[Unit]
Description=Weekly cleanup of ~/inbox

[Timer]
OnCalendar=weekly
Persistent=true

[Install]
WantedBy=timers.target
EOF
    if command -v systemctl >/dev/null && systemctl --user show-environment >/dev/null 2>&1; then
      systemctl --user daemon-reload
      systemctl --user enable --now inbox-cleanup.timer
      echo "  Timer active: systemctl --user list-timers inbox-cleanup.timer"
    else
      echo "  Units created. Enable with: systemctl --user enable --now inbox-cleanup.timer"
    fi
  fi
fi

# ---------------------------------------------------------------------------
echo
echo "Done."
if (( ${#NONEMPTY[@]} )); then
  echo "These old folders are not empty and were left alone: ${NONEMPTY[*]}"
  echo "→ Use ./sort-old-files.sh to move their contents into the new structure."
fi
echo "Log out and back in so all apps pick up the new default folders."
