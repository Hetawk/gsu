# ── Token management ──────────────────────────────────────────────────────────

cmd_token() {
  _ensure_config_dir

  local key="${1:-}" service="${2:-}" token="${3:-}" label=""

  if [[ -z "$key" ]]; then
    cmd_list || return 1
    printf "User key: "
    read -r key || return 1
    key="${key// /}"
  fi

  _user_exists "$key" || die "User '$key' not found."

  if [[ -z "$service" ]]; then
    echo "  Services: github, gitlab, bitbucket, azure"
    printf "Service: "
    read -r service || return 1
    service="${service// /}"
  fi

  service=$(_service_name "$service")
  local fnum; fnum=$(_field_num "$service")
  local line; line=$(_find_user "$key")
  local current_val; current_val=$(_get_field "$line" "$fnum")
  if _field_has_plaintext "$current_val"; then
    die "Plaintext tokens found for '$key'/$service. Run 'gsu migrate-tokens' first."
  fi

  if [[ -z "$token" ]]; then
    local labels; labels=$(_mask_tokens_field "$current_val")
    [[ -n "$labels" ]] && info "Existing tokens: $labels"
    printf "Token label [personal]: "
    read -r label || return 1
    label="${label:-personal}"
    printf "Token (Enter to skip): "
    read -rs token
    echo
  else
    warn "Tokens supplied as command-line arguments may enter shell history; prefer the interactive prompt."
    if [[ "$token" == *=* ]]; then
      label="${token%%=*}"
      token="${token#*=}"
    else
      label="personal"
    fi
  fi

  [[ -z "$token" ]] && { info "Skipped."; return 0; }
  _valid_token_label "$label" ||
    die "Token labels may not contain commas, pipes, equals signs, or control characters."

  if ! _keyring_call set "$key" "$service" "$label" "$token"; then
    die "Token was not saved; check the OS keyring setup and try again."
  fi

  local found_label=0 entry existing_label updated_field=""
  while IFS= read -r entry; do
    [[ "$entry" == *=* ]] || continue
    existing_label="${entry%%=*}"
    _valid_token_label "$existing_label" || continue
    [[ "$existing_label" == "$label" ]] && found_label=1
    [[ "$existing_label" == "$label" ]] && continue
    updated_field="${updated_field:+$updated_field,}${existing_label}="
  done < <(printf '%s\n' "$current_val" | tr ',' '\n')
  if [[ "$found_label" -eq 0 ]]; then
    updated_field="${updated_field:+$updated_field,}${label}="
    if ! _set_field "$key" "$fnum" "$updated_field"; then
      _keyring_call delete "$key" "$service" "$label" >/dev/null 2>&1 || true
      die "Token was saved securely but its profile metadata could not be updated."
    fi
  fi

  local host; host=$(_service_host "$service")
  _install_credential_helper "$host"
  info "Git credential helper configured for $host."
  [[ "$service" == "github" ]] && _learn_login "$key" --refresh
  _expiry_forget "$key" "$service" "$label"
  _expiry_check "$key" "$service" "$label" "$token"
  local warning
  warning=$(_expiry_warning "$key" "$service" "$label") && warn "$warning"
  _auto_sync
  echo
  ok "Token set for ${BOLD}$service${NC} (user: $key, label: $label)"
  echo
}

cmd_token_remove() {
  _ensure_config_dir

  local key="${1:-}" service="${2:-}" label="${3:-}"

  [[ -z "$key" ]] && die "Usage: gsu token-remove <key> <service> [label]"
  _user_exists "$key" || die "User '$key' not found."
  [[ -z "$service" ]] && die "Usage: gsu token-remove <key> <service> [label]"

  service=$(_service_name "$service")
  local fnum; fnum=$(_field_num "$service")
  local line; line=$(_find_user "$key")
  local current_val; current_val=$(_get_field "$line" "$fnum")

  [[ -z "$current_val" ]] && die "No tokens configured for $service ($key)."
  _field_has_plaintext "$current_val" &&
    die "Plaintext tokens found for '$key'/$service. Run 'gsu migrate-tokens' first."

  if [[ -z "$label" ]]; then
    info "Secure token labels for $service ($key):"
    _field_token_labels "$current_val" | sed 's/^/    /'
    printf "Label to remove: "
    read -r label || return 1
  fi

  _valid_token_label "$label" || die "Invalid token label: $label"
  local found_label=0 entry existing_label updated_field=""
  while IFS= read -r entry; do
    [[ "$entry" == *=* ]] || continue
    existing_label="${entry%%=*}"
    [[ "$existing_label" == "$label" ]] && found_label=1
    [[ "$existing_label" == "$label" ]] && continue
    _valid_token_label "$existing_label" || continue
    updated_field="${updated_field:+$updated_field,}${existing_label}="
  done < <(printf '%s\n' "$current_val" | tr ',' '\n')
  [[ "$found_label" -eq 1 ]] || die "Label '$label' not found in $service tokens for $key."

  _keyring_call delete "$key" "$service" "$label" ||
    die "Could not remove the token from the OS keyring; profile metadata was left unchanged."
  _set_field "$key" "$fnum" "$updated_field" ||
    die "Token was removed from the OS keyring but profile metadata could not be updated."
  _expiry_forget "$key" "$service" "$label"
  [[ "$service" == "github" && -z "$updated_field" ]] && _owner_forget_login "$key"
  _auto_sync
  ok "Removed token '$label' from $service ($key)"
}

cmd_tokens() {
  _ensure_config_dir

  local key="${1:-}"
  if [[ -z "$key" ]]; then
    cmd_list || return 1
    printf "User key: "
    read -r key || return 1
    key="${key// /}"
  fi

  _user_exists "$key" || die "User '$key' not found."

  local line; line=$(_find_user "$key")
  local services=("github" "gitlab" "bitbucket" "azure")
  local fnums=(4 5 6 7)

  echo
  hdr "  Tokens for user: $key"
  echo "  ─────────────────────────────"
  for i in "${!services[@]}"; do
    local svc="${services[$i]}"
    local fnum="${fnums[$i]}"
    local val; val=$(_get_field "$line" "$fnum")
    if [[ -n "$val" ]]; then
      echo -e "  ${CYAN}$svc${NC}: $(_mask_tokens_field "$val")"
    else
      echo -e "  ${DIM}$svc: (none)${NC}"
    fi
  done
  echo

  printf "Add/update a token now? (y/N): "
  read -r yn || true
  if [[ "$yn" =~ ^[Yy]$ ]]; then
    printf "Service (github/gitlab/bitbucket/azure): "
    read -r svc || return 1
    cmd_token "$key" "$svc"
  fi
}

