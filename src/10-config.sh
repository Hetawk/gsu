
# ── Config helpers ────────────────────────────────────────────────────────────
_ensure_config_dir() {
  umask 077
  mkdir -p "$GSU_CONFIG_DIR"
  if [[ ! -f "$GSU_USERS_FILE" ]]; then
    cat > "$GSU_USERS_FILE" <<'CONF_EOF'
# gsu — Git Switch User
# Configuration file: ~/.config/gsu/users.conf
#
# Format: KEY|NAME|EMAIL|GITHUB_LABELS|GITLAB_LABELS|BITBUCKET_LABELS|AZURE_LABELS
#
# Example:
#   mykey|Full Name|you@example.com|personal=,work=|||
CONF_EOF
  fi
  chmod 700 "$GSU_CONFIG_DIR" ||
    die "Could not restrict permissions on $GSU_CONFIG_DIR."
  chmod 600 "$GSU_USERS_FILE" ||
    die "Could not restrict permissions on $GSU_USERS_FILE."
}

# Migrate from legacy ~/.config/git-users.conf (one-time)
_migrate_legacy() {
  local old_users="$HOME/.config/git-users.conf"
  local old_current="$HOME/.config/git-current-user"

  [[ -f "$old_users" ]] || return 0
  [[ -f "$GSU_CONFIG_DIR/.migrated" ]] && return 0

  _ensure_config_dir

  local old_count
  old_count=$(grep -cEv '^#|^[[:space:]]*$' "$old_users") || old_count=0
  local new_count
  new_count=$(grep -cEv '^#|^[[:space:]]*$' "$GSU_USERS_FILE" 2>/dev/null) || new_count=0

  if [[ "$old_count" -gt 0 && "$new_count" -eq 0 ]]; then
    if _file_has_plaintext_tokens "$old_users"; then
      warn "Legacy plaintext tokens found in $old_users."
      info "Run 'gsu migrate-tokens --legacy' to move them into the OS keyring."
      return 0
    fi
    info "Migrating $old_count user(s) from legacy git-users.conf..."
    local sanitized tmp
    sanitized=$(mktemp "$GSU_CONFIG_DIR/.legacy.XXXXXX") || return 1
    tmp=$(mktemp "$GSU_CONFIG_DIR/.users.conf.XXXXXX") || {
      rm -f "$sanitized"
      return 1
    }
    chmod 600 "$sanitized" "$tmp" || {
      rm -f "$sanitized" "$tmp"
      return 1
    }
    if ! _sanitize_token_file_to "$old_users" "$sanitized"; then
      rm -f "$sanitized" "$tmp"
      return 1
    fi
    cat "$GSU_USERS_FILE" > "$tmp"
    grep -v '^#' "$sanitized" | grep -v '^[[:space:]]*$' >> "$tmp"
    if ! mv "$tmp" "$GSU_USERS_FILE"; then
      rm -f "$sanitized" "$tmp"
      return 1
    fi
    rm -f "$sanitized"
    if [[ -f "$old_current" ]]; then
      local legacy_key; legacy_key=$(cat "$old_current" | tr -d '[:space:]')
      _set_current "$legacy_key"
    fi
    touch "$GSU_CONFIG_DIR/.migrated"
    ok "Migration complete."
    echo
  fi
  return 0
}

# ── Data access ───────────────────────────────────────────────────────────────
_data_lines() {
  [[ -f "$GSU_USERS_FILE" ]] || return 0
  grep -v '^#' "$GSU_USERS_FILE" | grep -v '^[[:space:]]*$'
}

_all_keys() {
  _data_lines | cut -d'|' -f1
}

_get_field() {
  # _get_field <line> <field_number_1based>
  echo "$1" | cut -d'|' -f"$2"
}

# Set field (1-based) for a user; preserves comments and other lines
_set_field() {
  local key="$1" fnum="$2" val="$3"
  [[ -f "$GSU_USERS_FILE" ]] || return 1
  local tmp; tmp=$(mktemp "$GSU_CONFIG_DIR/.users.conf.XXXXXX") || return 1
  chmod 600 "$tmp" || { rm -f "$tmp"; return 1; }
  if ! awk -F'|' -v OFS='|' -v k="$key" -v f="$fnum" -v v="$val" '
    /^#/ || /^[[:space:]]*$/ { print; next }
    $1 == k { $f = v }
    { print }
  ' "$GSU_USERS_FILE" > "$tmp"; then
    rm -f "$tmp"
    return 1
  fi
  mv "$tmp" "$GSU_USERS_FILE"
}

_find_user() {
  _data_lines | grep "^${1}|" | head -n1
}

_user_exists() {
  [[ -n "$(_find_user "$1")" ]]
}

_get_current() {
  [[ -f "$GSU_CURRENT_FILE" ]] && cat "$GSU_CURRENT_FILE" | tr -d '[:space:]' || echo ""
}

_set_current() {
  echo "$1" > "$GSU_CURRENT_FILE"
  chmod 600 "$GSU_CURRENT_FILE"
}
