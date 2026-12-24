
# ── Token expiry ──────────────────────────────────────────────────────────────
# GitHub and GitLab say when a token expires. The date is cached, so warnings
# cost no network call during Git operations. No token is stored here.
GSU_EXPIRY_FILE="$GSU_CONFIG_DIR/expiry"

# Keep the lines an awk condition accepts.
_expiry_keep() {
  local condition="$1" tmp
  shift
  [[ -f "$GSU_EXPIRY_FILE" ]] || return 0
  tmp=$(mktemp "$GSU_CONFIG_DIR/.expiry.XXXXXX") || return 1
  awk -F'|' "$@" "$condition" "$GSU_EXPIRY_FILE" > "$tmp" && mv "$tmp" "$GSU_EXPIRY_FILE"
}

# _expiry_forget <key> [service [label]]
_expiry_forget() {
  _expiry_keep '!($1 == k && (s == "" || $2 == s) && (l == "" || $3 == l))' \
    -v k="$1" -v s="${2:-}" -v l="${3:-}"
}

# _expiry_record <key> <service> <label> <YYYY-MM-DD, or empty for none>
_expiry_record() {
  _expiry_forget "$1" "$2" "$3"
  [[ "$4" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || return 0
  printf '%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" >> "$GSU_EXPIRY_FILE"
  chmod 600 "$GSU_EXPIRY_FILE"
}

_expiry_date() {
  [[ -f "$GSU_EXPIRY_FILE" ]] || return 1
  awk -F'|' -v k="$1" -v s="$2" -v l="$3" \
    '$1 == k && $2 == s && $3 == l { print $4; f = 1 } END { exit !f }' "$GSU_EXPIRY_FILE"
}

# Whole days from today until a date (negative once it has passed).
_days_until() {
  awk -v a="${GSU_TODAY:-$(date -u +%Y-%m-%d)}" -v b="$1" '
    function day(d,   p, y, m) {
      split(d, p, "-"); y = p[1]; m = p[2]
      if (m < 3) { y--; m += 12 }
      return 365 * y + int(y / 4) - int(y / 100) + int(y / 400) + int((153 * (m - 3) + 2) / 5) + p[3]
    }
    BEGIN { print day(b) - day(a) }'
}

# Prints a warning when a token has expired or is about to.
_expiry_warning() {
  local key="$1" service="$2" label="$3" date days limit
  date=$(_expiry_date "$key" "$service" "$label") || return 1
  days=$(_days_until "$date")
  limit=$(git config --get gsu.expiryWarnDays 2>/dev/null)
  [[ "$limit" =~ ^[0-9]+$ ]] || limit=14
  if (( days < 0 )); then
    printf "the %s token of '%s' expired on %s: gsu token %s %s" \
      "$service" "$key" "$date" "$key" "$service"
  elif (( days <= limit )); then
    printf "the %s token of '%s' expires in %s day(s), on %s" "$service" "$key" "$days" "$date"
  else
    return 1
  fi
}

# Ask the service and remember the answer. Silent when it cannot be asked.
_expiry_check() {
  local key="$1" service="$2" label="$3" token="$4" date=""
  case "$service" in
    github)
      _github_api "$token" GET /user || return 0
      [[ "$API_STATUS" == "200" ]] || return 0
      date="${API_EXPIRES:0:10}"
      ;;
    gitlab)
      _api_request "$token" GET https://gitlab.com/api/v4/personal_access_tokens/self || return 0
      [[ "$API_STATUS" == "200" ]] || return 0
      date=$(_json_string expires_at "$API_BODY")
      ;;
    *) return 0 ;;
  esac
  _expiry_record "$key" "$service" "$label" "$date"
}

_expiry_refresh() {
  local key="$1" line service label token
  line=$(_find_user "$key")
  for service in github gitlab; do
    while IFS= read -r label; do
      token=$(_keyring_call get "$key" "$service" "$label" 2>/dev/null) || continue
      [[ -n "$token" ]] && _expiry_check "$key" "$service" "$label" "$token"
    done < <(_field_token_labels "$(_get_field "$line" "$(_field_num "$service")")")
  done
}

cmd_expiry() {
  local key service label date warning
  info "Asking GitHub and GitLab when your tokens expire..."
  while IFS= read -r key; do
    _expiry_refresh "$key"
  done < <(_all_keys)
  echo
  hdr "  Token expiry"
  if [[ -s "$GSU_EXPIRY_FILE" ]]; then
    while IFS='|' read -r key service label date; do
      if warning=$(_expiry_warning "$key" "$service" "$label"); then
        warn "$warning"
      else
        echo "  $key ($service, $label): $date"
      fi
    done < "$GSU_EXPIRY_FILE"
  else
    echo "  No token reports an expiry date."
  fi
  echo
}
