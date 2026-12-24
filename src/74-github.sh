
# ── GitHub API ────────────────────────────────────────────────────────────────

# _github_api <token> <method> <path> [json]  — sets API_STATUS and API_BODY.
# The token goes to curl on stdin, so it never appears in the process list.
_github_api() {
  local token="$1" method="$2" path="$3" body="${4:-}" response
  local args=(-sS -K - -m 20 -X "$method" -H "Accept: application/vnd.github+json"
    -H "User-Agent: gsu" -w '\n%{http_code}')
  API_STATUS="000" API_BODY=""
  command -v curl >/dev/null 2>&1 || return 1
  [[ "$token" =~ ^[A-Za-z0-9_.-]+$ ]] || return 1
  [[ -n "$body" ]] && args+=(--data "$body")
  response=$(printf 'header = "Authorization: Bearer %s"\n' "$token" |
    curl "${args[@]}" "https://api.github.com$path" 2>/dev/null) || return 1
  API_STATUS="${response##*$'\n'}"
  API_BODY="${response%$'\n'*}"
}

_json_string() {
  printf '%s' "$2" | grep -o "\"$1\":[[:space:]]*\"[^\"]*\"" | head -n1 |
    sed -E 's/^"[^"]*":[[:space:]]*"(.*)"$/\1/'
}

# Prints a user's GitHub token; fails when there is none.
_github_token() {
  local line; line=$(_find_user "$1")
  [[ -n "$line" ]] || return 1
  [[ -n "$(_field_token_labels "$(_get_field "$line" 4)")" ]] || return 1
  _credential_token "$1" github "$(_get_field "$line" 4)" 2>/dev/null
}

# Remember which GitHub login a user's token belongs to.
_learn_login() {
  local key="$1" token login
  if [[ "${2:-}" != "--refresh" ]] &&
    _owner_entries | awk -F'|' -v k="$key" '$3 == k && $4 == "login" { f = 1 } END { exit !f }'; then
    return 0
  fi
  token=$(_github_token "$key") || return 0
  _github_api "$token" GET /user || return 0
  [[ "$API_STATUS" == "200" ]] || return 0
  login=$(_json_string login "$API_BODY")
  [[ "$login" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] || return 0
  _owner_forget_login "$key"
  printf 'github.com|%s|%s|login\n' "$login" "$key" >> "$GSU_OWNERS_FILE"
  chmod 600 "$GSU_OWNERS_FILE"
}
