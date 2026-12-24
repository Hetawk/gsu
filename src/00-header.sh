#!/usr/bin/env bash
# Single quotes around awk programs and literal ~ / $HOME are deliberate.
# shellcheck disable=SC2015,SC2016,SC2088
# ==============================================================================
#  gsu — Git Switch User  v1.4.1
#  Manage and switch between multiple Git identities
#  https://github.com/Hetawk/gsu
#
#  Generated from src/ by scripts/build.sh — edit the sources, not this file.
#
#  Usage:  gsu [command] [args...]
#  Run:    gsu help
# ==============================================================================

GSU_VERSION="1.4.1"
GSU_REPO="Hetawk/gsu"
GSU_CONFIG_DIR="${GSU_CONFIG_DIR:-$HOME/.config/gsu}"
GSU_USERS_FILE="$GSU_CONFIG_DIR/users.conf"
GSU_CURRENT_FILE="$GSU_CONFIG_DIR/current"
GSU_INSTALL_DIR="${GSU_INSTALL_DIR:-$HOME/.local/bin}"
GSU_KEYRING_SERVICE="gsu.tokens.v1"

# ── Colors ────────────────────────────────────────────────────────────────────
if [[ -t 1 ]] && [[ "${NO_COLOR:-}" != "1" ]]; then
  RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
  BLUE='\033[0;34m'; CYAN='\033[0;36m'; BOLD='\033[1m'; DIM='\033[2m'
  NC='\033[0m'
else
  RED=''; GREEN=''; YELLOW=''; BLUE=''; CYAN=''; BOLD=''; DIM=''; NC=''
fi

# ── Output helpers ────────────────────────────────────────────────────────────
ok()   { echo -e "${GREEN}✓${NC} $*"; }
err()  { echo -e "${RED}✗${NC} $*" >&2; }
warn() { echo -e "${YELLOW}!${NC} $*"; }
info() { echo -e "${BLUE}→${NC} $*"; }
hdr()  { echo -e "${BOLD}$*${NC}"; }
die()  { err "$*"; exit 1; }
