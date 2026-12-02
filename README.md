# **PURPOSE**

#### i made this script to ask Google Gemini questions straight from the terminal

you type a question, the script sends it to Gemini and prints the answer. it works on Linux and macOS, also on a server you're logged into over SSH.

- a chat that remembers the conversation
- one question at a time with `ai "question"`
- files or command output piped into the question
- a prompt file with your own instructions for the AI

# **REQUIREMENTS**

#### install curl and jq and get a free Gemini API key

```bash
sudo apt install -y curl jq        # Debian / Ubuntu
sudo dnf install -y curl jq        # Fedora / RHEL
brew install jq                    # macOS 14 or older
```

macOS 15 and newer already has both. the API key is free at https://aistudio.google.com/apikey, you only need a Google account.

no admin rights on Linux? download jq into your home folder:

```bash
mkdir -p ~/.local/bin && curl -L -o ~/.local/bin/jq https://github.com/jqlang/jq/releases/latest/download/jq-linux-amd64 && chmod +x ~/.local/bin/jq
```

# **INSTALL**

#### clone the repo and link the script as the `ai` command

```bash
git clone https://github.com/mrutkowski8/bashAI.git ~/bashAI
```

```bash
chmod +x ~/bashAI/ai.sh && mkdir -p ~/.local/bin && ln -sf ~/bashAI/ai.sh ~/.local/bin/ai
```

`git -C ~/bashAI pull` updates it later. to download only the script instead (run it again to update):

```bash
mkdir -p ~/.local/bin && curl -fsSL https://raw.githubusercontent.com/mrutkowski8/bashAI/main/ai.sh -o ~/.local/bin/ai && chmod +x ~/.local/bin/ai
```

#### make sure `ai` is found after you log in again

logins over SSH skip `~/.bashrc`, so this adds `~/.local/bin` to the file your login shell reads (`~/.bash_profile`, `~/.profile`, or `~/.zshrc` with zsh like on macOS). running it twice does nothing.

```bash
f=~/.bash_profile; [ -f "$f" ] || f=~/.profile; case "$SHELL" in *zsh) f=~/.zshrc;; esac; if grep -q "local/bin" "$f" 2>/dev/null; then echo "already in $f"; else echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$f" && echo "added to $f"; fi
```

log in again, or run `export PATH="$HOME/.local/bin:$PATH"` to use it right away. you can also skip all of this and run the script in place with `./ai.sh`.

to remove it run `rm ~/.local/bin/ai`, `rm -rf ~/bashAI` removes the clone and `rm -r ~/.config/bashai` the saved key, prompt and history.

# **RUN**

#### run `ai` and paste your API key the first time

the first run shows where to get a key and asks you to paste it (hidden input, 3 tries, enter on an empty line cancels). the script checks it with Google, saves it to `~/.config/bashai/gemini_key` where only you can read it, creates the prompt file and opens the chat. later `ai --setup` or `/key` changes the key.

| command | what it does |
| --- | --- |
| `ai` | start a chat that remembers the conversation |
| `ai "how do I see disk usage per folder?"` | ask one question and exit |
| `cat error.log \| ai "what's wrong here?"` | send a file or command output along with the question |
| `ai -m gemini-2.5-pro "explain in depth"` | use a different Gemini model |
| `ai -- "-5 plus 3?"` | use `--` when the question starts with `-` |
| `ai --setup` | enter or change the API key |
| `ai --help` | show the help |

`ai "question" > answer.txt` saves plain text without colors.

#### chat commands

| command | what it does |
| --- | --- |
| `/new` | start a fresh conversation |
| `/model`, `/model NAME` | show or switch the model |
| `/key` | enter a new API key |
| `/help` | show the help |
| `/exit` or Ctrl-D | quit |
| Ctrl-C | cancel an answer that's still loading, the chat stays open |
| up / down arrows | earlier questions, also from older sessions |

# **PROMPT**

#### write your own instructions for the AI in the prompt file

`~/.config/bashai/prompt` is sent with every question. the first setup fills it with the default, change it with any editor (`nano ~/.config/bashai/prompt`), for example:

```text
you are a Linux sysadmin helper. answer with the exact commands first, then a one-line explanation
```

- changes apply to the next question, also in an open chat
- lines starting with `#` are ignored, an empty or missing file uses the built-in default
- `ai --setup` creates the file if it's missing and never overwrites your edits

# **SETTINGS**

#### optional environment variables

| variable | what it does |
| --- | --- |
| `GEMINI_API_KEY` | use this key instead of the saved one |
| `GEMINI_MODEL` | default model, normally `gemini-flash-latest` (Google's newest Flash) |
| `AI_SYSTEM_PROMPT` | instructions for the AI, used instead of the prompt file |
| `NO_COLOR` | set it to anything to turn off colors |
| `https_proxy` | company web proxy, curl picks it up automatically |
| `GEMINI_API_BASE` | a different API address, for testing or a company gateway |

the key, the prompt file and the chat history (for the up arrow) are kept in `~/.config/bashai/`.

# **HOW IT WORKS**

#### the script is a handful of bash functions

- on start it checks for curl and jq, turns colors on only when the output is a terminal and makes a temp folder that's removed on exit
- the key comes from `GEMINI_API_KEY` or the saved file, without one `setup` asks for it and checks it with a small request before saving
- with a question or piped input it answers once and exits, otherwise `chat` shows the `you>` prompt and handles the `/` commands
- `ask` builds the request with jq from your instructions, the conversation so far (last 20 messages) and the new question, then adds the answer to the conversation
- `api` sends it with curl while a spinner runs, the key goes to curl on its input so it never shows up in the URL or the process list
- when Google hits the free rate limit and asks to wait 60 seconds or less, it waits and tries once more
- `render` colors bold text, code and headings in the terminal and prints plain text everywhere else

# **TROUBLESHOOTING**

#### what the common messages mean

| message | what to do |
| --- | --- |
| `ai: command not found` after logging in again | run the PATH command from INSTALL, then log in again |
| `missing jq, install it with: ...` | install it, see REQUIREMENTS |
| `no API key yet, run 'ai --setup' in a terminal first` | it ran from a script before a key was saved, run `ai --setup` once |
| `Gemini error 400: API key not valid` | run `ai --setup`, or check `GEMINI_API_KEY` if you set it |
| `Gemini rate limit, retrying in Ns...` | normal on the free tier, it retries by itself |
| `Gemini error 429: Quota exceeded for requests per day` | the free daily limit is used up, try again tomorrow |
| `Gemini error 404: models/... is not found` | wrong model name, pick another with `-m` or `/model` |
| `can't reach Gemini: ...` | no internet or a proxy or firewall is in the way, set `https_proxy` if you use a proxy |
| `Gemini gave no answer (SAFETY)` | Gemini declined to answer that question |

*everything you ask and pipe in goes to Google, on the free tier it can be used to improve their products, so keep passwords and confidential work data out of it.*
