
# ── GitHub API ────────────────────────────────────────────────────────────────

# _api_request <token> <method> <url> [json]  — sets API_STATUS, API_BODY and
# API_EXPIRES. The token goes to curl on stdin, never into the process list.
_api_request() {
  local token="$1" method="$2" url="$3" body="${4:-}" response headers
  API_STATUS="000" API_BODY="" API_EXPIRES=""
  command -v curl >/dev/null 2>&1 || return 1
  [[ "$token" =~ ^[A-Za-z0-9_.-]+$ ]] || return 1
  headers=$(mktemp "$GSU_CONFIG_DIR/.headers.XXXXXX") || return 1
  local args=(-sS -K - -m 20 -X "$method" -D "$headers" -H "User-Agent: gsu"
    -H "Accept: application/json" -w '\n%{http_code}')
  [[ -n "$body" ]] && args+=(--data "$body")
  response=$(printf 'header = "Authorization: Bearer %s"\n' "$token" |
    curl "${args[@]}" "$url" 2>/dev/null) || { rm -f "$headers"; return 1; }
  API_STATUS="${response##*$'\n'}"
  API_BODY="${response%$'\n'*}"
  API_EXPIRES=$(tr -d '\r' < "$headers" |
    awk -F': ' 'tolower($1) == "github-authentication-token-expiration" { print $2 }')
  rm -f "$headers"
}

# _github_api <token> <method> <path> [json]
_github_api() {
  _api_request "$1" "$2" "https://api.github.com$3" "${4:-}"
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
