# claude-super-powers

This is a repository that contains a subset of agents and skills and a second brain vault

It is also a personal marketplace of plugins for [Claude Code](https://code.claude.com/docs/en/plugin-marketplaces).

All files in this repository are written in English. The agents talk to users in the user's own language.

## Installation

```bash
claude plugin marketplace add AntonioBasileo/claude-super-powers
claude plugin install <plugin-name>@claude-super-powers
```

To try local changes before publishing them, run `claude plugin marketplace add ./` from the repository root.

## Available plugins

### the-fellowship-of-the-ring

| Agent | Role |
| --- | --- |
| `gandalf` | Leader: receives every request and delegates it, never carrying it out himself |
| `aragorn` | Senior Java and Spring/Spring Boot backend developer |
| `boromir` | Writes the tests and checks that the project builds |
| `legolas` | Reviews security and library vulnerabilities before a commit or push, without editing files |
| `gimli` | Describes the changes, then commits and pushes them, always asking first |
| `bilbo` | Keeper of the project's second brain (an Obsidian vault): the only one of the team who reads it. Never deletes notes, creates or changes them only with your approval, after a push you confirmed or when you ask |

```bash
claude plugin install the-fellowship-of-the-ring@claude-super-powers
```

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
- its dependencies are pinned, with their integrity hashes, in `mcp/package-lock.json`, and installed with `npm ci --ignore-scripts` into the plugin's data folder (`CLAUDE_PLUGIN_DATA`) the first time, and again only when the lock file changes;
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

#### How a change flows

```
request -> gandalf -> bilbo (context) -> quest: aragorn -> boromir -> legolas -> gimli proposes -> you approve -> gimli commits and pushes -> bilbo proposes notes (only after a push) -> you approve -> bilbo writes them
                                                ^            |          |
                                                +--- fix ----+----------+   (at most 3 rounds)
```

- The `quest` workflow (`workflows/quest.js`) runs the development loop. It needs [dynamic workflows](https://code.claude.com/docs/en/workflows.md), which are off by default on the Pro plan: turn them on in `/config`. Without them, Gandalf runs the same sequence one agent at a time.
- If Aragorn finds nothing to change, the quest ends there. Boromir and Legolas check anyway if he lists changed files, or if the quest continues an earlier one on the same request, unless that one ended `approved` or `no_changes` with nothing left open: it can then end `approved`.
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

## Structure

```
.claude-plugin/marketplace.json     # plugin catalog
plugins/<plugin-name>/
├── .claude-plugin/plugin.json      # plugin manifest
├── skills/<skill-name>/SKILL.md    # optional
├── agents/<agent-name>.md          # optional
├── workflows/<workflow-name>.js    # optional
├── hooks/hooks.json                # optional
└── .mcp.json                       # optional
```

Only `plugin.json` goes inside `.claude-plugin/`: the other folders belong in the plugin root.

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
   ```

## Releasing an update

Increase `version` in `plugin.json` and push: if the version does not change, existing installations do not receive the update. Then run:

```bash
claude plugin marketplace update claude-super-powers
claude plugin update <plugin-name>@claude-super-powers
```
