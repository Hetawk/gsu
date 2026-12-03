#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

export GIT_CONFIG_GLOBAL="$TMP_DIR/gitconfig"
export GIT_CONFIG_NOSYSTEM=1
export GSU_CONFIG_DIR="$TMP_DIR/config"
export FAKE_KEYRING_STORE="$TMP_DIR/keyring.json"
export PYTHONPATH="$TMP_DIR/fake-python${PYTHONPATH:+:$PYTHONPATH}"
export GSU_SOURCE="$SCRIPT_DIR"
PYTHON_BIN="$(command -v python3 || command -v python)"
export GSU_PYTHON="$PYTHON_BIN"
mkdir -p "$GSU_CONFIG_DIR" "$TMP_DIR/bin" "$TMP_DIR/fake-python"

cat > "$TMP_DIR/fake-python/keyring.py" <<'PY'
import json
import os
import platform

if platform.system() == "Darwin":
    backend_module = "keyring.backends.macOS"
elif platform.system() == "Windows":
    backend_module = "keyring.backends.Windows"
else:
    backend_module = "keyring.backends.SecretService"
backend_module = os.environ.get("FAKE_KEYRING_BACKEND", backend_module)


class Backend:
    pass


Backend.__module__ = backend_module


class errors:
    class KeyringError(Exception):
        pass


def get_keyring():
    return Backend()


def _read():
    try:
        with open(os.environ["FAKE_KEYRING_STORE"], encoding="utf-8") as store:
            return json.load(store)
    except FileNotFoundError:
        return {}


def _write(data):
    path = os.environ["FAKE_KEYRING_STORE"]
    temp = path + ".tmp"
    with open(temp, "w", encoding="utf-8") as store:
        json.dump(data, store)
    os.replace(temp, path)


def get_password(service, account):
    return _read().get(json.dumps([service, account]))


def set_password(service, account, password):
    data = _read()
    data[json.dumps([service, account])] = password
    _write(data)


def delete_password(service, account):
    data = _read()
    data.pop(json.dumps([service, account]), None)
    _write(data)
PY

cat > "$TMP_DIR/bin/gh" <<'GH'
#!/usr/bin/env bash
echo "No GitHub CLI account is authenticated." >&2
exit 1
GH
cat > "$TMP_DIR/bin/gsu" <<'GSU'
#!/usr/bin/env bash
exec bash "$GSU_SOURCE/gsu" "$@"
GSU
cat > "$TMP_DIR/fallback-helper" <<'HELPER'
#!/usr/bin/env bash
if [[ "${1:-}" == "get" ]]; then
  printf 'username=fallback-user\npassword=fallback-token\n\n'
fi
HELPER
chmod +x "$TMP_DIR/bin/gh" "$TMP_DIR/bin/gsu" "$TMP_DIR/fallback-helper"
export PATH="$TMP_DIR/bin:$PATH"

if ! HOME="$TMP_DIR" GSU_CONFIG_DIR="$TMP_DIR/version-config" GSU_SOURCE="$SCRIPT_DIR/gsu" \
  bash -c '
    source "$GSU_SOURCE" >/dev/null 2>&1
    _version_is_newer 1.3.2 1.3.3 &&
      _version_is_newer 1.3.2 2.0.0 &&
      ! _version_is_newer 1.3.3 1.3.2 &&
      ! _version_is_newer 1.3.3 1.3.3
  '; then
  echo "GSU update version ordering is incorrect." >&2
  exit 1
fi

cat > "$GSU_CONFIG_DIR/users.conf" <<'USERS'
alice|Alice Example|alice@example.com||||
USERS
chmod 600 "$GSU_CONFIG_DIR/users.conf"
printf 'alice\n' > "$GSU_CONFIG_DIR/current"

git config --global credential.helper "$TMP_DIR/fallback-helper"
git config --global --add credential.https://github.com.helper ""
git config --global --add credential.https://github.com.helper "$TMP_DIR/fallback-helper"
bash "$SCRIPT_DIR/gsu" credential install github >/dev/null

helpers=()
while IFS= read -r helper; do
  helpers+=("$helper")
done < <(git config --get-all credential.https://github.com.helper)
[[ "${#helpers[@]}" -eq 3 ]]
[[ -z "${helpers[0]}" ]]
[[ "${helpers[1]}" == "!gsu credential" ]]
[[ "${helpers[2]}" == *"fallback-helper" ]]

bash "$SCRIPT_DIR/gsu" token alice github work=github-work-token >/dev/null 2>&1
bash "$SCRIPT_DIR/gsu" token alice github personal=github-personal-token >/dev/null 2>&1
bash "$SCRIPT_DIR/gsu" token alice gitlab personal=gitlab-token >/dev/null 2>&1
bash "$SCRIPT_DIR/gsu" token alice azure personal=azure-token >/dev/null 2>&1

if grep -qE 'github-work-token|github-personal-token|gitlab-token|azure-token' "$GSU_CONFIG_DIR/users.conf"; then
  echo "Token values must not be written to users.conf." >&2
  exit 1
fi

github_output="$(printf 'protocol=https\nhost=github.com\n\n' | git credential fill)"
[[ "$github_output" == *"username=x-access-token"* ]]
[[ "$github_output" == *"password=github-personal-token"* ]]
[[ "$github_output" != *"github-work-token"* ]]

printf '%s\n' 'bob|Bob Example|bob@example.com||||' >> "$GSU_CONFIG_DIR/users.conf"
bash "$SCRIPT_DIR/gsu" token bob github personal=bob-token >/dev/null 2>&1
printf 'bob\n' > "$GSU_CONFIG_DIR/current"
bob_output="$(printf 'protocol=https\nhost=github.com\n\n' | bash "$SCRIPT_DIR/gsu" credential get)"
[[ "$bob_output" == *"password=bob-token"* ]]
printf 'y\n' | bash "$SCRIPT_DIR/gsu" remove bob >/dev/null
printf 'bob\n' > "$GSU_CONFIG_DIR/current"
bob_output="$(printf 'protocol=https\nhost=github.com\n\n' | bash "$SCRIPT_DIR/gsu" credential get)"
[[ -z "$bob_output" ]]

printf 'not-configured\n' > "$GSU_CONFIG_DIR/current"
fallback_output="$(printf 'protocol=https\nhost=github.com\n\n' | git credential fill)"
[[ "$fallback_output" == *"password=fallback-token"* ]]

printf 'alice\n' > "$GSU_CONFIG_DIR/current"
use_output="$(bash "$SCRIPT_DIR/gsu" use alice 2>&1)"
[[ "$use_output" == *"keyring token can be used"* ]]
[[ "$(<"$GSU_CONFIG_DIR/current")" == "alice" ]]

gitlab_output="$(printf 'protocol=https\nhost=gitlab.com\n\n' | bash "$SCRIPT_DIR/gsu" credential get)"
[[ "$gitlab_output" == *"username=oauth2"* ]]
[[ "$gitlab_output" == *"password=gitlab-token"* ]]

gitlab_output="$(printf 'protocol=https\nhost=gitlab.com\n\n' | git credential fill)"
[[ "$gitlab_output" == *"username=oauth2"* ]]
[[ "$gitlab_output" == *"password=gitlab-token"* ]]

bash "$SCRIPT_DIR/gsu" token alice gitlab personal=gitlab-updated-token >/dev/null 2>&1
gitlab_output="$(printf 'protocol=https\nhost=gitlab.com\n\n' | git credential fill)"
[[ "$gitlab_output" == *"password=gitlab-updated-token"* ]]

azure_output="$(printf 'protocol=https\nhost=dev.azure.com\n\n' | bash "$SCRIPT_DIR/gsu" credential get)"
[[ "$azure_output" == *"password=azure-token"* ]]

unsupported_output="$(printf 'protocol=https\nhost=example.com\n\n' | bash "$SCRIPT_DIR/gsu" credential get)"
[[ -z "$unsupported_output" ]]

http_output="$(printf 'protocol=http\nhost=github.com\n\n' | bash "$SCRIPT_DIR/gsu" credential get)"
[[ -z "$http_output" ]]

crlf_output="$(printf 'protocol=https\r\nhost=github.com\r\n\r\n' | bash "$SCRIPT_DIR/gsu" credential get)"
[[ "$crlf_output" == *"password=github-personal-token"* ]]

bash "$SCRIPT_DIR/gsu" token-remove alice github work >/dev/null
if grep -q 'work=' "$GSU_CONFIG_DIR/users.conf"; then
  echo "Removed token label should not remain in users.conf." >&2
  exit 1
fi
bash "$SCRIPT_DIR/gsu" token alice gh alias=test-alias-token >/dev/null 2>&1
bash "$SCRIPT_DIR/gsu" token-remove alice gh alias >/dev/null
if grep -q 'alias=' "$GSU_CONFIG_DIR/users.conf"; then
  echo "Service aliases must remove the matching canonical keyring item." >&2
  exit 1
fi

export_output="$(bash "$SCRIPT_DIR/gsu" export)"
[[ "$export_output" != *"github-personal-token"* ]]
[[ "$export_output" != *"gitlab-updated-token"* ]]

if FAKE_KEYRING_BACKEND="keyring.backends.fail" bash "$SCRIPT_DIR/gsu" token alice github rejected=must-not-save >/dev/null 2>&1; then
  echo "GSU must reject unapproved keyring backends." >&2
  exit 1
fi
if grep -q 'rejected=' "$GSU_CONFIG_DIR/users.conf"; then
  echo "Rejected token must not be recorded in profile metadata." >&2
  exit 1
fi

LEGACY_HOME="$TMP_DIR/legacy-home"
LEGACY_CONFIG="$LEGACY_HOME/.config/gsu"
mkdir -p "$LEGACY_HOME/.config"
cat > "$LEGACY_HOME/.config/git-users.conf" <<'LEGACY'
migrated|Migrated User|migrated@example.com|Personal GitHub=legacy-github-token|||
LEGACY
HOME="$LEGACY_HOME" GSU_CONFIG_DIR="$LEGACY_CONFIG" bash "$SCRIPT_DIR/gsu" migrate-tokens --legacy >/dev/null
if grep -q 'legacy-github-token' "$LEGACY_HOME/.config/git-users.conf" "$LEGACY_CONFIG/users.conf"; then
  echo "Migration must remove plaintext secrets from both config files." >&2
  exit 1
fi
printf 'migrated\n' > "$LEGACY_CONFIG/current"
legacy_output="$(HOME="$LEGACY_HOME" GSU_CONFIG_DIR="$LEGACY_CONFIG" bash "$SCRIPT_DIR/gsu" credential get <<'CRED'
protocol=https
host=github.com

CRED
)"
[[ "$legacy_output" == *"password=legacy-github-token"* ]]

MERGE_HOME="$TMP_DIR/merge-home"
MERGE_CONFIG="$MERGE_HOME/.config/gsu"
mkdir -p "$MERGE_HOME/.config" "$MERGE_CONFIG"
cat > "$MERGE_HOME/.config/git-users.conf" <<'LEGACY'
added|Added User|added@example.com|personal=merged-legacy-token|||
LEGACY
printf 'added\n' > "$MERGE_HOME/.config/git-current-user"
printf 'existing|Existing User|existing@example.com||||\n' > "$MERGE_CONFIG/users.conf"
touch "$MERGE_CONFIG/.migrated"
HOME="$MERGE_HOME" GSU_CONFIG_DIR="$MERGE_CONFIG" bash "$SCRIPT_DIR/gsu" migrate-tokens --legacy >/dev/null
grep -q '^added|' "$MERGE_CONFIG/users.conf"
grep -q '^existing|' "$MERGE_CONFIG/users.conf"
[[ "$(<"$MERGE_CONFIG/current")" == "added" ]]
if grep -q 'merged-legacy-token' "$MERGE_HOME/.config/git-users.conf" "$MERGE_CONFIG/users.conf"; then
  echo "Explicit legacy migration must remove token values even after prior migration." >&2
  exit 1
fi
merge_output="$(HOME="$MERGE_HOME" GSU_CONFIG_DIR="$MERGE_CONFIG" bash "$SCRIPT_DIR/gsu" credential get <<'CRED'
protocol=https
host=github.com

CRED
)"
[[ "$merge_output" == *"password=merged-legacy-token"* ]]

MIGRATE_CONFIG="$TMP_DIR/migrate-config"
mkdir -p "$MIGRATE_CONFIG"
cat > "$MIGRATE_CONFIG/users.conf" <<'MIGRATE'
current-migration|Current Migration|current@example.com|current-github-token|||
MIGRATE
printf 'current-migration\n' > "$MIGRATE_CONFIG/current"
GSU_CONFIG_DIR="$MIGRATE_CONFIG" bash "$SCRIPT_DIR/gsu" migrate-tokens >/dev/null
if grep -q 'current-github-token' "$MIGRATE_CONFIG/users.conf"; then
  echo "Current profile migration must remove plaintext token values." >&2
  exit 1
fi
migrated_output="$(GSU_CONFIG_DIR="$MIGRATE_CONFIG" bash "$SCRIPT_DIR/gsu" credential get <<'CRED'
protocol=https
host=github.com

CRED
)"
[[ "$migrated_output" == *"password=current-github-token"* ]]

FAILED_CONFIG="$TMP_DIR/failed-migration"
mkdir -p "$FAILED_CONFIG"
cat > "$FAILED_CONFIG/users.conf" <<'FAILED'
failed-migration|Failed Migration|failed@example.com|personal=must-remain-on-failure|||
FAILED
if FAKE_KEYRING_BACKEND="keyring.backends.fail" GSU_CONFIG_DIR="$FAILED_CONFIG" \
  bash "$SCRIPT_DIR/gsu" migrate-tokens >/dev/null 2>&1; then
  echo "Migration must fail when no supported keyring backend is available." >&2
  exit 1
fi
if ! grep -q 'personal=must-remain-on-failure' "$FAILED_CONFIG/users.conf"; then
  echo "Failed migration must leave the source file unchanged." >&2
  exit 1
fi

cat > "$TMP_DIR/plaintext-import.conf" <<'IMPORT'
imported|Imported User|imported@example.com|personal=should-not-import|||
IMPORT
if bash "$SCRIPT_DIR/gsu" import "$TMP_DIR/plaintext-import.conf" >/dev/null 2>&1; then
  echo "Import must reject plaintext token values." >&2
  exit 1
fi
if grep -q '^imported|' "$GSU_CONFIG_DIR/users.conf"; then
  echo "Rejected plaintext import must not add its profile." >&2
  exit 1
fi

printf '✓ Credential helper tests passed\n'
