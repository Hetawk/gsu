
# ── Repository context: which account does a remote belong to? ────────────────
GSU_OWNERS_FILE="$GSU_CONFIG_DIR/owners"

_lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

# Sets REMOTE_PROTO, REMOTE_HOST, REMOTE_OWNER and REMOTE_REPO from a remote URL.
_parse_remote() {
  local url="$1" rest authority
  REMOTE_PROTO="" REMOTE_HOST="" REMOTE_OWNER="" REMOTE_REPO=""
  case "$url" in
    https://*|http://*|ssh://*)
      REMOTE_PROTO="${url%%://*}"
      rest="${url#*://}"
      [[ "$rest" == */* ]] || return 1
      authority="${rest%%/*}"
      rest="${rest#*/}"
      authority="${authority##*@}"
      REMOTE_HOST="${authority%%:*}"
      ;;
    *://*) return 1 ;;
    *@*:*|*.*:*)
      REMOTE_PROTO="ssh"
      authority="${url%%:*}"
      rest="${url#*:}"
      [[ "$authority" == */* ]] && return 1
      REMOTE_HOST="${authority##*@}"
      ;;
    *) return 1 ;;
  esac
  REMOTE_HOST=$(_lower "$REMOTE_HOST")
  rest="${rest#/}"
  rest="${rest%/}"
  [[ "$rest" == */* ]] || return 1
  REMOTE_OWNER="${rest%%/*}"
  REMOTE_REPO="${rest#*/}"
  REMOTE_REPO="${REMOTE_REPO%.git}"
  [[ -n "$REMOTE_OWNER" ]]
}

# The URL this repository pushes to (pushDefault, then origin, then any remote).
_repo_remote_url() {
  local host="${1:-}" name url preferred
  preferred=$(git config --get remote.pushDefault 2>/dev/null)
  # shellcheck disable=SC2046,SC2086
  for name in $preferred origin $(git remote 2>/dev/null); do
    url=$(git remote get-url --push "$name" 2>/dev/null) || continue
    _parse_remote "$url" || continue
    [[ -z "$host" || "$REMOTE_HOST" == "$host" ]] || continue
    printf '%s' "$url"
    return 0
  done
  return 1
}

# Does the current repository have a remote for <host> <owner/repo>?
_repo_has_remote() {
  local host="$1" wanted name url
  wanted=$(_lower "${2%.git}")
  for name in $(git remote 2>/dev/null); do
    for url in "$(git remote get-url "$name" 2>/dev/null)" \
      "$(git remote get-url --push "$name" 2>/dev/null)"; do
      _parse_remote "$url" || continue
      [[ "$REMOTE_HOST" == "$host" &&
        "$(_lower "$REMOTE_OWNER/$REMOTE_REPO")" == "$wanted" ]] && return 0
    done
  done
  return 1
}

_user_value() { _get_field "$(_find_user "$1")" "$2"; }

_key_has_token() {
  local line; line=$(_find_user "$1")
  [[ -n "$line" ]] || return 1
  [[ -n "$(_field_token_labels "$(_get_field "$line" "$(_field_num "$2")")")" ]]
}

_owner_entries() {
  [[ -f "$GSU_OWNERS_FILE" ]] || return 0
  grep -v '^#' "$GSU_OWNERS_FILE" | grep '|'
}

# Prints "host|owner|key|source" for every known owner, strongest claim first:
# an explicit `gsu owner add`, then a user key with the owner's name, then the
# login a saved token belongs to.
_owner_claims() {
  local key service
  _owner_entries | awk -F'|' '$4 == "map"'
  while IFS= read -r key; do
    [[ "$key" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] || continue
    printf 'github.com|%s|%s|name\n' "$key" "$key"
    for service in gitlab bitbucket; do
      _key_has_token "$key" "$service" &&
        printf '%s|%s|%s|name\n' "$(_service_host "$service")" "$key" "$key"
    done
  done < <(_all_keys)
  _owner_entries | awk -F'|' '$4 == "login"'
}

# One "host|owner|key|source" line per owner, only for users that still exist.
_owner_rules() {
  local keys
  keys=$(_all_keys)
  _owner_claims | GSU_KEYS="$keys" awk -F'|' '
    BEGIN { n = split(ENVIRON["GSU_KEYS"], k, "\n"); for (i = 1; i <= n; i++) known[k[i]] = 1 }
    ($3 in known) && !seen[$1 "|" tolower($2)]++
  '
}

# _owner_key <host> <owner>
_owner_key() {
  [[ -n "${2:-}" ]] || return 1
  _owner_rules | awk -F'|' -v h="$1" -v o="$(_lower "$2")" \
    '$1 == h && tolower($2) == o { print $3; found = 1; exit } END { exit !found }'
}

# The user a URL username names: a user key or a known login.
_username_key() {
  local host="$1" name
  name=$(_lower "$2")
  [[ -n "$name" ]] || return 1
  {
    _all_keys | awk -v n="$name" 'tolower($0) == n'
    _owner_entries | awk -F'|' -v h="$host" -v n="$name" \
      '$1 == h && $4 == "login" && tolower($2) == n { print $3 }'
  } | head -n1
}

# Users whose email is the one given.
_email_keys() {
  _data_lines | awk -F'|' -v e="$(_lower "$1")" 'tolower($3) == e { print $1 }'
}

# The user matching an identity set in this repository itself (not inherited).
_repo_identity_key() {
  local host="$1" owner="$2" email matches preferred
  email=$(git config --local --includes --get user.email 2>/dev/null) || return 1
  matches=$(_email_keys "$email")
  [[ -n "$matches" ]] || return 1
  for preferred in "$(git config --local --get gsu.user 2>/dev/null)" \
    "$(_owner_key "$host" "$owner")"; do
    if [[ -n "$preferred" ]] && printf '%s\n' "$matches" | grep -qxF "$preferred"; then
      printf '%s\n' "$preferred"
      return 0
    fi
  done
  printf '%s\n' "$matches" | head -n1
}

_auto_machine_on() { [[ ! -f "$GSU_CONFIG_DIR/auto.off" ]]; }

_auto_repo_on() {
  [[ "$(git config --type=bool --get gsu.auto 2>/dev/null)" != "false" ]]
}

# _account_candidates <host> <path> <username> <force-repo-identity 0|1>
# Prints user keys in the order their tokens should be tried.
_account_candidates() {
  local host="$1" path="${2#/}" username="$3" force_repo="$4"
  local owner="" url auto=0
  _auto_machine_on && _auto_repo_on && auto=1
  [[ -n "$path" ]] && owner="${path%%/*}"
  if [[ -z "$owner" ]] && url=$(_repo_remote_url "$host"); then
    _parse_remote "$url" && owner="$REMOTE_OWNER"
  fi

  _username_key "$host" "$username"
  if [[ "$auto" -eq 1 || "$force_repo" -eq 1 ]]; then
    # An identity belongs to this repository only; ignore it when the request
    # is for another one (for example a clone run from inside this folder).
    if [[ -z "$path" ]] || _repo_has_remote "$host" "$path"; then
      _repo_identity_key "$host" "$owner"
    fi
  fi
  [[ "$auto" -eq 1 ]] && _owner_key "$host" "$owner"
  printf '%s\n' "$(_get_current)"
}

# First candidate that has a saved token for <service>. Sets PICKED_KEY and
# PICKED_TOKEN; returns 2 when the keyring itself fails.
_pick_account() {
  local service="$1" key line status tried=" "
  shift
  PICKED_KEY="" PICKED_TOKEN=""
  while IFS= read -r key; do
    [[ -n "$key" && "$tried" != *" $key "* ]] || continue
    tried="$tried$key "
    line=$(_find_user "$key")
    [[ -n "$line" ]] || continue
    PICKED_TOKEN=$(_credential_token "$key" "$service" \
      "$(_get_field "$line" "$(_field_num "$service")")") || {
      status=$?
      [[ "$status" -eq 1 ]] && continue
      return "$status"
    }
    [[ -n "$PICKED_TOKEN" ]] || continue
    PICKED_KEY="$key"
    return 0
  done < <(_account_candidates "$@")
  return 1
}
