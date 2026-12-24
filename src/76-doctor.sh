
# ── gsu doctor ────────────────────────────────────────────────────────────────

_problem() { warn "$*"; DOCTOR_PROBLEMS=$((DOCTOR_PROBLEMS + 1)); }

_fixed() { ok "Fixed: $*"; DOCTOR_PROBLEMS=$((DOCTOR_PROBLEMS - 1)); }

# The helper Git would ask first for <url>.
_first_helper() {
  local host="$1" helper first=""
  while IFS= read -r helper; do
    if [[ -z "$helper" ]]; then
      first=""
    elif [[ -z "$first" ]]; then
      first="$helper"
    fi
  done < <(git config --get-regexp '^credential\.(https://'"${host//./\\.}"'\.)?helper$' 2>/dev/null |
    sed -E 's/^[^ ]+ ?//')
  printf '%s' "$first"
}

_doctor_setup() {
  local fix="$1" key has_token=0
  _git_supports_auto ||
    _problem "Git is older than 2.36, so commit names and emails do not switch. Update Git."
  if _auto_machine_on; then
    ok "Automatic switching is on for this machine."
    if ! _include_in_place || [[ ! -f "$GSU_AUTO_CONFIG" ]]; then
      _problem "The switching rules are not active in the global Git config."
      [[ "$fix" -eq 1 ]] && _auto_sync && _fixed "rebuilt the switching rules."
    fi
  else
    warn "Automatic switching is off for this machine (gsu auto on)."
  fi
  while IFS= read -r key; do
    _key_has_token "$key" github && has_token=1
  done < <(_all_keys)
  if [[ "$has_token" -eq 1 ]] &&
    ! _is_gsu_helper "$(_machine_git_config --get-all credential.https://github.com.helper |
      awk '$0 == "" { first = ""; next } first == "" { first = $0 } END { print first }')"; then
    _problem "gsu is not the first Git credential helper for github.com."
    [[ "$fix" -eq 1 ]] && _install_credential_helper github.com &&
      _fixed "gsu now answers first for github.com."
  fi
}

_doctor_token() {
  local key="$1" owner="$2" repo="$3" token login
  token=$(_github_token "$key") || { _problem "No GitHub token saved for '$key': gsu token $key github"; return; }
  _github_api "$token" GET /user || { warn "Could not reach GitHub to check the token."; return; }
  if [[ "$API_STATUS" != "200" ]]; then
    _problem "The token of '$key' does not work (HTTP $API_STATUS): gsu token $key github"
    return
  fi
  login=$(_json_string login "$API_BODY")
  ok "The token of '$key' works (GitHub login: $login)."
  _github_api "$token" GET "/repos/$owner/$repo" || return
  if [[ "$API_STATUS" != "200" ]]; then
    _problem "'$login' cannot see $owner/$repo (HTTP $API_STATUS): no access, or it does not exist yet."
  elif printf '%s' "$API_BODY" | grep -Eq '"push":[[:space:]]*true'; then
    ok "'$login' can push to $owner/$repo."
  else
    _problem "'$login' can read $owner/$repo but cannot push to it."
  fi
}

_doctor_scan() {
  if ! _scan_on; then
    warn "The secret scan before push is off (gsu scan on)."
  elif _hook_present; then
    ok "Pushes from here are scanned for secrets."
  elif [[ "$1" -eq 1 ]] && _scan_install_hook; then
    ok "Fixed: added the secret scan to this repository."
  elif [[ -n "$(git config --get core.hooksPath 2>/dev/null)" ]]; then
    warn "Own hooks folder: add 'gsu scan --pre-push \"\$@\"' to its pre-push hook."
  else
    info "The secret scan is added on the first push over HTTPS (now: gsu doctor --fix)."
  fi
}

_doctor_expiry() {
  local key="$1" service="$2" label warning
  label=$(_token_label "$(_user_value "$key" "$(_field_num "$service")")") || return 0
  _expiry_refresh "$key"
  if warning=$(_expiry_warning "$key" "$service" "$label"); then
    _problem "$warning"
  elif warning=$(_expiry_date "$key" "$service" "$label"); then
    info "That token expires on $warning."
  fi
}

cmd_doctor() {
  local fix=0 url host owner repo email name source commit_keys push_key="" owner_key="" helper
  [[ "${1:-}" == "--fix" ]] && fix=1
  [[ -z "${1:-}" || "${1:-}" == "--fix" ]] || die "Usage: gsu doctor [--fix]"
  DOCTOR_PROBLEMS=0
  echo
  hdr "  gsu doctor"
  _doctor_setup "$fix"

  if ! git rev-parse --git-dir >/dev/null 2>&1; then
    info "Run this inside a repository to check its account."
    echo
    [[ "$DOCTOR_PROBLEMS" -eq 0 ]]
    return
  fi
  _auto_repo_on || warn "Automatic switching is off for this repository (gsu auto on --repo)."

  name=$(git config user.name 2>/dev/null)
  email=$(git config user.email 2>/dev/null)
  source=$(git config --show-origin --get user.email 2>/dev/null | cut -f1)
  case "$source" in
    *"$(basename "$GSU_CONFIG_DIR")/auto/machine"*) source="machine-wide user" ;;
    *.folder.gitconfig) source="folder rule" ;;
    *"$(basename "$GSU_CONFIG_DIR")/auto/"*) source="owner rule" ;;
    file:.git/config|*/.git/config) source="set in this repository" ;;
    *) source="machine-wide setting" ;;
  esac
  commit_keys=$(_email_keys "$email" | tr '\n' ' ')
  _doctor_scan "$fix"

  if ! url=$(_repo_remote_url) || ! _parse_remote "$url"; then
    info "No remote yet. Commits use: $name <$email>  [user: ${commit_keys:-none }— $source]"
    echo
    [[ "$DOCTOR_PROBLEMS" -eq 0 ]]
    return
  fi
  host="$REMOTE_HOST" owner="$REMOTE_OWNER" repo="$REMOTE_REPO"
  local protocol="$REMOTE_PROTO"
  info "Remote: $host/$owner/$repo ($protocol)"
  owner_key=$(_owner_key "$host" "$owner")
  info "Commits as: $name <$email>  [user: ${commit_keys:-none }— $source]"

  if [[ "$protocol" != "https" ]]; then
    info "Pushes over $protocol use your SSH key; gsu tokens are not involved."
  elif _host_service "$host" >/dev/null; then
    local path="" username="" service
    service=$(_host_service "$host")
    [[ "$(git config --bool --get-urlmatch credential.useHttpPath "https://$host/$owner/$repo" 2>/dev/null)" == "true" ]] &&
      path="$owner/$repo"
    [[ "$url" == https://*@* ]] && username="${url#https://}" && username="${username%%@*}" &&
      username="${username%%:*}"
    helper=$(_first_helper "$host")
    if ! _is_gsu_helper "$helper"; then
      _problem "Git asks another helper before gsu here: ${helper:-none}"
    elif _pick_account "$service" "$host" "$path" "$username" \
      "$([[ "$helper" == *git-credential-gsu-local ]] && echo 1 || echo 0)"; then
      push_key="$PICKED_KEY"
      info "Pushes as: $push_key"
      [[ "$service" == "github" ]] && _doctor_token "$push_key" "$owner" "$repo"
      _doctor_expiry "$push_key" "$service"
    else
      _problem "gsu has no token for this repository: gsu token ${owner_key:-<key>} $service"
    fi
  fi

  if [[ -n "$push_key" && " $commit_keys" != *" $push_key "* ]]; then
    _problem "Commits and pushes use different accounts."
    if [[ "$fix" -eq 1 ]] && ! git config --local --get user.email >/dev/null 2>&1; then
      cmd_local "$push_key" >/dev/null && _fixed "this repository now commits as '$push_key'."
    else
      info "To use one account: gsu local ${owner_key:-$push_key}"
    fi
  fi
  if [[ -n "$owner_key" && -n "$push_key" && "$owner_key" != "$push_key" ]]; then
    _problem "'$owner' is your account '$owner_key', but this repo pushes as '$push_key'."
    info "To switch: gsu local $owner_key"
  fi

  echo
  if [[ "$DOCTOR_PROBLEMS" -eq 0 ]]; then
    ok "No problems found."
  else
    warn "$DOCTOR_PROBLEMS problem(s).$([[ "$fix" -eq 0 ]] && echo ' Try: gsu doctor --fix')"
  fi
  echo
  [[ "$DOCTOR_PROBLEMS" -eq 0 ]]
}
