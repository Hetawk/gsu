# gsu — Git Switch User — Fish completion
# Install: gsu completions fish > ~/.config/fish/completions/gsu.fish

function __gsu_users
    gsu _keys 2>/dev/null
end

function __gsu_no_subcommand
    set -l cmds list ls use add remove rm edit show whoami token tokens token-remove migrate-tokens credential auto owner folder scan expiry doctor repo local local-clear export import update version completions help
    not __fish_seen_subcommand_from $cmds
end

# Disable file completions globally for gsu
complete -c gsu -f

# Direct user switch (when no subcommand seen)
complete -c gsu -n "__gsu_no_subcommand" -a "(__gsu_users)" -d "Switch to user"

# Subcommands
complete -c gsu -n "__gsu_no_subcommand" -a "list"         -d "List all users"
complete -c gsu -n "__gsu_no_subcommand" -a "ls"           -d "List all users"
complete -c gsu -n "__gsu_no_subcommand" -a "use"          -d "Switch to a user"
complete -c gsu -n "__gsu_no_subcommand" -a "add"          -d "Add a new user"
complete -c gsu -n "__gsu_no_subcommand" -a "remove"       -d "Remove a user"
complete -c gsu -n "__gsu_no_subcommand" -a "rm"           -d "Remove a user"
complete -c gsu -n "__gsu_no_subcommand" -a "edit"         -d "Edit user name/email"
complete -c gsu -n "__gsu_no_subcommand" -a "show"         -d "Show current/named user"
complete -c gsu -n "__gsu_no_subcommand" -a "whoami"       -d "Show current user"
complete -c gsu -n "__gsu_no_subcommand" -a "token"        -d "Set/update a token"
complete -c gsu -n "__gsu_no_subcommand" -a "tokens"       -d "Manage all tokens"
complete -c gsu -n "__gsu_no_subcommand" -a "token-remove" -d "Remove a token"
complete -c gsu -n "__gsu_no_subcommand" -a "migrate-tokens" -d "Secure existing tokens"
complete -c gsu -n "__fish_seen_subcommand_from migrate-tokens" -a "--legacy"
complete -c gsu -n "__gsu_no_subcommand" -a "credential"   -d "Configure Git credentials"
complete -c gsu -n "__gsu_no_subcommand" -a "auto"         -d "Automatic account switching"
complete -c gsu -n "__gsu_no_subcommand" -a "owner"        -d "Map an owner to a user"
complete -c gsu -n "__gsu_no_subcommand" -a "folder"       -d "Account for a folder"
complete -c gsu -n "__gsu_no_subcommand" -a "scan"         -d "Secret scan before push"
complete -c gsu -n "__gsu_no_subcommand" -a "expiry"       -d "When tokens expire"
complete -c gsu -n "__gsu_no_subcommand" -a "doctor"       -d "Check this repo's account"
complete -c gsu -n "__gsu_no_subcommand" -a "repo"         -d "Create a GitHub repository"
complete -c gsu -n "__gsu_no_subcommand" -a "local"        -d "Per-repo identity"
complete -c gsu -n "__gsu_no_subcommand" -a "local-clear"  -d "Clear per-repo identity"
complete -c gsu -n "__gsu_no_subcommand" -a "export"       -d "Export users (masked)"
complete -c gsu -n "__gsu_no_subcommand" -a "import"       -d "Import users from file"
complete -c gsu -n "__gsu_no_subcommand" -a "update"       -d "Update gsu"
complete -c gsu -n "__gsu_no_subcommand" -a "version"      -d "Show version"
complete -c gsu -n "__gsu_no_subcommand" -a "completions"  -d "Print completion script"
complete -c gsu -n "__gsu_no_subcommand" -a "help"         -d "Show help"

# User argument for subcommands that take a user key
for _gsu_cmd in use show remove rm edit tokens token token-remove local
    complete -c gsu -n "__fish_seen_subcommand_from $_gsu_cmd; and test (count (commandline -opc)) -eq 2" \
        -a "(__gsu_users)"
end

# Service argument for token/token-remove after user key
for _gsu_cmd in token token-remove
    complete -c gsu -n "__fish_seen_subcommand_from $_gsu_cmd; and test (count (commandline -opc)) -eq 3" \
        -a "github gitlab bitbucket azure"
end

complete -c gsu -n "__fish_seen_subcommand_from credential; and test (count (commandline -opc)) -eq 2" \
        -a "install"
complete -c gsu -n "__fish_seen_subcommand_from credential; and test (count (commandline -opc)) -eq 3" \
        -a "github gitlab bitbucket azure"

# Shell argument for completions
complete -c gsu -n "__fish_seen_subcommand_from completions; and test (count (commandline -opc)) -eq 2" \
    -a "bash zsh fish"
complete -c gsu -n "__fish_seen_subcommand_from auto" -a "status on off sync"
complete -c gsu -n "__fish_seen_subcommand_from owner" -a "list add remove"
complete -c gsu -n "__fish_seen_subcommand_from doctor" -a "--fix"
complete -c gsu -n "__fish_seen_subcommand_from repo" -a "create"
complete -c gsu -n "__fish_seen_subcommand_from folder" -a "list add remove"
complete -c gsu -n "__fish_seen_subcommand_from scan" -a "on off"
