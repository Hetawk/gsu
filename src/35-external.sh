# Display labels and storage status without token values.
_mask_tokens_field() {
  local field="$1"
  [[ -z "$field" ]] && return
  local result="" entry label token status
  while IFS= read -r entry; do
    if [[ "$entry" != *=* ]]; then
      [[ -n "$entry" && "$entry" != "****" ]] &&
        result="${result:+$result, }legacy plaintext (run gsu migrate-tokens)"
      continue
    fi
    label="${entry%%=*}"
    token="${entry#*=}"
    _valid_token_label "$label" || continue
    if [[ -n "$token" && "$token" != "****" ]]; then
      status="legacy plaintext; run gsu migrate-tokens"
    else
      status="OS keyring"
    fi
    result="${result:+$result, }${label} (${status})"
  done < <(echo "$field" | tr ',' '\n')
  echo "$result"
}

# Clear credentials for a git host (works with any configured credential helper)
_clear_cred() {
  local host="$1"
  printf "protocol=https\nhost=%s\n\n" "$host" | git credential reject 2>/dev/null || true
}

# Switch the GitHub CLI account when the profile key matches its GitHub login.
_switch_github_cli() {
  local key="$1"
  local github_user

  if ! command -v gh >/dev/null 2>&1; then
    warn "GitHub CLI ('gh') is not installed; GitHub CLI account was not switched."
    return 0
  fi

  github_user=$(
    gh auth status --hostname github.com 2>&1 |
      sed -nE 's/.*account ([^ ]+) \(.*/\1/p' |
      awk -v wanted="$key" 'tolower($0) == tolower(wanted) { print; exit }'
  )
  if [[ -z "$github_user" ]]; then
    warn "GitHub CLI account '$key' is not authenticated."
    echo "  Run: gh auth login --hostname github.com"
    echo "  Or authenticate '$key' before switching with gsu."
    return 1
  fi

  if gh auth switch --hostname github.com --user "$github_user" >/dev/null 2>&1; then
    info "GitHub CLI account switched to: $github_user"
    return 0
  fi

  warn "GitHub CLI account '$github_user' could not be selected."
  echo "  Run: gh auth login --hostname github.com"
  echo "  Or verify that '$github_user' is available to the GitHub CLI."
  return 1
}

