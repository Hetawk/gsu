# gsu — Git Switch User

> Switch between multiple Git identities instantly.  
> Works on macOS, Linux, and any system with Bash 3.2+.

---

## Features

- **One command to switch**: `gsu hetawk` — switch identity and use its saved Git tokens
- **Secure token storage**: secrets use macOS Keychain, Windows Credential Locker,
  or Linux Secret Service/KWallet; GSU never falls back to plaintext storage
- **Multi-service tokens**: GitHub, GitLab, Bitbucket, Azure DevOps
- **Per-repo identity**: `gsu local work` overrides global config for one repo
- **Tab completion**: Zsh, Bash, and Fish supported
- **Self-updating**: `gsu update` pulls the latest version from GitHub
- **Safe migration**: imports legacy profiles without copying plaintext secrets
- **Portable**: profile switching needs only Bash and Git; token operations also
  require Python 3, `keyring`, and a supported OS credential store

---

## Install

### Platform support

- macOS: supported (zsh/bash)
- Linux: supported (bash/zsh/fish)
- Windows: supported via WSL or Git Bash

`gsu` is a Bash CLI, so the recommended universal installer is the raw `install.sh` script.

Package managers (Homebrew/Scoop/winget) are planned. Until then, use curl/wget or `make install`.

### One-line (recommended)

```bash
curl -fsSL https://github.com/Hetawk/gsu/raw/refs/heads/main/install.sh | bash
```

Or with `wget`:

```bash
wget -qO- https://github.com/Hetawk/gsu/raw/refs/heads/main/install.sh | bash
```

Windows (PowerShell + Git Bash):

```powershell
bash -lc "curl -fsSL https://github.com/Hetawk/gsu/raw/refs/heads/main/install.sh | bash"
```

Windows (WSL):

```bash
curl -fsSL https://github.com/Hetawk/gsu/raw/refs/heads/main/install.sh | bash
```

After install, reload your shell:

```bash
source ~/.zshrc    # zsh
source ~/.bashrc   # bash
```

### Manual install

```bash
# Download the binary
curl -fsSL https://github.com/Hetawk/gsu/raw/refs/heads/main/gsu \
  -o ~/.local/bin/gsu
chmod +x ~/.local/bin/gsu

# Make sure ~/.local/bin is in your PATH
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc
```

### From source (git clone)

```bash
git clone https://github.com/Hetawk/gsu.git
cd gsu
make install               # installs to ~/.local/bin
make completions           # installs shell completions
```

---

## Quick Start

```bash
gsu list                   # see all configured users
gsu hetawk                 # switch to the 'hetawk' identity
gsu add                    # interactively add a new user
gsu help                   # full command reference
```

---

## Usage

### Switch identities

```bash
gsu hetawk                 # switch by key (shorthand)
gsu use hetawk             # same — explicit form
```

Switching:

1. Sets `git config --global user.name` and `user.email`
2. Configures GSU as the first credential helper for services with saved tokens,
   retaining existing helpers as fallbacks
3. Clears cached credentials (GitHub, GitLab, Bitbucket, Azure)
4. Switches the authenticated GitHub CLI account with
   `gh auth switch --hostname github.com --user <github-login>`

The profile key is matched case-insensitively against authenticated GitHub
logins, so a profile such as `hetawk` can select the GitHub login `Hetawk`.
Each GitHub account must already be authenticated with `gh auth login`. If the
GitHub CLI is unavailable or the account is not authenticated, `gsu` still
changes the Git identity but reports that the CLI account was not switched.

### User management

```bash
gsu list                             # list all users
gsu show [key]                       # show current user, or details for <key>
gsu add                              # interactive add
gsu add ekd "Enoch Dongbo" me@email.com  # non-interactive add
gsu edit hetawk                      # change name or email
gsu remove hetawk                    # remove a user
```

### Token management

Tokens are stored in the operating system's credential store and used by Git
for HTTPS operations when their GSU profile is active. `users.conf` contains
profile metadata and token labels only. Saving a token configures GSU as the
first Git credential helper for that service; existing credential helpers remain as fallbacks.
Switching to a profile also configures helpers for any tokens already saved
there. To configure all supported service hosts manually, run
`gsu credential install`; add a service argument to configure just one host.

Install the `keyring` dependency in GSU's standard virtual environment. GSU
automatically checks this path before the system Python interpreters:

```bash
# macOS/Linux/WSL
python3 -m venv "$HOME/.local/share/gsu/keyring-venv"
"$HOME/.local/share/gsu/keyring-venv/bin/python" -m pip install 'keyring>=25,<27'

# Windows Git Bash (Windows Python)
py -3 -m venv "$HOME/.local/share/gsu/keyring-venv"
"$HOME/.local/share/gsu/keyring-venv/Scripts/python.exe" -m pip install 'keyring>=25,<27'
```

Alternatively install from the repository with `python3 -m pip install -r
requirements-keyring.txt` in an environment that permits user package
installation. If you use a different Python environment, set `GSU_PYTHON` to
its interpreter. On Linux, a Secret Service or KWallet session must be
available. Headless Linux systems without one can still switch Git identities,
but token operations fail clearly rather than saving secrets in plain text.
WSL uses its own Linux keyring; Windows Git Bash uses the Windows credential
store when it runs with Windows Python.

```bash
gsu token hetawk github              # set GitHub token (interactive)
gsu tokens hetawk                    # view/manage all tokens
gsu token-remove hetawk github work  # remove the 'work' label token
gsu credential install github        # enable GSU Git credentials for GitHub
```

The interactive prompt accepts the token without putting it in shell history.
Avoid supplying token values as command-line arguments; GSU warns when this is
done because the shell or process tools may retain arguments.

**Named tokens** — one user, multiple tokens. Enter the label at the prompt:

```bash
gsu token hetawk github
# Token label [personal]: work
# Token (Enter to skip): <hidden input>
```

When multiple tokens are saved for a service, GSU uses the `personal` token if
present, otherwise the first configured token. GSU currently maps GitHub,
GitLab.com, Bitbucket.org, and Azure DevOps at `dev.azure.com`; self-hosted
service domains are not detected automatically. The GitHub CLI login is
separate from Git credentials: a saved GSU token can authenticate Git even
when `gh auth status` reports a problem, but it does not authenticate `gh`
commands.

### Per-repo identity

Override the global identity for a specific project:

```bash
cd ~/projects/work-project
gsu local work                  # use 'work' user in this repo only
gsu local-clear                 # remove override, fall back to global
```

This sets `git config --local user.name/email` in `.git/config`.

### Import / Export

```bash
gsu export                          # print to stdout (tokens masked)
gsu export ~/gsu-backup.conf        # save to file
gsu import ~/gsu-backup.conf        # import users from file
```

> **Note:** exported files never contain token values. They are safe to commit or share. Imports reject plaintext token values, and masked exports do not transfer secrets; re-enter tokens with `gsu token`.

### Migrating existing plaintext tokens

Move current GSU profile tokens into the operating system's secure store:

```bash
gsu migrate-tokens
```

For the legacy `~/.config/git-users.conf` file, explicitly migrate it with:

```bash
gsu migrate-tokens --legacy
```

GSU verifies each token in the keyring before replacing plaintext values with
labels. If a keyring operation fails, the source file is left unchanged and GSU
reports the failure. Keep the keyring available to the OS account that runs
Git; secrets are not synchronized by exporting or copying `users.conf`.

### Self-update

```bash
gsu update                          # download latest version from GitHub
gsu version                         # show current version
gsu -v                              # short version flag
gsu --version                       # long version flag
```

### Shell completions

```bash
# Install completions for your shell:
gsu completions zsh  > ~/.local/share/zsh/site-functions/_gsu
gsu completions bash > ~/.bash_completion.d/gsu
gsu completions fish > ~/.config/fish/completions/gsu.fish
```

---

## Configuration

Config is stored in `~/.config/gsu/`:

```
~/.config/gsu/
├── users.conf      ← user profiles and token labels (mode 600)
└── current         ← active user key
```

### `users.conf` format

```
# KEY|NAME|EMAIL|GITHUB_LABELS|GITLAB_LABELS|BITBUCKET_LABELS|AZURE_LABELS
hetawk|Enoch Kwateh Dongbo|enoch@gmail.com|personal=,work=|||
```

The config directory is mode `700` and `users.conf` is mode `600`. Token values
are stored separately in the native OS keyring and are never exported. Git
receives a selected token through Git's credential-helper protocol.

### Environment variables

| Variable          | Default         | Description                          |
| ----------------- | --------------- | ------------------------------------ |
| `GSU_CONFIG_DIR`  | `~/.config/gsu` | Config directory                     |
| `GSU_INSTALL_DIR` | `~/.local/bin`  | Binary install location              |
| `GSU_PYTHON`      | `python3`/`python` | Python interpreter with `keyring` |
| `NO_COLOR`        | `0`             | Set to `1` to disable colored output |

---

## Migrating from the old system

If you used `git-switch-user` / `git-setup` previously, your data lives in:

```
~/.config/git-users.conf
~/.config/git-current-user
```

On first run, GSU imports legacy profiles automatically when the current
profile file is empty and the legacy file contains no plaintext tokens. If
plaintext tokens are present, run `gsu migrate-tokens --legacy`; GSU does not
automatically copy plaintext secrets.

---

## Uninstall

```bash
curl -fsSL https://github.com/Hetawk/gsu/raw/refs/heads/main/uninstall.sh | bash

# Also remove config and token data:
curl -fsSL https://github.com/Hetawk/gsu/raw/refs/heads/main/uninstall.sh | bash -s -- --purge
```

---

## Development

```bash
git clone https://github.com/Hetawk/gsu.git
cd gsu
make install    # install locally for testing
make lint       # shellcheck (install via your OS package manager)
make test       # smoke tests
```

---

## License

MIT — see [LICENSE](LICENSE).
