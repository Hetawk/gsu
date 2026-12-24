# ── Self-update ───────────────────────────────────────────────────────────────

_version_is_newer() {
  local current_major current_minor current_patch
  local new_major new_minor new_patch
  local component
  IFS=. read -r current_major current_minor current_patch <<< "$1"
  IFS=. read -r new_major new_minor new_patch <<< "$2"

  for component in "$current_major" "$current_minor" "$current_patch" \
    "$new_major" "$new_minor" "$new_patch"; do
    [[ "$component" =~ ^[0-9]+$ ]] || return 2
  done

  current_major=$((10#$current_major))
  current_minor=$((10#$current_minor))
  current_patch=$((10#$current_patch))
  new_major=$((10#$new_major))
  new_minor=$((10#$new_minor))
  new_patch=$((10#$new_patch))

  (( new_major > current_major )) && return 0
  (( new_major < current_major )) && return 1
  (( new_minor > current_minor )) && return 0
  (( new_minor < current_minor )) && return 1
  (( new_patch > current_patch ))
}

cmd_update() {
  local api_url
  api_url="https://api.github.com/repos/${GSU_REPO}/commits/main?gsu-update=$(date +%s)-$$"
  local self; self=$(command -v gsu 2>/dev/null)
  [[ -z "$self" ]] && die "Cannot locate the gsu binary. Set GSU_INSTALL_DIR or update PATH."
  local installed_version
  installed_version=$(grep '^GSU_VERSION=' "$self" 2>/dev/null | head -n1 | tr -d '"')
  [[ -z "$installed_version" ]] && die "The installed gsu binary has no valid version."
  installed_version="${installed_version#*=}"

  info "Checking for updates..."

  local fetcher=""
  command -v curl &>/dev/null && fetcher="curl"
  command -v wget &>/dev/null && [[ -z "$fetcher" ]] && fetcher="wget"
  [[ -z "$fetcher" ]] && die "curl or wget is required for updates."

  local tmpmeta tmpbin
  tmpmeta=$(mktemp) || die "Could not create a temporary API response file."
  tmpbin=$(mktemp) || {
    rm -f "$tmpmeta"
    die "Could not create a temporary update file."
  }
  if [[ "$fetcher" == "curl" ]]; then
    curl -fsSL "$api_url" -o "$tmpmeta" || {
      rm -f "$tmpmeta" "$tmpbin"
      die "Could not resolve the current GSU release from GitHub."
    }
  else
    wget -qO "$tmpmeta" "$api_url" || {
      rm -f "$tmpmeta" "$tmpbin"
      die "Could not resolve the current GSU release from GitHub."
    }
  fi

  local latest_commit
  latest_commit=$(grep -m1 '"sha":' "$tmpmeta" |
    sed -E 's/.*"sha":[[:space:]]*"([0-9a-f]{40})".*/\1/')
  rm -f "$tmpmeta"
  if [[ ! "$latest_commit" =~ ^[0-9a-f]{40}$ ]]; then
    rm -f "$tmpbin"
    die "GitHub returned an invalid GSU commit reference."
  fi

  local url
  url="https://raw.githubusercontent.com/${GSU_REPO}/${latest_commit}/gsu"
  if [[ "$fetcher" == "curl" ]]; then
    curl -fsSL "$url" -o "$tmpbin" || {
      rm -f "$tmpbin"
      die "Download failed."
    }
  else
    wget -qO "$tmpbin" "$url" || {
      rm -f "$tmpbin"
      die "Download failed."
    }
  fi

  local new_version
  new_version=$(grep '^GSU_VERSION=' "$tmpbin" | head -n1 | tr -d '"' | cut -d'=' -f2)
  if [[ -z "$new_version" ]]; then
    rm -f "$tmpbin"
    die "Downloaded file has no valid GSU version."
  fi

  if [[ "$new_version" == "$installed_version" ]]; then
    rm -f "$tmpbin"
    ok "Already up to date (v$installed_version)"
    return 0
  fi
  _version_is_newer "$installed_version" "$new_version"
  local version_status=$?
  if [[ "$version_status" -eq 2 ]]; then
    rm -f "$tmpbin"
    die "GitHub returned an invalid GSU version: $new_version"
  fi
  if [[ "$version_status" -ne 0 ]]; then
    rm -f "$tmpbin"
    die "Refusing to replace v$installed_version with older v$new_version."
  fi

  info "Updating gsu v$installed_version → v$new_version..."

  chmod 755 "$tmpbin" || { rm -f "$tmpbin"; die "Could not make the update executable."; }
  mv "$tmpbin" "$self" || { rm -f "$tmpbin"; die "Could not replace the installed gsu binary."; }

  ok "Updated to v$new_version"
  "$self" auto sync --lookup || warn "Run 'gsu auto sync' to finish setting up."
  echo
}

