
# ── gsu repo ──────────────────────────────────────────────────────────────────

cmd_repo() {
  local usage="Usage: gsu repo create <[owner/]name> [--public] [--user <key>] [--add-remote]"
  [[ "${1:-}" == "create" ]] || die "$usage"
  shift
  local target="" private=true key="" add_remote=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --public) private=false ;;
      --private) private=true ;;
      --add-remote) add_remote=1 ;;
      --user) [[ -n "${2:-}" ]] || die "$usage"; key="$2"; shift ;;
      -*) die "$usage" ;;
      *) [[ -z "$target" ]] || die "$usage"; target="$1" ;;
    esac
    shift
  done
  [[ -n "$target" ]] || die "$usage"

  local owner="" name="$target"
  [[ "$target" == */* ]] && owner="${target%%/*}" name="${target#*/}"
  [[ "$name" =~ ^[A-Za-z0-9_.-]+$ ]] || die "Invalid repository name: $name"
  [[ -z "$owner" || "$owner" =~ ^[A-Za-z0-9_.-]+$ ]] || die "Invalid owner: $owner"

  [[ -n "$key" ]] || key=$(_owner_key github.com "$owner")
  # in a plain folder, its folder rule
  [[ -n "$key" ]] || git rev-parse --git-dir >/dev/null 2>&1 || key=$(_folder_key)
  # otherwise whoever commits here (local identity, owner rule or machine user)
  [[ -n "$key" ]] || key=$(_email_keys "$(git config user.email 2>/dev/null)" | head -n1)
  [[ -n "$key" ]] || key=$(_get_current)
  _user_exists "$key" || die "No user to create it with. Add --user <key>."

  local token login endpoint
  token=$(_github_token "$key") || die "No GitHub token saved for '$key': gsu token $key github"
  _github_api "$token" GET /user || die "Could not reach GitHub."
  [[ "$API_STATUS" == "200" ]] || die "The token of '$key' does not work (HTTP $API_STATUS)."
  login=$(_json_string login "$API_BODY")
  [[ -n "$owner" ]] || owner="$login"
  if [[ "$(_lower "$owner")" == "$(_lower "$login")" ]]; then
    endpoint="/user/repos"
  else
    endpoint="/orgs/$owner/repos"
  fi

  info "Creating $owner/$name as '$key' (GitHub login: $login)..."
  _github_api "$token" POST "$endpoint" "{\"name\":\"$name\",\"private\":$private}" ||
    die "Could not reach GitHub."
  [[ "$API_STATUS" == "201" ]] ||
    die "GitHub refused (HTTP $API_STATUS): $(_json_string message "$API_BODY")"

  local url="https://github.com/$owner/$name.git"
  ok "Created $([[ "$private" == true ]] && echo private || echo public) repository: $url"
  if [[ "$add_remote" -eq 1 ]]; then
    if ! git rev-parse --git-dir >/dev/null 2>&1; then
      warn "Not in a git repository; no remote added."
    elif git remote get-url origin >/dev/null 2>&1; then
      warn "'origin' already exists; it was not changed."
    else
      git remote add origin "$url" && ok "Added it as 'origin'."
    fi
  fi
}
