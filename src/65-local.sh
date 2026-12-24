# ── Local repo identity ───────────────────────────────────────────────────────

cmd_local() {
  local key="${1:-}"
  # Check we're in a git repo
  git rev-parse --git-dir >/dev/null 2>&1 || die "Not in a git repository."

  if [[ -z "$key" ]]; then
    # Show local override (if any)
    local local_name; local_name=$(git config --local user.name 2>/dev/null || echo "")
    local local_email; local_email=$(git config --local user.email 2>/dev/null || echo "")
    if [[ -n "$local_name" || -n "$local_email" ]]; then
      hdr "Local Git Identity (this repo):"
      echo "  Name:   ${local_name:-(not set)}"
      echo "  Email:  ${local_email:-(not set)}"
    else
      info "No local identity set. Using global: $(git config --global user.email 2>/dev/null)"
    fi
    echo
    printf "Set a local identity? (y/N): "
    read -r yn || return 0
    [[ "$yn" =~ ^[Yy]$ ]] || return 0
    cmd_list || return 1
    printf "User key: "
    read -r key || return 1
    key="${key// /}"
  fi

  _user_exists "$key" || die "User '$key' not found."

  local line; line=$(_find_user "$key")
  local uname; uname=$(_get_field "$line" 2)
  local email; email=$(_get_field "$line" 3)

  git config --local user.name  "$uname"
  git config --local user.email "$email"
  git config --local gsu.user "$key"
  _repo_unpin_machine
  _scan_install_hook || true

  echo
  ok "Local identity set to ${BOLD}$key${NC} for this repo"
  echo "  Name:  $uname"
  echo "  Email: $email"
  info "Commits and pushes in this repo use this account."
  local url owner_key
  if url=$(_repo_remote_url) && _parse_remote "$url"; then
    owner_key=$(_owner_key "$REMOTE_HOST" "$REMOTE_OWNER") && [[ "$owner_key" != "$key" ]] &&
      warn "'$REMOTE_OWNER' is your account '$owner_key'; this repo will use '$key' instead."
  fi
  echo
}

cmd_local_clear() {
  git rev-parse --git-dir &>/dev/null || die "Not in a git repository."
  git config --local --unset user.name  2>/dev/null || true
  git config --local --unset user.email 2>/dev/null || true
  git config --local --unset gsu.user   2>/dev/null || true
  _auto_repo_on || _repo_pin_machine
  ok "Local git identity override removed."
  echo
}

