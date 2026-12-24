# The command Git runs. An absolute path keeps it working where gsu is not on
# PATH (GUI apps, cron, non-interactive ssh).
_helper_command() {
  local bin="$GSU_INSTALL_DIR/gsu"
  if [[ ! -x "$bin" ]]; then
    printf '!gsu credential'
  elif [[ "$bin" == "$HOME/"* ]]; then
    printf '!"$HOME/%s" credential' "${bin#"$HOME/"}"
  else
    printf '!"%s" credential' "$bin"
  fi
}

_is_gsu_helper() {
  case "$1" in
    '!gsu credential'|*'/gsu" credential'|*'/gsu credential'|*git-credential-gsu-local) return 0 ;;
  esac
  return 1
}

# Machine-level configuration, never the current repository's.
_machine_git_config() {
  (unset GIT_DIR GIT_WORK_TREE; cd / && git config "$@" 2>/dev/null)
}

_install_credential_helper() {
  local host="$1"
  local config_key="credential.https://${host}.helper"
  local helpers=() wanted=() helper has_host_helpers=0

  while IFS= read -r helper; do
    helpers+=("$helper")
    has_host_helpers=1
  done < <(_machine_git_config --get-all "$config_key")

  if [[ "$has_host_helpers" -eq 0 ]]; then
    while IFS= read -r helper; do
      helpers+=("$helper")
    done < <(_machine_git_config --get-all credential.helper)
  fi

  for helper in "${helpers[@]}"; do
    if [[ -z "$helper" ]]; then
      wanted=()
    elif ! _is_gsu_helper "$helper"; then
      wanted+=("$helper")
    fi
  done
  wanted=("" "$(_helper_command)" "${wanted[@]}")

  [[ "$(git config --global --get-all "$config_key" 2>/dev/null)" == "$(printf '%s\n' "${wanted[@]}")" ]] &&
    return 0

  git config --global --unset-all "$config_key" >/dev/null 2>&1 || true
  for helper in "${wanted[@]}"; do
    git config --global --add "$config_key" "$helper" ||
      die "Could not configure the Git credential helper for $host."
  done
}

_configure_user_credential_helpers() {
  local line="$1"
  local services=("github" "gitlab" "bitbucket" "azure")
  local fields=(4 5 6 7)
  local i field

  for i in "${!services[@]}"; do
    field=$(_get_field "$line" "${fields[$i]}")
    if [[ -n "$(_field_token_labels "$field")" ]]; then
      _install_credential_helper "$(_service_host "${services[$i]}")"
    fi
  done
}

# The label whose token is used: "personal", else the first one.
_token_label() {
  local labels
  labels=$(_field_token_labels "$1")
  if printf '%s\n' "$labels" | grep -qx personal; then
    echo personal
  else
    printf '%s\n' "$labels" | grep -m1 .
  fi
}

_credential_token() {
  local key="$1" service="$2" field="$3"
  local selected_label value

  if _field_has_plaintext "$field"; then
    err "Plaintext tokens found for '$key'/$service. Run 'gsu migrate-tokens' before using them."
    return 2
  fi
  selected_label=$(_token_label "$field") || return 1
  value=$(_keyring_call get "$key" "$service" "$selected_label") || return $?
  [[ -n "$value" ]] || return 1
  printf '%s' "$value"
}

# Say so (on stderr) before using another account than the repository owner's.
_warn_other_account() {
  local service="$1" host="$2" path="${3#/}" used="$4" owner="" url owner_key
  if [[ -n "$path" ]]; then
    owner="${path%%/*}"
  elif url=$(_repo_remote_url "$host"); then
    _parse_remote "$url" && owner="$REMOTE_OWNER"
  fi
  owner_key=$(_owner_key "$host" "$owner") || return 0
  [[ "$owner_key" != "$used" ]] && _key_has_token "$owner_key" "$service" &&
    echo "gsu: warning: using account '$used' for a repository of '$owner' (your account '$owner_key')." >&2
  return 0
}

cmd_credential() {
  local operation="${1:-}" service=""

  case "$operation" in
    get)
      local protocol="" host="" username="" path="" name="" value="" force_repo=0
      [[ "${2:-}" == "--repo-user" ]] && force_repo=1
      while IFS='=' read -r name value; do
        value="${value%$'\r'}"
        case "$name" in
          protocol) protocol="$value" ;;
          host)     host="$value" ;;
          username) username="$value" ;;
          path)     path="$value" ;;
        esac
      done

      [[ "$protocol" == "https" ]] || return 0
      host=$(_lower "$host")
      host="${host%:443}"

      case "$host" in
        github.com)    service="github" ;;
        gitlab.com)    service="gitlab" ;;
        bitbucket.org) service="bitbucket" ;;
        dev.azure.com) service="azure" ;;
        *)             return 0 ;;
      esac

      # Git runs pre-push after this, so the repository is covered in time.
      if [[ -z "$path" ]] || _repo_has_remote "$host" "${path#/}"; then
        _scan_install_hook >/dev/null 2>&1
      fi

      local status=0
      _pick_account "$service" "$host" "$path" "$username" "$force_repo" || {
        status=$?
        [[ "$status" -eq 1 ]] && return 0
        return "$status"
      }
      _warn_other_account "$service" "$host" "$path" "$PICKED_KEY"
      local label warning
      label=$(_token_label "$(_user_value "$PICKED_KEY" "$(_field_num "$service")")")
      warning=$(_expiry_warning "$PICKED_KEY" "$service" "$label") &&
        echo "gsu: warning: $warning" >&2

      if [[ -z "$username" ]]; then
        case "$service" in
          github)    username="x-access-token" ;;
          gitlab)    username="oauth2" ;;
          bitbucket) username="x-token-auth" ;;
          azure)     username="gsu" ;;
        esac
      fi
      printf 'username=%s\npassword=%s\n\n' "$username" "$PICKED_TOKEN"
      ;;
    store|erase)
      return 0
      ;;
    install)
      service="${2:-}"
      if [[ -n "$service" ]]; then
        _install_credential_helper "$(_service_host "$service")"
        ok "Git credential helper configured for $(_service_host "$service")."
      else
        local services=("github" "gitlab" "bitbucket" "azure")
        for service in "${services[@]}"; do
          _install_credential_helper "$(_service_host "$service")"
        done
        ok "Git credential helpers configured."
      fi
      ;;
    *)
      die "Usage: gsu credential <get|store|erase|install [service]>"
      ;;
  esac
}

