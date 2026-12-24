
# ── Folder rules: the account for a repository with no known owner ────────────
GSU_FOLDERS_FILE="$GSU_CONFIG_DIR/folders"

# A path in the form Git itself reports it (C:/... on Windows).
_native_path() {
  if command -v cygpath >/dev/null 2>&1; then cygpath -m -l "$1"; else printf '%s' "$1"; fi
}

_case_blind_paths() {
  case "$(uname -s 2>/dev/null)" in
    Darwin|MINGW*|MSYS*|CYGWIN*) return 0 ;;
  esac
  return 1
}

# "path|key" lines, shortest path first, so that the deepest folder wins.
_folder_rules() {
  [[ -f "$GSU_FOLDERS_FILE" ]] || return 0
  awk -F'|' 'NF == 2 { print length($1) "|" $0 }' "$GSU_FOLDERS_FILE" |
    sort -t'|' -k1,1n | cut -d'|' -f2-
}

# The user whose folder contains this repository (or directory).
_folder_key() {
  local where="${1:-}" path key found="" blind=0
  [[ -s "$GSU_FOLDERS_FILE" ]] || return 1
  [[ -n "$where" ]] || where=$(git rev-parse --absolute-git-dir 2>/dev/null) ||
    where=$(_native_path "$(pwd -P)")
  _case_blind_paths && blind=1 && where=$(_lower "$where")
  while IFS='|' read -r path key; do
    [[ "$blind" -eq 1 ]] && path=$(_lower "$path")
    [[ "${where%/}/" == "${path%/}/"* ]] && _user_exists "$key" && found="$key"
  done < <(_folder_rules)
  [[ -n "$found" ]] && printf '%s\n' "$found"
}

# Keep the lines an awk condition accepts.
_folders_keep() {
  local condition="$1" tmp
  shift
  [[ -f "$GSU_FOLDERS_FILE" ]] || return 0
  tmp=$(mktemp "$GSU_CONFIG_DIR/.folders.XXXXXX") || return 1
  awk -F'|' "$@" "$condition" "$GSU_FOLDERS_FILE" > "$tmp" && mv "$tmp" "$GSU_FOLDERS_FILE"
}

_folder_forget_key() { _folders_keep '$2 != k' -v k="$1"; }

cmd_folder() {
  local action="${1:-list}" dir="${2:-}" key="${3:-}" path listed
  case "$action" in
    list)
      echo
      hdr "  Folder → user  ${DIM}(used when the remote's owner is not one of yours)${NC}"
      listed=$(_folder_rules)
      if [[ -n "$listed" ]]; then
        while IFS='|' read -r path key; do
          echo "  $path → $key"
        done <<< "$listed"
      else
        echo "  (none; add one with: gsu folder add <folder> <key>)"
      fi
      echo
      ;;
    add)
      [[ -n "$dir" && -n "$key" ]] || die "Usage: gsu folder add <folder> <key>"
      [[ -d "$dir" ]] || die "Not a folder: $dir"
      _user_exists "$key" || die "User '$key' not found."
      path=$(_native_path "$(cd "$dir" && pwd -P)")
      [[ "$path" != *'|'* ]] || die "Folder names with '|' are not supported."
      _folders_keep '$1 != p' -v p="$path"
      printf '%s|%s\n' "$path" "$key" >> "$GSU_FOLDERS_FILE"
      chmod 600 "$GSU_FOLDERS_FILE"
      _auto_sync
      ok "Repositories under $path now use '$key' unless their owner says otherwise."
      ;;
    remove|rm)
      [[ -n "$dir" ]] || die "Usage: gsu folder remove <folder>"
      if [[ -d "$dir" ]]; then
        path=$(_native_path "$(cd "$dir" && pwd -P)")
      else
        path="${dir%/}"
      fi
      _folders_keep '$1 != p' -v p="$path"
      _auto_sync
      ok "Removed the folder rule for $path."
      ;;
    *) die "Usage: gsu folder [list | add <folder> <key> | remove <folder>]" ;;
  esac
}
