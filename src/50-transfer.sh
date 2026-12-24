# ── Import / Export ───────────────────────────────────────────────────────────

cmd_export() {
  _ensure_config_dir
  _migrate_legacy

  local outfile="${1:-}"
  local keys=()
  while IFS= read -r k; do [[ -n "$k" ]] && keys+=("$k"); done < <(_all_keys)
  [[ ${#keys[@]} -eq 0 ]] && die "No users to export."

  local content
  content="# gsu users export — $(date '+%Y-%m-%d %H:%M')
# Source: $HOSTNAME
# Format: KEY|NAME|EMAIL|GITHUB_TOKENS|GITLAB_TOKENS|BITBUCKET_TOKENS|AZURE_TOKENS
# ⚠  Tokens are MASKED in this export (replaced with ****)
# Import with: gsu import <file>
"

  while IFS= read -r line; do
    local export_line
    export_line=$(printf '%s\n' "$line" | awk -F'|' -v OFS='|' '
      /^#/ || /^[[:space:]]*$/ { print; next }
      {
        for (field = 4; field <= 7; field++) {
          count = split($field, entries, ",")
          masked = ""
          for (i = 1; i <= count; i++) {
            if (entries[i] !~ /=/) {
              if (entries[i] != "" && entries[i] != "****") {
                masked = masked (masked == "" ? "" : ",") "personal=****"
              }
              continue
            }
            label = substr(entries[i], 1, index(entries[i], "=") - 1)
            value = substr(entries[i], index(entries[i], "=") + 1)
            if (label == "" || label ~ /[,|=]/ || label ~ /[[:cntrl:]]/) continue
            if (value != "" && value != "****") value = "****"
            masked = masked (masked == "" ? "" : ",") label "=" value
          }
          $field = masked
        }
        print
      }
    ')
    content+="${export_line}
"
  done < <(_data_lines)

  if [[ -n "$outfile" ]]; then
    echo "$content" > "$outfile"
    ok "Exported ${#keys[@]} user(s) to $outfile"
    info "Tokens are masked for safe sharing."
  else
    echo "$content"
  fi
}

cmd_import() {
  _ensure_config_dir

  local infile="${1:-}"
  if [[ -z "$infile" ]]; then
    printf "File to import from: "
    read -r infile || return 1
  fi
  [[ ! -f "$infile" ]] && die "File not found: $infile"
  _file_has_plaintext_tokens "$infile" &&
    die "Import contains plaintext tokens. Refusing to copy them; use a masked export or 'gsu token' to save secrets securely."

  local imported=0 skipped=0 sanitized updated line key
  sanitized=$(mktemp "$GSU_CONFIG_DIR/.import.XXXXXX") || return 1
  updated=$(mktemp "$GSU_CONFIG_DIR/.users.conf.XXXXXX") || {
    rm -f "$sanitized"
    return 1
  }
  chmod 600 "$sanitized" "$updated" || {
    rm -f "$sanitized" "$updated"
    return 1
  }
  if ! _sanitize_token_file_to "$infile" "$sanitized"; then
    rm -f "$sanitized" "$updated"
    return 1
  fi
  cat "$GSU_USERS_FILE" > "$updated"
  local imported_keys=()
  echo
  while IFS= read -r line; do
    [[ "$line" =~ ^# ]] && continue
    [[ -z "${line// /}" ]] && continue
    local key; key=$(echo "$line" | cut -d'|' -f1)
    local already_imported=0 existing_key
    for existing_key in "${imported_keys[@]}"; do
      [[ "$existing_key" == "$key" ]] && already_imported=1
    done
    if [[ -z "$key" || "$key" == "$line" ]]; then
      warn "  Skipping malformed profile line."
      ((skipped++))
    elif _user_exists "$key" || [[ "$already_imported" -eq 1 ]]; then
      warn "  Skipping existing user: $key"
      ((skipped++))
    else
      printf '%s\n' "$line" >> "$updated"
      imported_keys+=("$key")
      ok "  Imported: $key"
      ((imported++))
    fi
  done < "$sanitized"
  rm -f "$sanitized"
  if ! mv "$updated" "$GSU_USERS_FILE"; then
    rm -f "$updated"
    die "Could not update the GSU profile file."
  fi

  echo
  ok "Import complete: ${BOLD}$imported${NC} imported, $skipped skipped."
  _auto_sync
  info "If importing a masked export, re-enter tokens with 'gsu token'."
  echo
}

cmd_migrate_tokens() {
  _ensure_config_dir

  [[ -z "${1:-}" || "${1:-}" == "--legacy" ]] ||
    die "Usage: gsu migrate-tokens [--legacy]"

  if [[ "${1:-}" == "--legacy" ]]; then
    local legacy_file="$HOME/.config/git-users.conf"
    local legacy_current="$HOME/.config/git-current-user"
    [[ -f "$legacy_file" ]] || die "Legacy file not found: $legacy_file"
    if _file_has_plaintext_tokens "$legacy_file"; then
      _secure_token_file "$legacy_file" ||
        die "Legacy tokens could not all be secured; the source file was left unchanged."
    fi
    cmd_import "$legacy_file"
    if [[ -f "$legacy_current" && -z "$(_get_current)" ]]; then
      local legacy_key; legacy_key=$(cat "$legacy_current" | tr -d '[:space:]')
      _user_exists "$legacy_key" && _set_current "$legacy_key"
    fi
    touch "$GSU_CONFIG_DIR/.migrated"
    ok "Legacy profiles imported; any plaintext tokens were moved to the OS keyring."
    return 0
  fi

  if ! _file_has_plaintext_tokens "$GSU_USERS_FILE"; then
    info "No plaintext tokens found in $GSU_USERS_FILE."
    return 0
  fi
  _secure_token_file "$GSU_USERS_FILE" ||
    die "Tokens could not all be secured; the source file was left unchanged."
  ok "Tokens migrated to the OS keyring; plaintext values were removed from the config."
}

