# shellcheck shell=bash
# Shared sandbox for the tests: temporary HOME and Git config, a fake keyring
# and fake `gh`, so nothing on the real machine is read or changed.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
TMP_DIR="$(cd "$TMP_DIR" && pwd -P)"
trap 'rm -rf "$TMP_DIR"' EXIT

export HOME="$TMP_DIR"
unset XDG_CONFIG_HOME GSU_INSTALL_DIR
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
chmod +x "$TMP_DIR/bin/gh" "$TMP_DIR/bin/gsu"
export PATH="$TMP_DIR/bin:$PATH"
cd "$TMP_DIR" || exit 1
