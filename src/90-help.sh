# ── Help ──────────────────────────────────────────────────────────────────────

cmd_help() {
  echo
  echo -e "${BOLD}gsu${NC} — Git Switch User  ${DIM}v${GSU_VERSION}${NC}"
  echo -e "${DIM}Manage and switch between multiple Git identities${NC}"
  echo
  echo -e "${BOLD}USAGE${NC}"
  echo "  gsu [command] [args...]"
  echo "  gsu <key>                         Switch to a user directly (shorthand)"
  echo
  echo -e "${BOLD}IDENTITY COMMANDS${NC}"
  echo "  gsu                               Show current Git identity"
  echo "  gsu list | ls                     List all configured users"
  echo "  gsu use   <key>                   Switch to user (clears cached creds)"
  echo "  gsu show  [key]                   Show current user or details for <key>"
  echo
  echo -e "${BOLD}USER MANAGEMENT${NC}"
  echo "  gsu add   [key] [name] [email]    Add a user (interactive if args omitted)"
  echo "  gsu edit  <key>                   Edit a user's name/email"
  echo "  gsu rm | remove  <key>            Remove a user"
  echo
  echo -e "${BOLD}TOKEN MANAGEMENT${NC}"
  echo "  gsu token         <key> <service> [token]  Set/update a token"
  echo "  gsu tokens        <key>                    View & manage all tokens"
  echo "  gsu token-remove  <key> <service> [label]  Remove a specific token"
  echo "  gsu migrate-tokens [--legacy]              Move plaintext tokens to the OS keyring"
  echo "  Services: github, gitlab, bitbucket, azure"
  echo "  gsu credential install [service]           Enable saved tokens for Git operations"
  echo
  echo -e "${BOLD}PER-REPO IDENTITY${NC}"
  echo "  gsu local        [key]            Set local identity for current repo"
  echo "  gsu local-clear                   Remove local identity override"
  echo
  echo -e "${BOLD}AUTOMATIC ACCOUNT SWITCHING${NC} ${DIM}(on by default)${NC}"
  echo "  gsu auto                          Show state and which owner uses which user"
  echo "  gsu auto off | on [--repo]        Turn off/on for this machine or this repo"
  echo "  gsu auto sync [--lookup]          Rebuild the rules (--lookup asks GitHub logins)"
  echo "  gsu owner add <owner> <key>       Use <key> for an organisation or other owner"
  echo "  gsu owner remove <owner>          Forget that"
  echo "  gsu folder add <folder> <key>     User for repos there with no known owner"
  echo "  gsu folder [list|remove <folder>] Show or delete folder rules"
  echo "  gsu doctor [--fix]                Check which account this repo commits/pushes as"
  echo "  gsu repo create <[owner/]name>    Create a private GitHub repository"
  echo "      [--public] [--user <key>] [--add-remote]"
  echo
  echo -e "${BOLD}SAFETY${NC}"
  echo "  gsu scan                          Look for secrets in unpushed commits"
  echo "  gsu scan off | on [--repo]        Turn the pre-push scan off/on (on by default)"
  echo "  gsu expiry                        When your tokens expire"
  echo
  echo -e "${BOLD}IMPORT / EXPORT${NC}"
  echo "  gsu export  [file]                Export users (tokens masked)"
  echo "  gsu import  <file>                Import users from a .conf file"
  echo "  Note: imports never transfer token secrets; re-enter tokens with 'gsu token'."
  echo
  echo -e "${BOLD}MAINTENANCE${NC}"
  echo "  gsu update                        Update gsu to latest version"
  echo "  gsu version | -v | --version      Show version"
  echo "  gsu completions [bash|zsh|fish]   Print shell completion script"
  echo
  echo -e "${BOLD}EXAMPLES${NC}"
  echo "  gsu hetawk                        Switch to 'hetawk' profile"
  echo "  gsu add work 'Jane Doe' jane@work.com"
  echo "  gsu token hetawk github           Interactively set GitHub token"
  echo "  gsu local work                    Use 'work' identity in this repo only"
  echo "  gsu export ~/gsu-backup.conf      Backup users (tokens masked)"
  echo
  echo -e "${DIM}Config dir: $GSU_CONFIG_DIR${NC}"
  echo -e "${DIM}GitHub:     https://github.com/$GSU_REPO${NC}"
  echo
}

