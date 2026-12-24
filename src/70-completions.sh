cmd_completions() {
  local shell="${1:-zsh}"
  case "$shell" in
    zsh)  _comp_zsh ;;
    bash) _comp_bash ;;
    fish) _comp_fish ;;
    *)    die "Unknown shell '$shell'. Supported: zsh, bash, fish" ;;
  esac
}
