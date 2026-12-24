# ── Core commands ─────────────────────────────────────────────────────────────

cmd_show() {
  local key="${1:-}"

  if [[ -z "$key" ]]; then
    local name; name=$(git config --global user.name 2>/dev/null || echo "(not set)")
    local email; email=$(git config --global user.email 2>/dev/null || echo "(not set)")
    local gsu_key; gsu_key=$(_get_current)
    echo
    hdr "  Current Git Identity"
    echo "  ─────────────────────────────"
    echo "  Name:   ${BOLD}$name${NC}"
    echo "  Email:  $email"
    local here; here=$(git config user.email 2>/dev/null)
    if git rev-parse --git-dir >/dev/null 2>&1 && [[ -n "$here" && "$here" != "$email" ]]; then
      echo "  Here:   $(git config user.name) <$here>  (this repository)"
    fi
    if [[ -n "$gsu_key" ]]; then
      echo "  Key:    ${CYAN}$gsu_key${NC}"
    else
      echo "  ${DIM}Key: (not set via gsu)${NC}"
    fi
    echo
    return 0
  fi

  _ensure_config_dir
  local line; line=$(_find_user "$key")
  [[ -z "$line" ]] && die "User '$key' not found."

  local uname; uname=$(_get_field "$line" 2)
  local email; email=$(_get_field "$line" 3)
  local gh; gh=$(_get_field "$line" 4)
  local gl; gl=$(_get_field "$line" 5)
  local bb; bb=$(_get_field "$line" 6)
  local az; az=$(_get_field "$line" 7)

  local disp_gh disp_gl disp_bb disp_az
  [[ -n "$gh" ]] && disp_gh=$(_mask_tokens_field "$gh") || disp_gh="${DIM}(none)${NC}"
  [[ -n "$gl" ]] && disp_gl=$(_mask_tokens_field "$gl") || disp_gl="${DIM}(none)${NC}"
  [[ -n "$bb" ]] && disp_bb=$(_mask_tokens_field "$bb") || disp_bb="${DIM}(none)${NC}"
  [[ -n "$az" ]] && disp_az=$(_mask_tokens_field "$az") || disp_az="${DIM}(none)${NC}"

  echo
  hdr "  User: $key"
  echo "  ─────────────────────────────"
  echo "  Name:       $uname"
  echo "  Email:      $email"
  echo -e "  GitHub:     $disp_gh"
  echo -e "  GitLab:     $disp_gl"
  echo -e "  Bitbucket:  $disp_bb"
  echo -e "  Azure:      $disp_az"
  echo
}

cmd_list() {
  _ensure_config_dir
  _migrate_legacy

  local keys=()
  while IFS= read -r k; do [[ -n "$k" ]] && keys+=("$k"); done < <(_all_keys)

  if [[ ${#keys[@]} -eq 0 ]]; then
    warn "No users configured yet."
    echo "  Run ${BOLD}gsu add${NC} to add your first user."
    echo
    return 1
  fi

  local current; current=$(_get_current)
  echo
  hdr "  Available Git Users"
  echo "  ─────────────────────────────────────────────────────"
  local i=1
  for key in "${keys[@]}"; do
    local line; line=$(_find_user "$key")
    local uname; uname=$(_get_field "$line" 2)
    local email; email=$(_get_field "$line" 3)
    if [[ "$key" == "$current" ]]; then
      echo -e "  ${GREEN}▸${NC} ${BOLD}${i}) ${key}${NC} — $uname <$email>  ${DIM}← active${NC}"
    else
      echo -e "    ${i}) ${CYAN}${key}${NC} — $uname <$email>"
    fi
    ((i++))
  done
  echo
}

cmd_use() {
  _ensure_config_dir
  _migrate_legacy

  local key="${1:-}"

  if [[ -z "$key" ]]; then
    cmd_list || return 1
    printf "Select user (number or key): "
    read -r sel || return 1
    sel="${sel// /}"
    if [[ "$sel" =~ ^[0-9]+$ ]]; then
      local keys=()
      while IFS= read -r k; do [[ -n "$k" ]] && keys+=("$k"); done < <(_all_keys)
      local idx=$(( sel - 1 ))
      [[ $idx -lt 0 || $idx -ge ${#keys[@]} ]] && die "Invalid selection: $sel"
      key="${keys[$idx]}"
    else
      key="$sel"
    fi
  fi

  local line; line=$(_find_user "$key")
  [[ -z "$line" ]] && die "User '$key' not found. Run 'gsu list' to see available users."

  local uname; uname=$(_get_field "$line" 2)
  local email; email=$(_get_field "$line" 3)
  local github_field; github_field=$(_get_field "$line" 4)
  local saved_github_token=""; saved_github_token=$(_field_token_labels "$github_field")
  if _field_has_plaintext "$github_field"; then
    warn "This profile still has plaintext GitHub tokens; run 'gsu migrate-tokens' before using them."
    saved_github_token=""
  fi

  git config --global user.name  "$uname"
  git config --global user.email "$email"
  _set_current "$key"
  _configure_user_credential_helpers "$line"
  _auto_sync

  echo
  ok "Switched to user: ${BOLD}$key${NC}"
  echo "  Name:  $uname"
  echo "  Email: $email"

  # Clear cached credentials so the new identity takes effect
  _auto_machine_on &&
    info "Repositories owned by another of your accounts still use that one (gsu auto status)."
  info "Clearing cached credentials..."
  _clear_cred github.com
  _clear_cred gitlab.com
  _clear_cred bitbucket.org
  _clear_cred dev.azure.com
  local github_switch_status=0
  _switch_github_cli "$key" || {
    local switch_status=$?
    if [[ -z "$saved_github_token" ]]; then
      github_switch_status=$switch_status
    else
      info "A saved GitHub keyring token can be used for Git operations; the GitHub CLI login was not changed."
    fi
  }
  echo
  return "$github_switch_status"
}

cmd_add() {
  _ensure_config_dir

  local key="${1:-}" uname="${2:-}" email="${3:-}"

  if [[ -z "$key" ]]; then
    printf "User key (e.g. personal, work, hetawk): "
    read -r key || return 1
    key="${key// /}"
  fi
  [[ -z "$key" ]] && die "User key cannot be empty."
  _user_exists "$key" && die "User '$key' already exists. Use 'gsu edit $key' to update."

  if [[ -z "$uname" ]]; then
    printf "Full name: "
    read -r uname || return 1
  fi
  [[ -z "$uname" ]] && die "Name cannot be empty."

  if [[ -z "$email" ]]; then
    printf "Email address: "
    read -r email || return 1
  fi
  [[ -z "$email" ]] && die "Email cannot be empty."

  echo "${key}|${uname}|${email}||||" >> "$GSU_USERS_FILE"
  _auto_sync
  echo
  ok "Added user: ${BOLD}$key${NC} — $uname <$email>"
  echo
  printf "Set a GitHub token now? (y/N): "
  read -r yn || true
  if [[ "$yn" =~ ^[Yy]$ ]]; then
    cmd_token "$key" github
  else
    info "You can add tokens later with: gsu token $key github"
  fi
  echo
}

cmd_remove() {
  _ensure_config_dir

  local key="${1:-}"
  if [[ -z "$key" ]]; then
    cmd_list || return 1
    printf "User to remove: "
    read -r key || return 1
    key="${key// /}"
  fi

  _user_exists "$key" || die "User '$key' not found."

  local line; line=$(_find_user "$key")
  local uname; uname=$(_get_field "$line" 2)
  local email; email=$(_get_field "$line" 3)

  echo
  warn "You are about to remove: ${BOLD}$key${NC} ($uname <$email>)"
  printf "Confirm removal? (y/N): "
  read -r confirm || true
  [[ "$confirm" =~ ^[Yy]$ ]] || { info "Aborted."; echo; return 0; }

  _delete_user_keyring_tokens "$key" "$line" ||
    die "Could not remove all secure tokens; some may already be deleted, and the profile was left in place."

  local tmp; tmp=$(mktemp "$GSU_CONFIG_DIR/.users.conf.XXXXXX") || return 1
  chmod 600 "$tmp" || { rm -f "$tmp"; return 1; }
  if ! awk -F'|' -v k="$key" '/^#/ || /^[[:space:]]*$/ || $1 != k' "$GSU_USERS_FILE" > "$tmp"; then
    rm -f "$tmp"
    return 1
  fi
  mv "$tmp" "$GSU_USERS_FILE" || {
    rm -f "$tmp"
    die "Tokens were removed from the keyring but the user profile could not be removed."
  }

  _owner_forget_key "$key"
  _folder_forget_key "$key"
  _expiry_forget "$key"
  # Clear current if it was the removed user
  local current; current=$(_get_current)
  [[ "$current" == "$key" ]] && echo "" > "$GSU_CURRENT_FILE"

  echo
  _auto_sync
  ok "Removed user: $key"
  echo
}

cmd_edit() {
  _ensure_config_dir

  local key="${1:-}"
  if [[ -z "$key" ]]; then
    cmd_list || return 1
    printf "User to edit: "
    read -r key || return 1
    key="${key// /}"
  fi

  _user_exists "$key" || die "User '$key' not found."

  local line; line=$(_find_user "$key")
  local old_name; old_name=$(_get_field "$line" 2)
  local old_email; old_email=$(_get_field "$line" 3)

  echo
  hdr "Editing user: $key"
  echo "  (press Enter to keep current value)"
  echo

  printf "Name [%s]: " "$old_name"
  read -r new_name || true
  printf "Email [%s]: " "$old_email"
  read -r new_email || true

  local name="${new_name:-$old_name}"
  local email="${new_email:-$old_email}"

  _set_field "$key" 2 "$name"
  _set_field "$key" 3 "$email"

  echo
  ok "Updated: ${BOLD}$key${NC} — $name <$email>"

  # If this is the currently active user, also update global git config
  local current; current=$(_get_current)
  if [[ "$current" == "$key" ]]; then
    git config --global user.name  "$name"
    git config --global user.email "$email"
    info "Also updated global git config (was active user)."
  fi
  _auto_sync
  echo
}

