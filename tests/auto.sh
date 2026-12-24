#!/usr/bin/env bash
# Automatic account switching, doctor, the other-account warning and repo create.
# Literal $HOME is what gsu writes into the Git config.
# shellcheck disable=SC2016
set -euo pipefail

# shellcheck source=tests/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }
expect() { [[ "$2" == "$3" ]] || fail "$1: expected '$3', got '$2'"; }
contains() { [[ "$2" == *"$3"* ]] || fail "$1: missing '$3' in: $2"; }
lacks() { [[ "$2" != *"$3"* ]] || fail "$1: unexpected '$3' in: $2"; }

# A stand-in for GitHub's API. Tokens are named "<login>-token".
export CURL_LOG="$TMP_DIR/curl.log"
cat > "$TMP_DIR/bin/curl" <<'CURL'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CURL_LOG"
token=$(sed -n 's/^header = "Authorization: Bearer \(.*\)"$/\1/p')
login="${token%-token}"
url="${!#}"
method=GET
while [[ $# -gt 0 ]]; do
  [[ "$1" == "-X" ]] && method="$2"
  [[ "$1" == "-D" ]] && printf 'github-authentication-token-expiration: %s 00:00:00 UTC\r\n' \
    "${FAKE_EXPIRES:-2099-01-01}" > "$2"
  shift
done
case "$token" in *-token) ;; *) printf '{"message":"Bad credentials"}\n401'; exit 0 ;; esac
case "$method ${url#https://api.github.com}" in
  "GET /user") printf '{"login": "%s", "id": 1}\n200' "$login" ;;
  "GET /repos/"*) printf '{"permissions": {"push": true}}\n200' ;;
  "POST "*) printf '{"full_name": "x"}\n201' ;;
  *) printf '{}\n404' ;;
esac
CURL
chmod +x "$TMP_DIR/bin/curl"

GSU="$SCRIPT_DIR/gsu"
gsu_() { bash "$GSU" "$@"; }
new_repo() { git init -q "$TMP_DIR/$1"; git -C "$TMP_DIR/$1" remote add origin "$2"; }
email_in() { (cd "$TMP_DIR/$1" && git config user.email); }
# The password Git would use in repository $1 for URL $2.
token_in() {
  (cd "$TMP_DIR/$1" && printf 'url=%s\n\n' "$2" | GIT_TERMINAL_PROMPT=0 git credential fill 2>/dev/null |
    sed -n 's/^password=//p')
}
global_identity() { echo "$(git config --global user.name) <$(git config --global user.email)>"; }

cat > "$GSU_CONFIG_DIR/users.conf" <<'USERS'
work|Alice Example|alice@example.com||||
acme|Acme Bot|bot@acme.example||||
bob|Bob Example|bob@example.com||||
USERS
chmod 600 "$GSU_CONFIG_DIR/users.conf"

gsu_ token work github personal=AliceGH-token >/dev/null 2>&1
gsu_ token acme github personal=acme-token >/dev/null 2>&1
gsu_ token bob github personal=bob-token >/dev/null 2>&1
gsu_ use bob >/dev/null 2>&1
MACHINE="Bob Example <bob@example.com>"
expect "machine user" "$(global_identity)" "$MACHINE"

new_repo alice https://github.com/AliceGH/app.git
new_repo lower https://github.com/alicegh/app.git
new_repo scp git@github.com:ALICEGH/app.git
new_repo ssh ssh://git@github.com/AliceGH/app.git
new_repo acme https://github.com/acme/site.git
new_repo other https://github.com/stranger/lib.git

# the owner decides, whatever the spelling or URL form; nothing global changes
for repo in alice lower scp ssh; do
  expect "identity in $repo" "$(email_in "$repo")" alice@example.com
done
expect "identity by key name" "$(email_in acme)" bot@acme.example
expect "unknown owner" "$(email_in other)" bob@example.com
expect "machine user unchanged" "$(global_identity)" "$MACHINE"
expect "push token" "$(token_in alice https://github.com/AliceGH/app.git)" AliceGH-token
expect "push token, other casing" "$(token_in lower https://github.com/alicegh/app.git)" AliceGH-token
expect "push token by key name" "$(token_in acme https://github.com/acme/site.git)" acme-token
expect "push token, unknown owner" "$(token_in other https://github.com/stranger/lib.git)" bob-token
expect "clone from elsewhere" "$(token_in other https://github.com/AliceGH/new.git)" AliceGH-token

# a repository's own identity wins, with a warning, and never leaks to others
(cd "$TMP_DIR/alice" && gsu_ local bob >/dev/null)
expect "local identity" "$(email_in alice)" bob@example.com
expect "local identity token" "$(token_in alice https://github.com/AliceGH/app.git)" bob-token
warning=$(cd "$TMP_DIR/alice" && printf 'protocol=https\nhost=github.com\npath=AliceGH/app.git\n\n' |
  gsu_ credential get 2>&1 >/dev/null)
contains "other-account warning" "$warning" "using account 'bob'"
expect "local identity stays local" "$(token_in alice https://github.com/acme/site.git)" acme-token

doctor=$(cd "$TMP_DIR/alice" && gsu_ doctor 2>&1) && fail "doctor must report the mismatch"
contains "doctor mismatch" "$doctor" "'AliceGH' is your account 'work'"
(cd "$TMP_DIR/alice" && gsu_ local-clear >/dev/null)
doctor=$(cd "$TMP_DIR/alice" && gsu_ doctor 2>&1) || fail "doctor on a healthy repo: $doctor"
contains "doctor token" "$doctor" "can push to AliceGH/app"
lacks "doctor output" "$doctor" "AliceGH-token"

# off and on, per repository
(cd "$TMP_DIR/alice" && gsu_ auto off --repo >/dev/null)
expect "repo off identity" "$(email_in alice)" bob@example.com
expect "repo off token" "$(token_in alice https://github.com/AliceGH/app.git)" bob-token
expect "other repos still on" "$(email_in lower)" alice@example.com
gsu_ use acme >/dev/null 2>&1
expect "repo off follows the machine user" "$(email_in alice)" bot@acme.example
gsu_ use bob >/dev/null 2>&1
(cd "$TMP_DIR/alice" && gsu_ auto on --repo >/dev/null)
expect "repo on again" "$(email_in alice)" alice@example.com

# off and on, for the machine
gsu_ auto off >/dev/null
expect "machine off identity" "$(email_in alice)" bob@example.com
expect "machine off token" "$(token_in alice https://github.com/AliceGH/app.git)" bob-token
gsu_ auto on >/dev/null
expect "machine on identity" "$(email_in alice)" alice@example.com

# new users are included; removed users are dropped
new_repo carol https://github.com/carol/x.git
gsu_ add carol "Carol Example" carol@example.com </dev/null >/dev/null 2>&1
expect "new user" "$(email_in carol)" carol@example.com
printf 'y\n' | gsu_ remove carol >/dev/null
expect "removed user" "$(email_in carol)" bob@example.com

# owners added by hand (organisations)
new_repo org https://github.com/BigOrg/tool.git
gsu_ owner add BigOrg work >/dev/null
expect "mapped owner" "$(email_in org)" alice@example.com
expect "mapped owner token" "$(token_in org https://github.com/BigOrg/tool.git)" AliceGH-token
gsu_ owner remove BigOrg >/dev/null
expect "unmapped owner" "$(email_in org)" bob@example.com

# the rules still win when the global file had no [user] section at first
git config --global --remove-section user
gsu_ use bob >/dev/null 2>&1
expect "rules after a new [user] section" "$(email_in alice)" alice@example.com
expect "machine user restored" "$(global_identity)" "$MACHINE"

# repo create: private by default, organisation endpoint, token never in argv
: > "$CURL_LOG"
created=$(gsu_ repo create acme/newthing --user work 2>&1)
contains "create" "$created" "private repository: https://github.com/acme/newthing.git"
log=$(<"$CURL_LOG")
contains "private" "$log" '"private":true'
contains "org endpoint" "$log" "/orgs/acme/repos"
lacks "token in arguments" "$log" "-token"
lacks "token in output" "$created" "-token"
created=$(cd "$TMP_DIR/alice" && gsu_ repo create mine 2>&1)
contains "own account" "$created" "https://github.com/AliceGH/mine.git"

# an installed gsu: absolute helper path, old per-repo helper kept working,
# and setup happens by itself after an upgrade
mkdir -p "$HOME/.local/bin"
cp "$GSU" "$HOME/.local/bin/gsu"
chmod 755 "$HOME/.local/bin/gsu"
printf '#!/usr/bin/env bash\n# old gsu helper\n' > "$HOME/.local/bin/git-credential-gsu-local"
rm -f "$GSU_CONFIG_DIR/auto.stamp"
git config --global --unset-all include.path
expect "before upgrade" "$(email_in alice)" bob@example.com
notice=$(gsu_ list 2>&1)
contains "first run notice" "$notice" "automatic account switching is on"
expect "after upgrade" "$(email_in alice)" alice@example.com
contains "absolute helper" "$(git config --global --get-all credential.https://github.com.helper)" \
  '!"$HOME/.local/bin/gsu" credential'
expect "helper listed once" \
  "$(git config --global --get-all credential.https://github.com.helper | grep -c gsu)" 1
contains "shim upgraded" "$(<"$HOME/.local/bin/git-credential-gsu-local")" "--repo-user"
git -C "$TMP_DIR/alice" config --add credential.https://github.com.helper ''
git -C "$TMP_DIR/alice" config --add credential.https://github.com.helper \
  '!"$HOME/.local/bin/git-credential-gsu-local"'
expect "old per-repo helper" "$(token_in alice https://github.com/AliceGH/app.git)" AliceGH-token

# name and email follow the account, including a username in the URL
expect "name follows" "$(git -C "$TMP_DIR/alice" config user.name)" "Alice Example"
new_repo named https://acme@github.com/AliceGH/app.git
expect "URL username identity" "$(email_in named)" bot@acme.example

# folder rules: only for repositories whose owner is not yours; deepest wins
mkdir -p "$TMP_DIR/projects/inner [x]"
expect "no default folder rules" "$(gsu_ folder list | grep -c ' → acme')" 0
gsu_ folder add "$TMP_DIR/projects" work >/dev/null
gsu_ folder add "$TMP_DIR/projects/inner [x]" acme >/dev/null
# Entered with cd: Git for Windows may not translate a /tmp path holding "[".
new_project() { mkdir -p "$TMP_DIR/$1" && (cd "$TMP_DIR/$1" && git init -q); }
new_project projects/fresh
new_project "projects/inner [x]/deep"
new_project elsewhere
expect "folder identity" "$(email_in projects/fresh)" alice@example.com
if [[ "$(email_in "projects/inner [x]/deep")" != bot@acme.example ]]; then
  (cd "$TMP_DIR/projects/inner [x]/deep" && git rev-parse --absolute-git-dir) >&2
  grep -i gitdir "$GSU_CONFIG_DIR/auto.gitconfig" >&2 || true
fi
expect "deepest folder" "$(email_in "projects/inner [x]/deep")" bot@acme.example
expect "outside the folder" "$(email_in elsewhere)" bob@example.com
new_repo projects/theirs https://github.com/stranger/lib.git
new_repo projects/bobs https://github.com/bob/lib.git
expect "folder token" "$(token_in projects/theirs https://github.com/stranger/lib.git)" AliceGH-token
expect "owner beats folder" "$(email_in projects/bobs)" bob@example.com
expect "owner token beats folder" "$(token_in projects/bobs https://github.com/bob/lib.git)" bob-token
gsu_ folder remove "$TMP_DIR/projects/inner [x]" >/dev/null
gsu_ folder remove "$TMP_DIR/projects" >/dev/null
expect "folder rule removed" "$(email_in projects/fresh)" bob@example.com

# token expiry, as the service reports it
printf 'y\n' | FAKE_EXPIRES=2030-03-10 gsu_ expiry >/dev/null
# Only the warning (stderr) is wanted.
# shellcheck disable=SC2069
ask() { (cd "$TMP_DIR/alice" && printf 'protocol=https\nhost=github.com\n\n' |
  GSU_TODAY="$1" gsu_ credential get 2>&1 >/dev/null); }
contains "expiring soon" "$(ask 2030-03-01)" "expires in 9 day(s)"
contains "expired" "$(ask 2030-04-01)" "expired on 2030-03-10"
expect "not yet" "$(ask 2030-01-01)" ""

# secret scan: added by the credential helper, blocks, keeps an existing hook
git init -q --bare "$TMP_DIR/server.git"
new_repo scan https://github.com/AliceGH/scan.git
git -C "$TMP_DIR/scan" remote add local "$TMP_DIR/server.git"
printf '#!/bin/sh\ncat >> "%s"\n' "$TMP_DIR/previous.log" > "$TMP_DIR/scan/.git/hooks/pre-push"
chmod +x "$TMP_DIR/scan/.git/hooks/pre-push"
token_in scan https://github.com/AliceGH/scan.git >/dev/null
lacks "not during a clone" "$(<"$TMP_DIR/scan/.git/hooks/pre-push")" gsu-pre-push
git -C "$TMP_DIR/scan" commit -q --allow-empty -m start
token_in scan https://github.com/AliceGH/scan.git >/dev/null
contains "hook installed" "$(<"$TMP_DIR/scan/.git/hooks/pre-push")" gsu-pre-push
commit() { (cd "$TMP_DIR/scan" && printf '%s\n' "$2" >> "$1" && git add "$1" && git commit -qm "$1"); }
push() { git -C "$TMP_DIR/scan" push local HEAD:main 2>&1; }
commit clean.txt "nothing to see"
push >/dev/null || fail "clean push was blocked"
contains "previous hook still runs" "$(<"$TMP_DIR/previous.log")" refs/heads/main
# built here so this file holds no secret-shaped text
fake="ghp_$(printf 'a%.0s' {1..36})"
commit app.env "TOKEN=$fake"
out=$(push) && fail "a token was pushed"
contains "says where" "$out" "possible GitHub token in app.env line 1"
lacks "never prints the secret" "$out" "$fake"
(cd "$TMP_DIR/scan" && gsu_ scan >/dev/null 2>&1) && fail "manual scan missed it"
(cd "$TMP_DIR/scan" && gsu_ scan off --repo >/dev/null)
git -C "$TMP_DIR/scan" push --dry-run local HEAD:main >/dev/null 2>&1 || fail "scan off still blocks"
(cd "$TMP_DIR/scan" && gsu_ scan on --repo >/dev/null)
gsu_ scan off >/dev/null
git -C "$TMP_DIR/scan" push --dry-run local HEAD:main >/dev/null 2>&1 || fail "machine off still blocks"
gsu_ scan on >/dev/null
(cd "$TMP_DIR/scan" && git rm -q app.env && git commit -qm remove)
push >/dev/null && fail "a secret left in history was pushed"
(cd "$TMP_DIR/scan" && git reset -q --hard HEAD~2)
word=PRIVATE
commit key.txt "-----BEGIN OPENSSH $word KEY-----"
push >/dev/null && fail "a private key was pushed"
(cd "$TMP_DIR/scan" && git reset -q --hard HEAD~1)
commit sample.txt "TOKEN=$fake # gsu:allow"
commit docs.md "postgres://user:\${PASSWORD}@db.example.com/app"
push >/dev/null || fail "an allowed line or placeholder was blocked"

printf '✓ Automatic switching tests passed\n'
