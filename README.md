<div align="center">

# gsu — Git Switch User

![Preview of gsu](docs/preview.webp)

**The right Git account for every repository, without thinking about it.**

[![CI](https://github.com/Hetawk/gsu/actions/workflows/ci.yml/badge.svg)](https://github.com/Hetawk/gsu/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-c8a062.svg)](LICENSE)
![Platforms](https://img.shields.io/badge/platforms-macOS%20%7C%20Linux%20%7C%20Windows-555.svg)

<img src="docs/assets/demo.svg" width="760" alt="Terminal demo: after cloning an organisation's repository, gsu commits and pushes as that account, and stops a push that contains a token">

</div>

If you have a personal account, a work account and an organisation or two, you
have pushed with the wrong one: a `403`, or commits under the wrong email.
`gsu` keeps your accounts in one place and picks the right one from the
repository itself. It is one Bash file on top of plain Git.

## What it does

| Feature | What you get |
|---|---|
| **Switches by itself** | Name, email and token follow the repository's owner, including in fresh clones. Your machine-wide user is never changed. |
| **Keeps tokens safe** | macOS Keychain, Windows Credential Locker or Linux Secret Service/KWallet. Never a plain-text file. |
| **Catches mistakes** | Warns before pushing with another account, stops pushes that contain secrets, tells you when a token is about to expire. |
| **Explains itself** | `gsu doctor` shows who you will commit and push as, and whether that works. |
| **Creates repositories** | `gsu repo create` makes a private GitHub repository with the right account. |
| **Handles the rest** | GitHub, GitLab, Bitbucket and Azure DevOps; Zsh, Bash and Fish completion; self-update. |

## Install

```bash
curl -fsSL https://github.com/Hetawk/gsu/raw/refs/heads/main/install.sh | bash
```

Run the same line to upgrade. You need Git and Bash (on Windows: Git Bash or
WSL); Git 2.36 or newer for names and emails to switch automatically. Saving
tokens also needs Python 3 with [`keyring`](#token-management).

## Quick start

```bash
gsu add personal "Ada Lovelace" ada@example.com   # one user per account
gsu add work "Ada Lovelace" ada@company.example
gsu token personal github                         # paste the token when asked
gsu token work github
gsu owner add my-company work                     # an organisation's repositories

cd any-repository
gsu doctor                                        # check, then just commit and push
```

<details>
<summary>Other ways to install</summary>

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

</details>

## Automatic account switching

On by default. `gsu` reads the owner from the remote
(`github.com/<owner>/<repo>`). An owner belongs to a user when, in this order:

1. you said so: `gsu owner add <owner> <key>`;
2. a user has the owner's name as its key;
3. the user's saved GitHub token belongs to that login.

Users you add later are included at once.

| Situation | Account used |
|---|---|
| You ran `gsu local <key>` in the repository | that user |
| The remote URL names a user (`https://work@github.com/...`) | that user |
| The owner is one of yours | the owner's user |
| Unknown owner, or no remote yet, inside a folder with a rule | the folder's user |
| Anything else | the current user (`gsu use <key>`) |

```bash
gsu auto                            # state, and which owner uses which user
gsu auto off [--repo]               # turn it off for the machine, or one repository
gsu auto on  [--repo]

gsu folder add ~/work work          # repositories in ~/work default to 'work'
gsu folder                          # list folder rules (there are none until you add one)
gsu folder remove ~/work
```

When a push uses another account than the owner's, you are told first:

```
gsu: warning: using account 'work' for a repository of 'ada' (your account 'personal').
```

<details>
<summary>How it works</summary>

`~/.gitconfig` includes one generated file, `~/.config/gsu/auto.gitconfig`. It
uses Git's own conditional includes (`hasconfig:remote.*.url`, Git 2.36+, and
`gitdir` for folders) to set the name and email, and `gsu` as credential helper
picks the token per repository. With an older Git, tokens still switch but names
and emails do not. Over SSH the name and email follow the owner, while the push
key is whatever your SSH configuration says.

</details>

## Safety

### Secret scan before push

On by default. A push that adds a private key, a GitHub, GitLab, AWS, Google,
Slack, Stripe, Anthropic, OpenAI or npm token, or a URL with a password in it is
stopped. The secret itself is never printed.

```bash
gsu scan                            # check unpushed commits now
gsu scan off [--repo]               # turn it off, and back with: gsu scan on
```

A false alarm? Put `gsu:allow` on the line, list the path in `.gsu-scan-ignore`,
or run `GSU_SKIP_SCAN=1 git push` once. This is a safety net, not a guarantee:
it looks for well-known shapes only.

The scan is a `pre-push` hook that `gsu` adds to a repository the first time it
signs in there over HTTPS; a hook you already had still runs. Repositories that
use SSH get it with `gsu doctor --fix`. With a custom hooks folder
(`core.hooksPath`, as husky does), add this line to your own `pre-push`:

```bash
gsu scan --pre-push "$@"
```

### Token expiry

For GitHub and GitLab tokens that have an expiry date, `gsu` warns during the
last 14 days (`git config --global gsu.expiryWarnDays 30` to change that).

```bash
gsu expiry                          # ask the services and list the dates
```

## Check and create

```bash
gsu doctor                          # who commits, who pushes, does the token work
gsu doctor --fix                    # repair what can be repaired

gsu repo create my-tool             # private, with this repository's account
gsu repo create my-company/my-tool --add-remote
gsu repo create my-tool --public --user personal
```

## Command reference

`gsu help` lists everything.

### Switch identities

```bash
gsu personal                 # switch by key (shorthand)
gsu use personal             # same — explicit form
```

Switching:

1. Sets `git config --global user.name` and `user.email`
2. Configures GSU as the first credential helper for services with saved tokens,
   retaining existing helpers as fallbacks
3. Clears cached credentials (GitHub, GitLab, Bitbucket, Azure)
4. Switches the authenticated GitHub CLI account with
   `gh auth switch --hostname github.com --user <github-login>`

The profile key is matched case-insensitively against authenticated GitHub
logins, so a profile such as `ada` can select the GitHub login `Ada`.
Each GitHub account must already be authenticated with `gh auth login`. If the
GitHub CLI is unavailable or the account is not authenticated, `gsu` still
changes the Git identity but reports that the CLI account was not switched.

### User management

```bash
gsu list                             # list all users
gsu show [key]                       # show current user, or details for <key>
gsu add                              # interactive add
gsu add ada "Ada Lovelace" ada@example.com  # non-interactive add
gsu edit personal                      # change name or email
gsu remove personal                    # remove a user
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
gsu token personal github              # set GitHub token (interactive)
gsu tokens personal                    # view/manage all tokens
gsu token-remove personal github work  # remove the 'work' label token
gsu credential install github        # enable GSU Git credentials for GitHub
```

The interactive prompt accepts the token without putting it in shell history.
Avoid supplying token values as command-line arguments; GSU warns when this is
done because the shell or process tools may retain arguments.

**Named tokens** — one user, multiple tokens. Enter the label at the prompt:

```bash
gsu token personal github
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
                                    # (and set up automatic switching)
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
├── owners          ← owners you mapped, and logins learned from tokens
├── folders         ← your folder rules
├── expiry          ← token expiry dates (no tokens)
├── auto.gitconfig  ← generated switching rules (with auto/)
├── auto.off        ← present when switching is off on this machine
├── scan.off        ← present when the secret scan is off
└── current         ← active user key
```

### `users.conf` format

```
# KEY|NAME|EMAIL|GITHUB_LABELS|GITLAB_LABELS|BITBUCKET_LABELS|AZURE_LABELS
personal|Ada Lovelace|ada@example.com|personal=|||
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
make build      # rebuild gsu from src/ (never edit gsu directly)
make install    # install locally for testing
make lint       # shellcheck (install via your OS package manager)
make test       # build check, credential, switching and smoke tests
```

---

## License

MIT — see [LICENSE](LICENSE).

---

<div align="center">

<a href="https://ekddigital.com"><img src="docs/assets/ekddigital.png" width="64" alt="EKD Digital"></a>

Built by **[EKD Digital](https://ekddigital.com)**<br>
<sub>Building a Better World Through KINGDOM Principles</sub>

</div>
