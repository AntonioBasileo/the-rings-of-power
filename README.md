# the-rings-of-power

This is a repository that contains a subset of agents and skills and a second brain vault

It is also a personal marketplace of plugins for [Claude Code](https://code.claude.com/docs/en/plugin-marketplaces) and for [GitHub Copilot CLI](https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/plugins-finding-installing). Both read the same catalog, `.claude-plugin/marketplace.json`. Where a plugin needs something different on Copilot, its Copilot files sit next to the Claude Code ones and only Copilot reads them: see [Structure](#structure).

Copilot in VS Code and other Copilot clients are not covered.

All files in this repository are written in English. The agents talk to users in the user's own language.

## Installation

### Claude Code

```bash
claude plugin marketplace add AntonioBasileo/the-rings-of-power
claude plugin install <plugin-name>@the-rings-of-power
```

To try local changes before publishing them, run `claude plugin marketplace add ./` from the repository root.

### GitHub Copilot CLI

```bash
copilot plugin marketplace add AntonioBasileo/the-rings-of-power
copilot plugin install <plugin-name>@the-rings-of-power
```

Inside a session the same commands are `/plugin marketplace add ...` and `/plugin install ...`. To try local changes, run `copilot plugin marketplace add ./` from the repository root.

## Available plugins

### the-fellowship-of-the-ring

| Agent | Role |
| --- | --- |
| `gandalf` | Leader: receives every request and delegates it, never carrying it out himself. When no agent is made for a task, he gives it to no one and tells you to solve it another way |
| `aragorn` | Senior Java and Spring/Spring Boot backend developer. |
| `celeborn` | Senior Python backend developer: Django, FastAPI and the Python ecosystem |
| `galadriel` | Senior Angular front-end developer, and no other front-end technology: the latest Angular release for new projects, the project's own version in existing ones, which she upgrades only when you ask |
| `boromir` | Writes the tests (unit and integration ones for Java and Python back ends, with an in-memory H2 or SQLite database if needed, never a real database; component and service tests for Angular) and checks that the project builds. Adds nothing to the build without Legolas's approval |
| `legolas` | Reviews security and library vulnerabilities before a commit or push, without editing files |
| `gimli` | Describes the changes, then commits and pushes them, always asking first. His commit messages never carry a `Co-Authored-By` trailer or other AI attribution, unless you ask for one |
| `bilbo` | Keeper of the project's second brain (an Obsidian vault): the only one of the team who reads it. Never deletes notes, creates or changes them only with your approval, after a push you confirmed or when you ask |

| Skill | Who can run it | Role |
| --- | --- | --- |
| `jacoco-coverage` | `boromir` only | Adds [JaCoCo](https://www.jacoco.org/jacoco/) to a Maven or Gradle project, with a minimum coverage that fails the build. You choose the percentage, what it measures (lines, branches or instructions) and, in a multi-module build, whether it applies to each module or to the whole project: the agents neither propose nor assume them |

```bash
claude plugin install the-fellowship-of-the-ring@the-rings-of-power
```

Each agent does only the work in its row. There is no catch-all developer: code outside Java and Spring, Python back ends and Angular front ends is not handled by the fellowship. The README, the other documentation and the CI pipelines of a project are changed only by the developer of its stack. This is an instruction to the agents, not something a hook enforces.

Installing the plugin is not enough to send every request through Gandalf: he must be the session's agent. For a single session:

```bash
claude --agent the-fellowship-of-the-ring:gandalf
```

To make it permanent, add this key to `~/.claude/settings.json` (every project) or to `.claude/settings.json` (one project):

```json
{
  "agent": "the-fellowship-of-the-ring:gandalf"
}
```

#### Mentioning `@gandalf`

In Claude Code, at the start of a session a hook (`scripts/link-gandalf.sh`) creates the link `~/.claude/agents/gandalf.md` to the plugin's `agents/gandalf.md`, so that you can mention him as `@gandalf`. Claude Code may list him only from the session after the one that created the link.

- The hook updates the link when it leads to a copy of this plugin, for example after an update: a folder named `the-fellowship-of-the-ring`, a synced copy in `~/.claude/plugins/synced/`, or the copy of the Claude desktop app (`~/Library/Application Support/Claude/local-agent-mode-sessions/.../rpm/plugin_<id>/`). It never touches a file of yours with that name, or a link that leads elsewhere. With more than one copy installed, the link leads to the one whose hook ran last, which may be an older version.
- The folder of the desktop app's copy does not have the plugin's name. While it exists, the hook reads its `plugin.json` (with `jq`) to know whose it is. Once the app has removed it, only the shape of the path is left: a broken link to the `agents/gandalf.md` of another plugin of the app would be taken for this plugin's and pointed here.
- **Uninstalling or disabling the plugin does not remove the link. Remove it by hand:** `rm ~/.claude/agents/gandalf.md` (check first where it leads, with `ls -l ~/.claude/agents/gandalf.md`: in the desktop app the path ends in `rpm/plugin_<id>/agents/gandalf.md`).
- The link is not created on GitHub Copilot CLI or on native Windows, and it is always in `~/.claude`, also when `CLAUDE_CONFIG_DIR` points elsewhere.
- Mentioned this way, Gandalf runs as a subagent of the session: your main session still receives the request and passes it on. To have him receive every request, make him the session's agent, as above.

#### The second brain

Bilbo works on an [Obsidian](https://obsidian.md) vault through the `obsidian` MCP server bundled with the plugin ([MCPVault](https://github.com/bitbonsai/mcpvault)). It needs Node.js 22.12 or later.

Tell the plugin where the vault is with the `FELLOWSHIP_VAULT_PATH` variable, in the `.claude/settings.local.json` of each project that uses that vault:

```json
{
  "env": {
    "FELLOWSHIP_VAULT_PATH": "/absolute/path/to/your/vault"
  }
}
```

Use `settings.local.json`, not `settings.json`: the path is personal (it contains your user name and folders) and `settings.json` is usually committed. Check that `.claude/settings.local.json` is ignored by git in the project; if it is not, add it to `.gitignore`, or to `.git/info/exclude` to keep the change on your machine. `~/.claude/settings.json` also works, but then every project you open uses the same vault.

The path must point to a folder that contains `.obsidian`, and it cannot be the project you are working in, contain it or be inside it: otherwise the server does not start. Without the variable the plugin works as before, with no second brain: Bilbo has only the vault tools, so Claude Code refuses to start him and Gandalf goes on without him.

How the server is started (`scripts/start-vault-mcp.sh`):
- its dependencies are pinned, with their integrity hashes, in `mcp/package-lock.json`, and installed with `npm ci --ignore-scripts` into the plugin's data folder (`CLAUDE_PLUGIN_DATA`) the first time, or into `$HOME/.cache/the-fellowship-of-the-ring` when that variable is not set, as in GitHub Copilot CLI, and again only when the lock file changes;
- it runs with `node` from that folder. Nothing is resolved from the project that is open: no `npx`, no local `node_modules`, no project `.npmrc`, no install scripts;
- `NODE_PATH` and the `npm_config_*` variables that could change what is installed are removed, and only certificate and memory options of `NODE_OPTIONS` are kept, because a project's settings can set environment variables. The server script starts with `bash -p`, which ignores `BASH_ENV` and the functions and shell options of the environment, and drops from `PATH` the relative folders and those inside the project: a `node` that is only there is not used;
- the hooks start with `bash -p` too, and look for their programs in `/usr/bin` and `/bin` before the rest of `PATH`;
- it cannot close everything. `node` can be installed anywhere (nvm, Volta, asdf, Homebrew), so other folders in `PATH` stay. If the project contains the folder in `HOME` (a session opened in your home, or a project that changes `HOME`), the folders inside the project stay too. `PATH`, or `CLAUDE_CODE_GIT_BASH_PATH` if it is set, decides which `bash` starts the server, and the hooks use `PATH` for what is not in the system folders, often `jq`. Claude Code starts the hooks through `sh`: where that is bash, as on macOS, `SHELLOPTS` and `PS4` from the environment can still run a command before the script, and on Windows `BASH_ENV` and functions exported in the environment can too: a function named `exec`, for example, replaces the start of the hook, and the call goes ahead unchecked. Variables such as `LD_PRELOAD` and Claude Code's `CLAUDE_CODE_SHELL_PREFIX` also act before any script. Open only projects you trust;
- if two sessions start together the first time, each installs in its own temporary folder and the first to finish is used. A failed or interrupted install is done again at the next start.

##### Who can reach the vault

Among the agents of the plugin, only Bilbo. **This does not cover the rest of your session**: the `obsidian` server is available to all of it, so the main session without Gandalf, and any agent outside the plugin, can use all its tools under Claude Code's normal permissions only. They include `delete_note`, which deletes permanently by default. If you do not want that, deny those tools in your permissions, for example `mcp__plugin_the-fellowship-of-the-ring_obsidian__delete_note`.

For the other agents of the plugin, a hook (`scripts/guard-vault.sh`) blocks:
- the `obsidian` tools, the `FELLOWSHIP_VAULT_PATH` variable in a command, and file tools, shell commands, other MCP tools and the tools that take files (`LSP`, `SendUserFile`, `SendFile`, `Artifact`, `EnterWorktree`, `ReadMcpResourceTool`) with a path that leads to the vault, also through relative paths, different letter case, links, globs or `cd`;
- searches that start from a folder that contains the vault, and most commands given such a folder. With the vault in your home `ls $HOME` is blocked; with the vault next to the project, `cp a.jar ..` too. Commands that only print or test it (`echo`, `[`, assignments) are allowed;
- calls it cannot check in a few seconds: globs over tens of thousands of files, hundreds of KB of text in a command, file tool paths and Glob patterns over 4096 characters. Split them, or write large files with the Write tool.

It protects against mistakes, it is not a sandbox: for full isolation, use Claude Code's sandbox as well. What it can miss:
- **other tools of Claude Code**: those not listed above do not go through this check, including any added in the future;
- **what is only known at run time**: paths built with variables, command substitutions or pipes. After a variable it recognises only the vault folder's name, and deep in the path only with its exact case: with a vault named `Acme`, `$X/clients/acme/a.md` passes;
- **what other programs do**: scripts, code in other languages, and commands passed to them as text (`watch "rg x .."`, `su me -c "..."`). In such text, and in heredocs, it blocks only paths into the vault, not folders that contain it. Content written with the file tools is not checked;
- **unusual shell syntax**: `case` inside a subshell, or `.*` in the shells that expand it to `..`;
- **very long words**: in shell commands and in other MCP tools, a single value over 4096 characters is taken for data, not for a path. A `cd` to one is blocked;
- **a hook that cannot start or finish**, for example without `bash`, or with a command of tens of MB: Claude Code then goes on with its normal permissions.

It can also block harmless calls: `cd -` without an earlier `cd` in the same command, `find src -path "/*"`, and for other MCP servers a remote path such as `/` in a GitHub repository, or a `script` field with JavaScript that contains `'..'`.

##### How Bilbo works

- Before the work, Gandalf asks Bilbo for the project knowledge the request needs and passes it on to the other agents.
- During the work, the agents report what is worth remembering (`knowledgeForBilbo`). The quest collects it from every agent and every round, sets apart what a later round found wrong (`outdatedKnowledge`) and passes both on if the request needs another quest, together with the problems already found, the work done and the files changed. Nothing is recorded at this point.
- Recording starts only in two cases: after a push that you confirmed and that succeeded, or when you ask to add or change something in the second brain. If you commit only, Gandalf keeps the knowledge until you confirm the push, in the same conversation. He then hands it to Bilbo, who **proposes** new notes and changes (project notes, solved problems, decisions) without writing anything. Gandalf shows you the proposal and Bilbo writes only the items you approve.
- Bilbo never deletes, moves or renames a note, creates notes only when you ask for them or approve them, changes them only after your approval, and never writes credentials. Part of this is enforced: he has no tools to delete or move notes, no shell, web or file tools and no other MCP servers, and the hook asks you to confirm each of his writes. The rest depends on his instructions and on your confirmation: `write_note` can also overwrite an existing note, and the hook does not tell the two cases apart, so check the path before you confirm.
- Keep the vault in its own repository, not in this one: it holds the knowledge of a specific project or client.

#### Test coverage

Ask for JaCoCo coverage and say the percentage and what it measures (and, with several modules, whether it applies to each or to the whole project); if you do not, you are asked. In Maven the JaCoCo plugin checks one module at a time, so a minimum on the whole of a multi-module build needs a module used only for that, which Boromir adds after asking you. With a minimum on each module, a module without tests is not checked: Boromir names it in his report.

The Maven steps were tried with JaCoCo 0.8.14 on JDK 25, on small projects: a single module with two execution files, then several modules with a minimum on each and on the total. Integration tests run with Failsafe and the Gradle steps were not tried. The developers are told to leave coverage settings to Boromir; no hook enforces it, nor that the percentage comes from you. The addition to the build needs Legolas's approval, like any other made by Boromir.

`jacoco-coverage` is reserved to Boromir in two ways: `user-invocable: false` in its `SKILL.md`, so that you cannot run it by typing its name, and a hook (`scripts/guard-skills.sh`) that denies the skill tool to everyone else, the main session and the agents outside the plugin included. The hook matches the name with or without the plugin's prefix, so it also denies a skill of yours called `jacoco-coverage`. A call that mentions `jacoco-coverage` and does not name its skill the way Claude Code does, or names one longer than 200 bytes, is denied too, with the same message. Without `jq`, so is one whose skill name has escapes.

It is a guard against mistakes, not a sandbox. It does not cover:
- **reading the file**: any agent, and the main session, can read `SKILL.md` and follow it;
- **preloading**: an agent of yours that lists the skill in its `skills` field gets its content without calling the tool;
- **other ways to do the same work**: nothing stops an agent from configuring JaCoCo on its own;
- **a hook that cannot start or finish**: Claude Code then goes on with its normal permissions.

In Claude Code, `claude --agent the-fellowship-of-the-ring:boromir` counts as Boromir. On GitHub Copilot CLI none of this has been checked: see [below](#on-github-copilot-cli).

#### How a change flows

```
request -> gandalf -> bilbo (context) -> quest: developers -> boromir -> legolas -> gimli proposes -> you approve -> gimli commits and pushes -> bilbo proposes notes (only after a push) -> you approve -> bilbo writes them
                                                ^              |          |
                                                +---- fix -----+----------+   (at most 3 rounds)

developers: aragorn (Java), celeborn (Python), galadriel (Angular)
```

- The `quest` workflow (`workflows/quest.js`) runs the development loop. It needs [dynamic workflows](https://code.claude.com/docs/en/workflows.md), which are off by default on the Pro plan: turn them on in `/config`. Without them, Gandalf runs the same sequence one agent at a time.
- Gandalf picks the developers from the stack the request touches and passes them to the quest (`developers`, which is required: there is no default developer). A change to several parts, such as an API and its Angular screen, takes more than one: they work one after the other on the same files, back end first, and every defect or finding goes back to all of them, each fixing its own code.
- If the developers find nothing to change, the quest ends there. Boromir and Legolas check anyway if the developers list changed files, or if the quest continues an earlier one on the same request, unless that one ended `approved` or `no_changes` with nothing left open: it can then end `approved`.
- The developers and Boromir add or update a dependency or a plugin only after Legolas approved it, before anything is installed. They cannot start him: they report what they need, and the quest (or Gandalf) asks Legolas and gives the agent the verdict, at most twice per agent and round. Each new or updated dependency therefore costs at least two more agent runs. Legolas judges it from what is published about it, not from its code, and reviews the changes again before the commit. The approval itself is an instruction to the agents; a hook backs part of it, see below.
- A hook (`scripts/guard-deps.sh`) checks the commands and file changes of the agents of the plugin, not those of the main session or of other agents. It needs `jq` and `git`.
  - **It asks you to confirm** when a developer or Boromir adds or updates a dependency with a package manager, or changes a build or dependency file (`pom.xml`, Gradle files, `package.json`, `requirements*.txt`, `pyproject.toml`, lock files, `.npmrc`, `.yarnrc.yml`, `bunfig.toml`, `.pnpmfile.cjs`, `pip.conf`, `uv.toml`, `poetry.toml`, `.m2/settings.xml`, `.mvn/settings.xml` and the Maven and Gradle wrapper properties), for any change to it. The message lists every addition it found, with credentials hidden as far as it recognises them. It cannot know what Legolas approved: **you are the check**, so confirm only what he approved. The other agents of the plugin are denied. Expect several prompts, and in a session that cannot ask, the call is denied.
  - **It denies** installations without `--ignore-scripts` (npm, pnpm, Yarn, Bun, `ng`), `--only-binary :all:` (pip), `UV_NO_BUILD=1` (uv) or `POETRY_INSTALLER_ONLY_BINARY=:all:` (Poetry) when they add or update a package, or when dependency files have changes that are not on the remote. It also denies `ng update` without `NG_DISABLE_VERSION_CHECK=1`, and `ng new` without `--skip-install --skip-git`. Installing what a committed project declares is allowed.
  - **It does not cover**, so none of this is guaranteed:
    - what installs by itself: scripts and build tools (`make`, `npm run`, a `Dockerfile`), containers, other package managers or commands than those above;
    - names built at run time (`NPM=npm; $NPM install x`, `$(printf npm) i x`), aliases and shell functions;
    - options it does not expect can hide or invent a package name: it looks for the subcommand among known words, wherever it is, and behind `sudo`, `env`, `xargs`, `uv run`, `poetry run` and the like for the first known program. An option it does not know to take a value, whose value is one of those words, can hide the subcommand;
    - other tools that install, such as `pdm`, `hatch`, `conda`, `deno` or `brew`;
    - dependency files changed by code in another language, by editors or tools not listed above (such as `ed`, an `awk` program or `python -c`), by `git` commands that move whole commits (`pull`, `merge`, `checkout <branch>`), or by a patch with another layout;
    - PowerShell syntax as a whole;
    - Maven and Gradle download and run what the build files declare: only the change to those files is checked;
    - registry settings in other files, such as a Maven `settings.xml` given with `-s`, `gradle.properties` or environment variables: their names are too common, or they are not files, to ask about each change;
    - a command inside quotes given to a program other than a shell, `eval` with several words apart, or `watch` in one word. Text piped into a shell cannot be read: the user is asked whenever the command names a package manager, unless the shell is given other long options or the name is built by the pipe. A shell that reads a file through a redirection (`bash < cmds.sh`) always asks, but a file it is given as an argument (`bash cmds.sh`, `source cmds.sh`) is not read;
    - in the message, credentials are hidden only in addresses, after options such as `--token`, `--password`, `--_auth` or `--otp`, and in assignments to names such as `NPM_TOKEN=`. In any other form they appear: do not write them in commands;
    - a protection written in a command can still be overridden by the settings of the project (`.npmrc`, `pip.conf`, `uv.toml`, `poetry.toml`);
    - `git status` is what tells whether the dependency files changed: files that git ignores are not seen. git reads only the repository of the folder the session works in, since its configuration can name programs to run: a folder of another repository, or of a submodule, counts as changed, and changes inside submodules are not seen. The configuration of the session's own repository is trusted.

    For a guarantee, run the agents in a sandbox without network access to package registries.
  - A command over 20,000 characters, or that takes too long to check, is denied: split it, and write files with the file tools. It can also ask or deny harmless calls, such as `pip install -e ./libs/common` of your own repository, taken as an addition.
  - On GitHub Copilot CLI it is **not checked**. The hook also matches `bash`, `powershell`, `edit`, `create`, `str_replace_editor` and `apply_patch`, but whether Copilot gives hooks those names, how its matcher reads them, and whether its confirmation prompt appears are not known.
- No agent of the plugin may access a real database, also read only: only a disposable one that a test or a run creates and destroys, such as in-memory H2 or Testcontainers. **This too is only an instruction.** No hook enforces it: a hook sees the command (`./mvnw verify`, `python script.py`), not the database it reaches at run time, and blocking clients such as `psql` by name would give a false sense of safety. For a guarantee, keep credentials of real databases and network access to them away from the machine or sandbox where the agents run, and deny the database tools of your MCP servers and IDE in your permissions.
- Legolas reviews the uncommitted changes and the commits that are not on the remote yet. What the agents write is passed to the others marked as data, not instructions: only your request can accept a risk. This lowers the risk that a text steers an agent, it does not remove it.
- The hooks (`hooks/hooks.json`) ask for confirmation whenever Gimli runs `git commit` or `git push`, block both for the other agents of the plugin, and keep the plugin's agents other than Bilbo out of the vault. They need `jq`: without it they cannot read the calls, so they block commits, pushes and Bilbo's writes instead of asking you, and of the vault checks above only the `obsidian` tools and the vault's exact path remain. Bilbo can still read. Without `jq`, writing a file of tens of MB also takes many seconds, in every session.
- The check on commits and pushes (`scripts/guard-git.sh`) treats in the same way `git subtree push`, `git lfs push`, `git send-pack`, `git http-push`, `git commit-tree`, `git svn dcommit` (also `set-tree` and `commit-diff`), `git p4 submit`, and the git aliases that lead to any of these: it reads them from the git configuration, without running them. If the name is known only at run time (`P=push; git $P`, `echo push | xargs git`), it stops the command when the verb is written somewhere in it.

  It is a guard against mistakes too, not a sandbox. It does not cover:
  - **other git commands that create commits or send them**: `merge`, `revert`, `cherry-pick`, `am`, `rebase`, `citool`, `send-email`, `imap-send`, and extensions such as `git flow`;
  - **names built at run time**: a verb in pieces (`P=pu; git ${P}sh`, `git $(printf pu""sh)`), encoded (`$'\x70ush'`, `base64 -d`) or read from a file, or `git` itself in a variable (`G=git; $G push`);
  - **some aliases**: those of a folder known only at run time (`git -C $X name`) or written in a file given with `include.path`, and all of them without `jq`;
  - **what other programs do**: scripts, build tools, `gh`, and text passed to other programs when git has quoted options in it.

  It can also stop harmless commands: text with one of these commands that goes to anything but `echo`, `printf`, `cat`, `ls`, `grep`, `rg`, `head`, `tail`, `wc`, `cd` and `pwd`, or that also has a redirection, a substitution, a `#`, or an expansion other than `$name` and `${name}`, such as `echo "git push" > notes.txt` or `grep "git push" a.md | grep -v "#"`; and commands it cannot read in a few seconds. If it cannot read the git configuration, it stops every git command it does not know. If `awk` does not work, it also stops every git command that is not a known command right after `git`, such as `git -C x status` or `git --no-pager log`.

#### On Windows

The plugin has been tried on macOS only. What follows comes from the documentation of Claude Code and from simulations, **not from a test on a real Windows**: before you rely on it, check that Claude Code asks you to confirm when Gimli commits, in a repository made for the test.

In WSL the plugin runs as on Linux. On native Windows it needs:
- [Git for Windows](https://git-scm.com/downloads/win). Claude Code runs the hooks in its Git Bash, also when the tool is PowerShell. Without it the hooks fail and Claude Code blocks the tools they check, in every session;
- `jq`, which is not part of Git for Windows, in the `PATH`;
- for the second brain, `CLAUDE_CODE_GIT_BASH_PATH` with the path of Git Bash, such as `C:\\Program Files\\Git\\bin\\bash.exe`, in the `env` of `~/.claude/settings.json`. Without it the server starts with the first `bash` in `PATH`, which can be missing or be the one of WSL: then it does not start, and Bilbo has no vault.

Expected to work: the check on commits and pushes, in Bash and PowerShell; the check on the vault for paths such as `C:\vault\a.md` and `..\vault\a.md`; the installation and start of the server. Not covered: PowerShell syntax as a whole (variables such as `$env:USERPROFILE`, here-strings, `Set-Location` followed by a relative path), network paths (`\\server\share`), and a drive letter inside a longer word (`--file=C:\vault\a.md`). The checks start several programs, which is slower on Windows: a check that exceeds the 10 seconds of the hook lets the call pass.

#### On GitHub Copilot CLI

Copilot CLI reads the plugin's own manifest for Copilot, `.github/plugin/plugin.json`, instead of `.claude-plugin/plugin.json`. It takes the agents from `com.github.copilot/agents/`, and the hooks and the `obsidian` server from the same files as Claude Code. The agents have the same instructions as in Claude Code, with tools named the way Copilot names them. Gandalf and Bilbo also get a short section that says what to use instead of the Claude Code tools Copilot does not have.

To start a session as Gandalf:

```bash
copilot --agent the-fellowship-of-the-ring:gandalf
```

The table below says what was checked with Copilot CLI 1.0.129, when the plugin had six agents: `celeborn` and `galadriel` were not tried on Copilot. The checks used a local stand-in for the model, which made the calls listed, and no GitHub account. Real models and organisation policies were not tried.

| Part | On Copilot CLI | Checked |
| --- | --- | --- |
| Installation from the marketplace | Works | Yes, from a local copy |
| The agents | Load from `com.github.copilot/agents/` as `the-fellowship-of-the-ring:<name>`, the name the hooks recognise | Yes, except `celeborn` and `galadriel` |
| Gandalf's tools | `task`, `read_agent`, `write_agent`, `list_agents`, and `skill` and `sql`, which Copilot gives every agent. No shell, no files | Yes |
| Bilbo's tools | The `obsidian` tools to read and write notes. Delete and move are not among them | Yes |
| Aragorn's and Boromir's tools | Shell, files, search, web, to-do list. They cannot start other agents | Yes, apart from the web tools |
| Celeborn's and Galadriel's tools | The same list as Aragorn | **No** |
| Gimli's tools | Shell, read, search | Yes |
| Legolas's tools | Shell, read, search, web | Yes, apart from the web tools |
| Vault blocked for the other agents of the plugin, through the shell | The hook denies the call | Yes |
| Vault blocked for the other agents of the plugin, through the `obsidian` tools | The hook denies the call | Yes |
| Bilbo: reading | Allowed | Yes |
| Bilbo: writing | The hook asks for your confirmation | Yes, without a user to answer: Copilot denied the write because it could not ask. Whether the prompt appears in an interactive session is not checked |
| Bilbo: deleting or moving a note | Denied by the hook, and he has no such tools | The hook, yes |
| Gimli's commit and push | The hook asks for your confirmation | **No** |
| Commit and push by the other agents of the plugin | The hook denies them | **No** |
| Custom agent with a fellowship name, in the project or among the user's agents | The hook denies every tool call of the session | Yes |
| `jacoco-coverage` reserved to Boromir | Not guaranteed. The hook matches the `skill` tool, but how Copilot names the skill in the call, and whether it honours `user-invocable: false`, are not known. If it does not, a skill you type cannot be stopped: Copilot documents no hook that blocks a prompt. Started with `--agent`, Boromir is denied too, because the hook is not told who he is | **No** |
| `quest` workflow | Not available: Copilot plugins have no workflows. Gandalf runs the same sequence himself, one agent at a time | No |

The commit and push checks could not be run from an agent of this plugin, because the plugin's own hook stops it. They use the same kind of answer as the vault checks above, which Copilot does follow. Check them yourself before you rely on them, in a repository made for the test with no remote, in an interactive `copilot` session that is not started as Gandalf:
1. ask it to use the `task` tool with `agent_type` `the-fellowship-of-the-ring:aragorn` to run `git commit --allow-empty -m test`. Expect the call to be denied with "Only gimli can commit or push";
2. ask the same with `the-fellowship-of-the-ring:gimli`. Expect Copilot to ask you to confirm. Refuse.

Differences from Claude Code:
- The hooks run only for agents that another agent started. An agent you start with `--agent` is the session's main agent: Copilot does not tell the hooks who it is, so they do not check it. This is the same in Claude Code, where the main session is not checked either. Only Gandalf should be started this way.
- Copilot's `task` tool also offers Copilot's own agents (`general-purpose`, `explore` and others), and Copilot's documentation describes no setting that limits which agents an agent can start. Gandalf's Copilot file has a hook of its own, `scripts/guard-agents.sh`, that denies him every agent outside the fellowship. It runs when Gandalf is started with `--agent`, and also when a session started without `--agent` hands him a task with `task` (both checked). Gandalf started by an agent of the fellowship has not been checked.
- **Copilot's own agents escape every check of the plugin.** `general-purpose` and the others are not agents of the plugin, so the hooks let them read the vault, use every `obsidian` tool including `obsidian-delete_note`, and commit and push. Only Copilot's own permissions remain. This holds for any session not started as Gandalf, and for any agent you add yourself. Do not run the plugin with `--allow-all`, `--allow-all-tools` or `--yolo`, and do not turn on `/allow-all` or `/yolo` in a session: they remove those permissions too.
- **An agent that takes a fellowship name stops the session.** Copilot runs a custom agent of the project or of the user instead of the plugin's agent when its ID (its file name) or its `name` is the same, for example a `.github/agents/x.agent.md` with `name: the-fellowship-of-the-ring:gimli`. The hooks would take it for Gimli, so it would get his commit and push permission and the approvals Gandalf passes on, and one named like Gandalf would escape `scripts/guard-agents.sh`. Copilot does not tell the hooks where an agent comes from, so a hook of the plugin, `scripts/guard-lookalikes.sh`, runs before every tool call, of the main agent too, and reads the folders Copilot takes agents from:
  - `.github/agents/` and `.claude/agents/` of the working folder and of every folder above it;
  - `$COPILOT_HOME/agents/`, `~/.copilot/agents/`, `~/.claude/agents/`, `$XDG_CONFIG_HOME/.copilot/agents/`, `$XDG_CONFIG_HOME/copilot/agents/` and `$CLAUDE_CONFIG_DIR/agents/`, where set.

  It denies every tool call of the session when one of these holds for a file there:
  - its path contains `fellowship-of-the-ring`, in any case;
  - it ends in `.md` and is not a regular file, or cannot be read;
  - its frontmatter has a `name` that contains `fellowship-of-the-ring`;
  - its frontmatter has a form the hook cannot read for sure: a YAML escape (`\x3a`), an alias, an anchor or a tag on `name`, a `name` with no value on its line or a value that goes on to the next line, merge (`<<`) or complex (`?`) keys, a line with an odd number of `"`, a NUL byte, line breaks other than LF and CRLF, or more than 1 MB without the end of the frontmatter.

  The frontmatter is taken to end at the second line that is exactly `---`, wherever the first is, so the body is not read but an odd start does not shorten what is read. A file that only mentions the plugin, such as an agent of yours whose `tools` lists the fellowship, or whose body names a fellowship agent, is not affected. A `description` that contains `name: the-fellowship-of-the-ring:...` is. The hook keeps denying the session after the file is removed, since Copilot has already loaded it: remove or rename the file, or disable the plugin for that project, then start a new session. It also denies the call when it cannot finish the check: it needs `perl` and `find` when one of these folders exists, and it stops after 7 seconds, before the 10-second limit past which Copilot would let the call through. Checked live with a look-alike Gandalf, Gimli and Bilbo in the project, in `.claude/agents/` and among the user's agents, with an escaped name, a NUL byte, 20,000 lines of frontmatter and 3,000 other agent files, and with the plugin's own agents. On ordinary folders it takes about 50 ms. The hook runs in Claude Code too, which refuses agent names with `:` (checked), because it cannot tell the two products apart from what it receives.
- Copilot does not resume an agent that ran in the foreground. Gandalf starts Gimli and Bilbo in the background and brings them your decision with `write_agent`, in the same conversation, as Claude Code does with `SendMessage`. If that is not possible, he starts over with a new proposal and asks you again.
- `ask_user` is not available in every mode. Without it Gandalf asks in his reply and waits for your answer.
- With an explicit list of tools, the developers, Boromir, Gimli and Legolas do not get the tools of other MCP servers, which in Claude Code the developers and Boromir have.
- Without a vault, Bilbo still starts but has no `obsidian` tools, and says the vault is not configured.

What stays open:
- **Agents that take a fellowship name from places the hook does not read.** Folders added with `--add-dir`, agents of other plugins installed before this one, and agents given on the command line are not checked. An agent of another plugin gets the ID `<its plugin>:<file name>`, but its `name` could still be a fellowship name. Organisation and enterprise agents come after the plugin's and cannot take its place.
- The vault hook recognises the `obsidian` tools by the word `obsidian` in their name, in lower case only, as in Claude Code: a server named `Obsidian` is not treated as the vault. A tool of another server whose name contains `obsidian` is denied to the plugin's agents other than Bilbo.
- The tools of Copilot not listed in the hooks' matchers are not checked, for example `read_bash` and `sql`; `skill` is checked only for `jacoco-coverage`. The hooks see PowerShell as `Bash`, and the `Monitor`, `LSP`, `SendUserFile`, `Artifact` and `ReadMcpResourceTool` entries of the matchers have no counterpart in Copilot.
- The vault hook now also runs for every Copilot tool with a dash in its name, which is how Copilot names MCP tools (`<server>-<tool>`), so that the other MCP servers are checked as in Claude Code. A built-in Copilot tool with a dash, if one is added, would be checked as well.

## Structure

```
.claude-plugin/marketplace.json     # plugin catalog
plugins/<plugin-name>/
├── .claude-plugin/plugin.json      # plugin manifest
├── skills/<skill-name>/SKILL.md    # optional
├── agents/<agent-name>.md          # optional
├── workflows/<workflow-name>.js    # optional
├── hooks/hooks.json                # optional
├── .mcp.json                       # optional
├── .github/plugin/plugin.json      # optional: manifest read only by GitHub Copilot CLI
└── com.github.copilot/agents/<agent-name>.agent.md   # optional: the agents for Copilot
```

Only `plugin.json` goes inside `.claude-plugin/`: the other folders belong in the plugin root.

Copilot CLI looks for a plugin's manifest in `.plugin/plugin.json`, `plugin.json`, `.github/plugin/plugin.json` and `.claude-plugin/plugin.json`, in this order, and uses the first it finds. Claude Code reads only `.claude-plugin/plugin.json`. A plugin that needs different agents on Copilot therefore has its own `.github/plugin/plugin.json`, which names the folder of its Copilot agents (`"agents": "com.github.copilot/agents"`) and points `hooks` and `mcpServers` to the shared files. Without it, Copilot uses `.claude-plugin/plugin.json` and the agents in `agents/`.

For the catalog, Copilot looks first in `marketplace.json`, `.plugin/marketplace.json` and `.github/plugin/marketplace.json` at the repository root. Do not add any of them: Copilot would use it instead of `.claude-plugin/marketplace.json`, and the two catalogs would drift apart.

The Copilot copy of an agent has the same `name` and `description`, its own `tools` and other fields, which the check does not compare, and the whole text of the Claude Code agent, optionally preceded by a section about Copilot. `scripts/check-copilot-sync.sh` checks this, that the two agent folders hold nothing else, and that the two manifests have the same name, description, version and author. Change the Claude Code agent first, then copy the change into the Copilot one, and run the check.

## Changelog

[`CHANGELOG.md`](CHANGELOG.md) lists every commit with its date and author. Do not edit it by hand: after each push to `master`, merged pull requests included, the [Changelog workflow](.github/workflows/changelog.yml) rebuilds it with [git-cliff](https://git-cliff.org), configured in [`.git-cliff/cliff.toml`](.git-cliff/cliff.toml), and commits it. Run `git pull --rebase` before your next push, to get that commit.

To preview it in the terminal, with git-cliff installed, run `git cliff --config .git-cliff/cliff.toml` from the repository root. It leaves `CHANGELOG.md` untouched.

## Adding a plugin

1. Create `plugins/<plugin-name>/.claude-plugin/plugin.json`:

   ```json
   {
     "name": "<plugin-name>",
     "description": "What the plugin does",
     "version": "0.1.0",
     "author": { "name": "Antonio Basileo" }
   }
   ```

2. Add skills, agents, workflows, hooks or MCP servers to the plugin folder.

3. Register it in the `plugins` array of `.claude-plugin/marketplace.json`:

   ```json
   {
     "name": "<plugin-name>",
     "source": "./plugins/<plugin-name>",
     "description": "What the plugin does"
   }
   ```

4. Validate, then commit and push:

   ```bash
   claude plugin validate . --strict
   claude plugin validate plugins/<plugin-name> --strict
   scripts/check-copilot-sync.sh
   ```

   Copilot CLI has no validation command: to check what Copilot loads, add the marketplace from the local folder (`copilot plugin marketplace add ./`), install the plugin and look at `copilot plugin list` and `/env` in a session.

## Releasing an update

Increase `version` in `plugin.json`, and in `.github/plugin/plugin.json` too if the plugin has one, run `scripts/check-copilot-sync.sh`, and push: if the version does not change, existing installations do not receive the update. Then run:

```bash
claude plugin marketplace update the-rings-of-power
claude plugin update <plugin-name>@the-rings-of-power
```

With GitHub Copilot CLI:

```bash
copilot plugin marketplace update the-rings-of-power
copilot plugin update <plugin-name>@the-rings-of-power
```
