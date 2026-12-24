
# ── Secret scan before push ───────────────────────────────────────────────────
# A pre-push hook placed in each repository gsu serves. The credential helper
# runs before Git calls pre-push, so even a first push over HTTPS is covered.
# An existing pre-push hook is kept and still runs.

# "kind=extended regular expression"; a kind never contains "=".
_secret_patterns() {
  cat <<'PATTERNS'
private key=-----BEGIN [A-Z ]*PRIVATE KEY( BLOCK)?-----
GitHub token=(gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{60,})
GitLab token=glpat-[A-Za-z0-9_-]{20,}
AWS access key=(^|[^A-Z0-9])(AKIA|ASIA)[0-9A-Z]{16}($|[^A-Z0-9])
Google API key=AIza[0-9A-Za-z_-]{35}
Slack token=xox[abprs]-[0-9]{6,}-[0-9A-Za-z-]{10,}
Stripe live key=[rs]k_live_[0-9A-Za-z]{20,}
Anthropic key=sk-ant-[A-Za-z0-9_-]{40,}
OpenAI key=(^|[^A-Za-z0-9_-])sk-(proj-)?[A-Za-z0-9_-]{40,}
npm token=npm_[A-Za-z0-9]{36}
password in a URL=(postgres|postgresql|mysql|mongodb(\+srv)?|redis|rediss|amqp|amqps|ftp|https?)://[^/:@[:space:]"']+:[^/@[:space:]"'$<>{}*]{8,}@[A-Za-z0-9-]+\.[A-Za-z0-9.-]+
PATTERNS
}

_scan_on() {
  [[ ! -f "$GSU_CONFIG_DIR/scan.off" ]] &&
    [[ "$(git config --type=bool --get gsu.scan 2>/dev/null)" != "false" ]]
}

# Reads `git log -p` and prints "commit<TAB>file<TAB>line<TAB>added text".
_added_lines() {
  awk '
    /^gsu-commit / { commit = $2; hunk = 0; next }
    /^diff --git / { hunk = 0; next }
    !hunk && /^\+\+\+ / { file = substr($0, 5); sub(/^b\//, "", file); next }
    /^@@ / { split($3, at, ","); line = substr(at[1], 2) + 0; hunk = 1; next }
    hunk && /^\+/ { print commit "\t" file "\t" line "\t" substr($0, 2); line++ }
  '
}

# Paths listed (as shell globs) in .gsu-scan-ignore are not reported.
_scan_ignored() {
  local file="$1" top glob
  top=$(git rev-parse --show-toplevel 2>/dev/null) || return 1
  [[ -f "$top/.gsu-scan-ignore" ]] || return 1
  while IFS= read -r glob; do
    [[ -z "$glob" || "$glob" == \#* ]] && continue
    # shellcheck disable=SC2053
    [[ "$file" == $glob ]] && return 0
  done < "$top/.gsu-scan-ignore"
  return 1
}

# _scan_commits <git log revision arguments...>  — returns 1 when it finds something.
# Never prints the secret itself, only where it is.
_scan_commits() {
  local patterns all commit file line text entry found=0 merges=""
  patterns=$(_secret_patterns)
  all=$(printf '%s\n' "$patterns" | sed 's/^[^=]*=//' | paste -sd'|' -)
  git log --diff-merges=remerge -n 0 HEAD >/dev/null 2>&1 && merges="--diff-merges=remerge"
  while IFS=$'\t' read -r commit file line text; do
    [[ "$text" == *gsu:allow* ]] && continue
    _scan_ignored "$file" && continue
    while IFS= read -r entry; do
      if printf '%s\n' "$text" | grep -Eq -- "${entry#*=}"; then
        warn "possible ${entry%%=*} in $file line $line (commit $commit)" >&2
        found=1
        break
      fi
    done <<< "$patterns"
  done < <(git -c core.quotepath=false log -p -U0 --no-color --no-ext-diff --no-textconv \
    --src-prefix=a/ --dst-prefix=b/ --format='gsu-commit %h' $merges "$@" -- 2>/dev/null |
    _added_lines | LC_ALL=C grep -aE -- "$all")
  return "$found"
}

# What Git's pre-push hook gives us: remote name, then one line per ref.
_scan_pre_push() {
  local remote="${1:-}" local_sha remote_sha status=0 range
  _scan_on || return 0
  [[ "${GSU_SKIP_SCAN:-}" == "1" ]] && return 0
  git remote get-url "$remote" >/dev/null 2>&1 || remote=""
  while read -r _ local_sha _ remote_sha; do
    [[ -n "$local_sha" && ! "$local_sha" =~ ^0+$ ]] || continue
    if [[ ! "$remote_sha" =~ ^0+$ ]] && git cat-file -e "$remote_sha^{commit}" 2>/dev/null; then
      range=("$remote_sha..$local_sha")
    else
      range=("$local_sha" --not "--remotes${remote:+=$remote}")
    fi
    _scan_commits "${range[@]}" || status=1
  done
  if [[ "$status" -ne 0 ]]; then
    err "gsu stopped the push: it looks like it contains a secret."
    echo "  Remove it from those commits and change the secret if it was real." >&2
    echo "  False alarm: add 'gsu:allow' to the line, or run GSU_SKIP_SCAN=1 git push" >&2
    echo "  Turn the scan off: gsu scan off [--repo]" >&2
  fi
  return "$status"
}

_hook_path() {
  local common
  common=$(git rev-parse --git-common-dir 2>/dev/null) || return 1
  printf '%s/hooks/pre-push' "$common"
}

# Put the hook in the current repository. Returns 1 when it cannot be there.
_scan_install_hook() {
  local hook
  _scan_on || return 0
  hook=$(_hook_path) || return 1
  # Not during a clone: tools such as Git LFS add their own hook at checkout.
  git rev-parse --verify -q HEAD >/dev/null 2>&1 || return 1
  # Another hooks folder (husky, a shared one) is that tool's to manage.
  [[ -z "$(git config --get core.hooksPath 2>/dev/null)" ]] || return 1
  grep -q 'gsu-pre-push' "$hook" 2>/dev/null && return 0
  mkdir -p "${hook%/*}" 2>/dev/null || return 1
  if [[ -e "$hook" ]]; then
    [[ -e "$hook.before-gsu" ]] && return 1
    mv "$hook" "$hook.before-gsu" || return 1
  fi
  cat > "$hook" <<'HOOK'
#!/bin/sh
# gsu-pre-push: scans for secrets before a push (turn off: gsu scan off).
input=$(cat)
gsu="${GSU_INSTALL_DIR:-$HOME/.local/bin}/gsu"
[ -x "$gsu" ] || gsu=$(command -v gsu)
if [ -n "$gsu" ] && [ -n "$input" ]; then
  printf '%s\n' "$input" | "$gsu" scan --pre-push "$@" || exit 1
fi
previous="$0.before-gsu"
if [ ! -x "$previous" ]; then
  # Git LFS cannot add its own hook beside this one, so upload its files here.
  if [ -d "$(git rev-parse --git-common-dir)/lfs" ] && command -v git-lfs >/dev/null; then
    previous=lfs_pre_push
    lfs_pre_push() { git lfs pre-push "$@"; }
  else
    exit 0
  fi
fi
if [ -n "$input" ]; then
  printf '%s\n' "$input" | "$previous" "$@"
else
  "$previous" "$@" </dev/null
fi
HOOK
  chmod 755 "$hook"
}

_hook_present() { grep -q 'gsu-pre-push' "$(_hook_path)" 2>/dev/null; }

cmd_scan() {
  local action="${1:-run}" scope="${2:-}"
  if [[ "$action" == "--pre-push" ]]; then
    shift
    _scan_pre_push "$@"
    return
  fi
  [[ -z "$scope" || "$scope" == "--repo" ]] || die "Usage: gsu scan [on|off] [--repo]"
  if [[ "$action" == "run" || "$scope" == "--repo" ]]; then
    git rev-parse --git-dir >/dev/null 2>&1 || die "Not in a git repository."
  fi
  case "$action" in
    run)
      info "Scanning commits that are not on a remote yet..."
      _scan_commits HEAD --not --remotes || die "Found something that looks like a secret."
      ok "No secrets found."
      ;;
    off)
      if [[ "$scope" == "--repo" ]]; then
        git config --local gsu.scan false
        ok "Secret scan is off for this repository."
      else
        : > "$GSU_CONFIG_DIR/scan.off"
        ok "Secret scan is off for this machine."
      fi
      ;;
    on)
      if [[ "$scope" == "--repo" ]]; then
        git config --local --unset gsu.scan 2>/dev/null || true
      else
        rm -f "$GSU_CONFIG_DIR/scan.off"
      fi
      if ! _scan_on; then
        warn "Still off (gsu scan on, and gsu scan on --repo)."
      elif git rev-parse --git-dir >/dev/null 2>&1 && ! _scan_install_hook; then
        warn "This repository uses its own hooks folder. Add to its pre-push hook:"
        echo '  gsu scan --pre-push "$@"'
      else
        ok "Secret scan is on."
      fi
      ;;
    *) die "Usage: gsu scan [on|off] [--repo]" ;;
  esac
}
