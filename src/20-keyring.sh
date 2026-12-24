_keyring_python() {
  local candidate python_bin
  if [[ -n "${GSU_PYTHON:-}" ]]; then
    python_bin=$(command -v "$GSU_PYTHON" 2>/dev/null) || {
      err "GSU_PYTHON does not name an executable: $GSU_PYTHON"
      return 1
    }
    if "$python_bin" -c 'import keyring' >/dev/null 2>&1; then
      printf '%s' "$python_bin"
      return 0
    fi
  else
    for candidate in \
      "$HOME/.local/share/gsu/keyring-venv/bin/python" \
      "$HOME/.local/share/gsu/keyring-venv/Scripts/python.exe" \
      python3 python; do
      python_bin=$(command -v "$candidate" 2>/dev/null) || continue
      if "$python_bin" -c 'import keyring' >/dev/null 2>&1; then
        printf '%s' "$python_bin"
        return 0
      fi
    done
  fi

  err "Secure token storage requires Python 3 and the 'keyring' package."
  case "$(uname -s 2>/dev/null)" in
    MINGW*|MSYS*|CYGWIN*)
      info "Install it with: py -3 -m pip install --user 'keyring>=25,<27'"
      ;;
    *)
      info "Install it with: python3 -m pip install --user 'keyring>=25,<27'"
      ;;
  esac
  return 1
}

_keyring_call() {
  local operation="$1" key="${2:-}" service="${3:-}" label="${4:-}" secret="${5:-}"
  local python_bin
  python_bin=$(_keyring_python) || return 1

  printf '%s' "$secret" | "$python_bin" -c '
import json
import platform
import sys

try:
    import keyring
except ImportError:
    print("GSU requires the Python keyring package.", file=sys.stderr)
    sys.exit(1)

backend = keyring.get_keyring()
backend_module = type(backend).__module__
system = platform.system()
secure_backend = (
    (system == "Darwin" and backend_module == "keyring.backends.macOS")
    or (system == "Windows" and backend_module == "keyring.backends.Windows")
    or (
        system == "Linux"
        and backend_module in (
            "keyring.backends.SecretService",
            "keyring.backends.kwallet",
        )
    )
)
if not secure_backend:
    print(
        "GSU refused the configured keyring backend {!r}; use macOS Keychain, "
        "Windows Credential Locker, or a Linux Secret Service/KWallet backend."
        .format(backend_module),
        file=sys.stderr,
    )
    sys.exit(2)

operation, profile, service, label, keyring_service = sys.argv[1:6]
account = json.dumps([profile, service, label], separators=(",", ":"))
try:
    if operation == "check":
        print(backend_module)
    elif operation == "get":
        value = keyring.get_password(keyring_service, account)
        if value is not None:
            sys.stdout.write(value)
    elif operation == "set":
        value = sys.stdin.buffer.read().decode("utf-8")
        if not value:
            print("GSU refused to save an empty token.", file=sys.stderr)
            sys.exit(1)
        keyring.set_password(keyring_service, account, value)
        if keyring.get_password(keyring_service, account) != value:
            print("GSU could not verify the saved token.", file=sys.stderr)
            sys.exit(1)
    elif operation == "delete":
        if keyring.get_password(keyring_service, account) is not None:
            keyring.delete_password(keyring_service, account)
    else:
        print("GSU received an unsupported keyring operation.", file=sys.stderr)
        sys.exit(2)
except keyring.errors.KeyringError as error:
    print("GSU secure keyring operation failed: {}".format(error), file=sys.stderr)
    sys.exit(1)
' "$operation" "$key" "$service" "$label" "$GSU_KEYRING_SERVICE"
}

_field_has_plaintext() {
  local entry token
  while IFS= read -r entry; do
    if [[ "$entry" == *=* ]]; then
      token="${entry#*=}"
    else
      token="$entry"
    fi
    [[ -n "$token" && "$token" != "****" ]] && return 0
  done < <(printf '%s\n' "$1" | tr ',' '\n')
  return 1
}

_valid_token_label() {
  local label="$1"
  [[ -n "$label" && "$label" != *","* && "$label" != *"|"* &&
    "$label" != *"="* && ! "$label" =~ [[:cntrl:]] ]]
}

_field_token_labels() {
  local entry label
  while IFS= read -r entry; do
    [[ "$entry" == *=* ]] || continue
    label="${entry%%=*}"
    _valid_token_label "$label" || continue
    printf '%s\n' "$label"
  done < <(printf '%s\n' "$1" | tr ',' '\n')
}

_file_has_plaintext_tokens() {
  local file="$1" line field
  local field_num
  [[ -f "$file" ]] || return 1
  while IFS= read -r line; do
    [[ "$line" =~ ^# || -z "${line//[[:space:]]/}" ]] && continue
    for field_num in 4 5 6 7; do
      field=$(_get_field "$line" "$field_num")
      _field_has_plaintext "$field" && return 0
    done
  done < "$file"
  return 1
}

_sanitize_token_file_to() {
  local source="$1" destination="$2"
  awk -F'|' -v OFS='|' '
    /^#/ || /^[[:space:]]*$/ { print; next }
    {
      for (field = 4; field <= 7; field++) {
        count = split($field, entries, ",")
        labels = ""
        for (i = 1; i <= count; i++) {
          if (entries[i] !~ /=/) {
            if (entries[i] != "" && entries[i] != "****") {
              labels = labels (labels == "" ? "" : ",") "personal="
            }
            continue
          }
          label = substr(entries[i], 1, index(entries[i], "=") - 1)
          if (label != "" && label !~ /[,|=]/ && label !~ /[[:cntrl:]]/) {
            labels = labels (labels == "" ? "" : ",") label "="
          }
        }
        $field = labels
      }
      print
    }
  ' "$source" > "$destination"
}

_secure_token_file() {
  local file="$1" line key field entry label token service field_num
  local i
  local services=("github" "gitlab" "bitbucket" "azure")

  while IFS= read -r line; do
    [[ "$line" =~ ^# || -z "${line//[[:space:]]/}" ]] && continue
    key=$(_get_field "$line" 1)
    for i in "${!services[@]}"; do
      field_num=$((i + 4))
      field=$(_get_field "$line" "$field_num")
      service="${services[$i]}"
      while IFS= read -r entry; do
        if [[ "$entry" == *=* ]]; then
          label="${entry%%=*}"
          token="${entry#*=}"
        else
          label="personal"
          token="$entry"
        fi
        [[ -n "$token" && "$token" != "****" ]] || continue
        _valid_token_label "$label" ||
          { err "Invalid token label for '$key'/$service; source file was not changed."; return 1; }
        if ! _keyring_call set "$key" "$service" "$label" "$token"; then
          err "Could not secure every token; the source file was left unchanged."
          return 1
        fi
      done < <(printf '%s\n' "$field" | tr ',' '\n')
    done
  done < "$file"

  local tmp
  tmp=$(mktemp "$(dirname "$file")/.gsu-tokens.XXXXXX") || return 1
  chmod 600 "$tmp" || { rm -f "$tmp"; return 1; }
  if ! _sanitize_token_file_to "$file" "$tmp"; then
    rm -f "$tmp"
    return 1
  fi
  if ! mv "$tmp" "$file"; then
    rm -f "$tmp"
    return 1
  fi
}

_delete_user_keyring_tokens() {
  local key="$1" line="$2" field entry label service i field_num
  local services=("github" "gitlab" "bitbucket" "azure")

  for i in "${!services[@]}"; do
    service="${services[$i]}"
    field_num=$((i + 4))
    field=$(_get_field "$line" "$field_num")
    if _field_has_plaintext "$field"; then
      err "Plaintext tokens found for '$key'/$service. Run 'gsu migrate-tokens' first."
      return 1
    fi
    while IFS= read -r entry; do
      [[ "$entry" == *=* ]] || continue
      label="${entry%%=*}"
      _valid_token_label "$label" || continue
      _keyring_call delete "$key" "$service" "$label" || return 1
    done < <(printf '%s\n' "$field" | tr ',' '\n')
  done
}

_service_name() {
  case "$1" in
    github|gh)    echo "github" ;;
    gitlab|gl)    echo "gitlab" ;;
    bitbucket|bb) echo "bitbucket" ;;
    azure|az)     echo "azure" ;;
    *)            die "Unknown service '$1'. Use: github, gitlab, bitbucket, azure" ;;
  esac
}

_field_num() {
  local service; service=$(_service_name "$1")
  case "$service" in
    github)    echo 4 ;;
    gitlab)    echo 5 ;;
    bitbucket) echo 6 ;;
    azure)     echo 7 ;;
  esac
}

_service_host() {
  local service; service=$(_service_name "$1")
  case "$service" in
    github)    echo "github.com" ;;
    gitlab)    echo "gitlab.com" ;;
    bitbucket) echo "bitbucket.org" ;;
    azure)     echo "dev.azure.com" ;;
  esac
}

