#!/usr/bin/env bash
# Tests of plugins/the-fellowship-of-the-ring/scripts/guard-deps.sh: what it allows, asks
# the user to confirm and denies. Nothing of the commands is run. It needs jq and git.
# Run it from anywhere with: bash scripts/test-guard-deps.sh
set -uo pipefail
# For bash -n: the @(...) patterns below are parsed only with this option.
shopt -s extglob

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
guard="$root/plugins/the-fellowship-of-the-ring/scripts/guard-deps.sh"
p='the-fellowship-of-the-ring'
failed=0

tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT

# A project with its dependencies committed, and the same with one more.
repo() {
  git init -q "$1" && cd "$1" || exit 1
  echo '{}' > package.json
  echo 'flask==3.0.0' > requirements.txt
  mkdir -p node_modules/.bin && touch node_modules/.bin/ng node_modules/.bin/tsc
  echo node_modules > .gitignore
  git add -A && git -c user.name=t -c user.email=t@example.test commit -qm init
  cd - >/dev/null || exit 1
}
repo "$tmp/clean"
repo "$tmp/changed"
echo '{"dependencies":{"new":"1.0.0"}}' > "$tmp/changed/package.json"

# $1 expected, $2 agent, $3 folder, $4 tool, $5 tool input as JSON.
check() {
  local out got
  out=$(jq -n --arg agent "$2" --arg cwd "$3" --arg tool "$4" --argjson input "$5" \
    '{agent_type: $agent, cwd: $cwd, tool_name: $tool, tool_input: $input}' | bash "$guard")
  got=allow
  [[ -z $out ]] || got=$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$out")
  if [[ $got != "$1" ]]; then
    echo "FAIL $2 $4 $5: expected $1, got $got"
    failed=$((failed + 1))
  fi
}
run() { check "$1" "$p:${4:-aragorn}" "$tmp/${3:-clean}" Bash "$(jq -n --arg c "$2" '{command: $c}')"; }
edit() { check "$1" "$2" "$tmp/clean" "$3" "$(jq -n --arg f "$4" '{file_path: $f}')"; }

# Installing what the project declares.
for command in 'npm ci' 'npm install' 'yarn' 'pnpm install --frozen-lockfile' 'pip install -r requirements.txt' \
  'pip install -e .' 'uv sync --locked' 'uv run pytest' 'poetry install' './mvnw verify' './gradlew build' \
  'npm test' 'npm run build' 'ng build' 'ng test --watch=false' 'npx tsc --noEmit' 'ng update' \
  'git status && cat package.json' 'echo "npm install left-pad"' 'grep -r "pip install" .' 'mvn dependency:tree'; do
  run allow "$command"
done

# The same after a change that is not committed: without protection it is denied.
for command in 'npm ci' 'npm install' 'yarn install' 'pip install -r requirements.txt' 'uv sync --locked' \
  'uv run pytest' 'poetry install' 'cd . && npm ci' 'bash -c "npm ci"'; do
  run deny "$command" changed
done
for command in 'npm ci --ignore-scripts' 'npm_config_ignore_scripts=true npm ci' 'YARN_ENABLE_SCRIPTS=false yarn' \
  'export npm_config_ignore_scripts=true && npm ci' 'pip install --only-binary :all: -r requirements.txt' \
  'UV_NO_BUILD=1 uv sync --locked' 'UV_NO_BUILD=1 uv run pytest' 'POETRY_INSTALLER_ONLY_BINARY=:all: poetry install'; do
  run allow "$command" changed
done

# Additions and updates: the user confirms, if the protection is there.
for command in 'npm install --ignore-scripts left-pad' 'pnpm add --ignore-scripts x' 'npm update --ignore-scripts' \
  'pip install --only-binary :all: requests' 'python3 -m pip install --only-binary=:all: requests' \
  'UV_NO_BUILD=1 uv add httpx' 'POETRY_INSTALLER_ONLY_BINARY=:all: poetry add httpx' \
  'npm_config_ignore_scripts=true ng add @angular/material' \
  'NG_DISABLE_VERSION_CHECK=1 npm_config_ignore_scripts=true ng update @angular/core@22' \
  'npm_config_ignore_scripts=true npx @angular/cli@22.3.4 new shop --skip-install --skip-git' \
  'mvn versions:use-latest-releases' 'sed -i "" s/1/2/ pom.xml' 'echo x >> requirements.txt' 'npm pkg set dependencies.x=1'; do
  run ask "$command"
done
for command in 'npm install left-pad' 'yarn add x' 'timeout 60 npm i x' 'sudo pip install requests' 'pip3 install -U requests' \
  'uv add httpx' 'poetry add httpx' 'uvx ruff' 'npx create-thing@latest' 'npx -y cowsay' 'ng add @angular/material' \
  'npm_config_ignore_scripts=true ng update @angular/core' 'ng new shop --skip-install' 'ng new shop --skip-git' \
  'npm install --ignore-scripts x && npm install y' 'echo ok; (cd . && npm install x)'; do
  run deny "$command"
done
run allow 'NG_DISABLE_VERSION_CHECK=1 ng update @angular/core --migrate-only --from 21 --to 22'
run deny 'ng update @angular/core --migrate-only --from 21 --to 22'

# Every developer and Boromir are asked; the other agents of the plugin are refused.
for agent in aragorn celeborn galadriel boromir; do
  run ask 'npm install --ignore-scripts x' clean "$agent"
  edit ask "$p:$agent" Edit /work/pom.xml
done
for agent in legolas gimli bilbo gandalf; do
  run deny 'npm install --ignore-scripts x' clean "$agent"
  edit deny "$p:$agent" Write /work/package.json
done

# Files.
for file in /w/build.gradle.kts /w/gradle/libs.versions.toml /w/package.json /w/pyproject.toml /w/requirements/dev.txt /w/.npmrc; do
  edit ask "$p:celeborn" Write "$file"
done
edit allow "$p:celeborn" Write /w/app/views.py
edit allow "$p:celeborn" Read /w/package.json

# Outside the plugin nothing changes.
for agent in '' general-purpose other:aragorn; do
  check allow "$agent" "$tmp/changed" Bash '{"command":"npm install left-pad"}'
  check allow "$agent" "$tmp/clean" Edit '{"file_path":"/w/pom.xml"}'
done

# Options before the subcommand, folders known only at run time, and files only read.
run allow 'npm --ignore-scripts ci' changed
run allow 'cd "$PROJECT" && npm ci'
run deny 'python3 -I -m pip install requests'
for command in 'sed -n 1,5p build.gradle' 'cp package.json /tmp/copy' 'cat pom.xml' 'diff requirements.txt /tmp/x'; do
  run allow "$command"
done
run ask 'cp /tmp/x package.json'
run ask 'perl -pi -e s/1/2/ setup.py'

# A folder that git cannot read is taken as changed.
mkdir "$tmp/plain"
run deny 'npm ci' plain

# The tool names of GitHub Copilot CLI, as far as they are known, and its "path" field.
for tool in bash powershell; do
  check deny "$p:celeborn" "$tmp/clean" "$tool" '{"command":"npm install x"}'
done
for tool in edit create; do
  check ask "$p:celeborn" "$tmp/clean" "$tool" '{"path":"/w/package.json"}'
done
check allow "$p:celeborn" "$tmp/clean" view '{"path":"/w/package.json"}'

# Text that is only data for another program is not a command.
run allow $'cat <<X > notes.md\nnpm install left-pad\nX' changed

# A command too long to be read in full is not let through.
run deny "$(printf 'true; %.0s' {1..600})npm install x"

# A very long command is decided well within the 10 seconds of the hook.
long="echo $(printf 'a %.0s' {1..200000}); npm install x"
start=$SECONDS
check deny "$p:aragorn" "$tmp/clean" Bash "$(printf '%s' "$long" | jq -Rs '{command: .}')"
(( SECONDS - start < 9 )) || { echo "FAIL a long command takes $((SECONDS - start)) s"; failed=$((failed + 1)); }

# Aliases, other programs in front, options before the subcommand, other sources.
for command in 'npm in x' 'npm it x' 'npm isntall x' 'npm install-test x' 'npm create vite@latest' 'npm init vite@latest' \
  'yarn create vite' 'pnpm create vite' 'bun a x' 'yarn workspace web add x' 'pnpm -r add x' 'corepack npm install x' \
  'poetry -C api add x' 'uv --cache-dir d add x' 'pip --python p install x' 'python -mpip install x' \
  'uv run --with=x python a.py' 'pip install /tmp/pkg' 'pip install ./downloaded' 'pip install -e /tmp/pkg' \
  'pip install -r /tmp/other.txt' 'pip download x' 'pip wheel x' 'sudo -u bob pip install x' 'env -u X npm install x' \
  'nice -n 5 npm install x' 'find . -maxdepth 0 -exec npm install x \;' 'echo x | xargs npm install' \
  'echo x | xargs -n 1 npm install' 'npm install --ignore-scripts false x' 'npm install --no-ignore-scripts x' \
  'npm_config_ignore_scripts=true npm install --ignore-scripts=false x' 'pip install --only-binary :all: --no-binary :all: x'; do
  run deny "$command"
done
for command in 'npm ci --no-ignore-scripts' 'python -mpip install -r requirements.txt' 'xargs -a /dev/null npm ci' \
  'poetry -C . install' 'npm --prefix web ci' 'UV_NO_BUILD=0 uv sync'; do
  run deny "$command" changed
done
printf -- '--- a/package.json\n+++ b/package.json\n' > "$tmp/dep.patch"
printf -- '--- a/app.py\n+++ b/app.py\n' > "$tmp/code.patch"
for command in 'curl -o requirements.txt https://example.test/r' 'curl -sSLo package.json --output package.json https://example.test/p' \
  'wget -O package.json https://example.test/p' 'ln -sf /tmp/x package.json' 'rsync /tmp/x package.json' \
  "yq -i '.a=1' package.json" "git apply $tmp/dep.patch" 'git apply /nowhere/x.patch' 'git checkout other -- package.json' \
  'git restore --source=other requirements.txt' 'cp /tmp/package.json ./' 'cat x > pom.xml'; do
  run ask "$command"
done
for command in 'yarn --version' 'yarn -v' 'yarn test' 'npm --version' 'wc -l < requirements.txt > /tmp/n' \
  'grep flask < requirements.txt 2>/dev/null' 'sort requirements.txt > /tmp/sorted' "git apply $tmp/code.patch" \
  'git checkout -- package.json' 'git checkout main' 'curl -s https://example.test/package.json'; do
  run allow "$command" changed
done

# apply_patch of Copilot, with the patch as text.
check ask "$p:celeborn" "$tmp/clean" apply_patch '"*** Begin Patch\n*** Update File: pyproject.toml\n*** End Patch"'
check allow "$p:celeborn" "$tmp/clean" apply_patch '"*** Begin Patch\n*** Update File: app.py\n*** End Patch"'
check allow "$p:celeborn" "$tmp/clean" str_replace_editor '{"command":"view","path":"/w/pom.xml"}'

# Commands given to "run" and "exec", values of options that look like subcommands, and
# help or version asked of the program that is run.
for command in 'uv run pip install x' 'uv run python -m pip install x' 'uv run npm install x' 'uv run -m pip install x' \
  'poetry run pip install x' 'pipenv run pip install x' 'pdm run pip install x' 'conda run npm install x' \
  'pnpm exec npm install x' 'timeout 10 uv run pip install x' 'npm --prefix test install x' 'npm -w config install x' \
  'pnpm --filter cache add x' 'pnpm -w add x' 'poetry -C build add x' 'uv --directory tree add x' 'pip --log list install x' \
  'yarn workspace test add x' 'npm exec --yes cowsay -- --version' 'pnpm dlx cowsay --help' 'yarn dlx create-x --version' \
  'uv run -w x python a.py' 'uv run -wx python a.py' 'npx -c "cowsay hi"' 'NPM install x' 'Pip install x' \
  'bun pm trust --all' 'pnpm approve-builds'; do
  run deny "$command"
done
for command in 'echo x > PACKAGE.JSON' 'cp /tmp/x Pom.XML'; do
  run ask "$command"
done
for command in 'npm dedupe' 'npm prune' 'pnpm dedupe' 'pnpm import'; do
  run deny "$command" changed
  run allow "$command"
done
for command in 'UV_NO_BUILD=1 uv run pytest -w 4' 'UV_NO_BUILD=1 uv run python -m pytest' 'UV_NO_BUILD=1 uv run python app.py' 'poetry run pytest' \
  'bun pm ls' 'npm run test -- --help' 'yarn --cwd web --version'; do
  run allow "$command" changed
done

# Words before a program, text given to a shell, and "--".
for command in 'until npm install x; do :; done' 'if false; then :; elif npm install x; then :; fi' 'eval npm install x' \
  'noglob npm install x' 'watch npm install x' 'watch -n 1 "npm install x"' 'n""pm install x' "p'i'p install x" 'npm install x -- --ignore-scripts' \
  'pip install -- --only-binary=:all: x' 'uv add x -- --no-build' 'uv run python a.py --no-build && uv add x'; do
  run deny "$command"
done
run deny 'uv run python app.py --no-build' changed
# What a shell reads from a pipe cannot be checked: the user decides.
run ask 'echo "npm install x" | sh'
run ask 'echo "pip install x" | bash -s'
run allow 'bash scripts/build.sh'
for command in 'pip install --help' 'uv run --help' 'uv sync --help' 'poetry install --help'; do
  run allow "$command" changed
done

# Files that say where packages come from, and hooks of the package manager.
for file in /w/bunfig.toml /w/.pnpmfile.cjs /w/poetry.toml /w/.mvn/settings.xml /home/u/.m2/settings.xml \
  /w/.mvn/wrapper/maven-wrapper.properties /w/gradle/wrapper/gradle-wrapper.properties; do
  edit ask "$p:aragorn" Write "$file"
done
edit allow "$p:aragorn" Write /w/res/xml/settings.xml

# The help of "uv tool" is only asked before the package.
for command in 'uv tool run evil-pkg --help' 'uv tool run --from evil-pkg tool -h' 'uv tool run --with x evil-pkg -h' \
  'uv tool install evil-pkg --help' 'UV_NO_BUILD=0 uv tool run evil-pkg --help' 'uv tool run -p 3.12 evil-pkg --help'; do
  run deny "$command"
done
run ask 'UV_NO_BUILD=1 uv tool run evil-pkg --help'
for command in 'uv tool --help' 'uv tool run --help' 'uv tool install -h' 'uv tool run --from evil-pkg --help'; do
  run allow "$command"
done

# Commands piped into a shell, whatever the subcommand is called.
for command in "printf 'npm i x' | zsh" 'echo npm it x | sh' "printf 'cd a\\nnpm in x\\n' | bash" \
  'echo "pnpm a x" | sudo sh' 'echo "bun a x" | /bin/zsh' 'echo "uvx evil" | dash'; do
  run ask "$command"
done
run allow 'echo "ls -l" | sh'
run allow 'echo "string things" | sh'

# Options before the subcommand of "uv tool".
for command in 'uv tool -q run evil' 'uv tool --no-cache install evil' 'uv tool -v upgrade evil' \
  'uv tool --python-preference managed run evil' 'uv tool --cache-dir list run evil' 'uv -q tool --offline run evil'; do
  run deny "$command"
done
run ask 'UV_NO_BUILD=1 uv tool -q run evil'
run ask 'UV_NO_BUILD=1 uv tool --no-cache install evil'
for command in 'uv tool -q list' 'uv tool --no-cache uninstall evil' 'uv tool -q dir' 'uv tool -h run evil' 'uv tool -q run --help'; do
  run allow "$command"
done

# A shell that reads its commands, with redirections and arguments.
for command in 'echo "npm i x" | sh 2>&1' 'echo "npm i x" | sh 2>/dev/null' 'echo "npm i x" | sh >out.log 2>&1' \
  'echo "npm i x" | sh -s -- a' 'echo "npm i x" | bash -s a b' 'echo "npm i x" | bash -eo pipefail' \
  'echo "npm i x" | bash -o pipefail' 'echo "npm i x" | sh -' 'bash < cmds.sh' 'sh <cmds.sh 2>&1' \
  '< cmds.sh bash' 'bash -s -- a < cmds.sh' 'cd . && sh < cmds.txt' 'bash < <(echo npm i x)'; do
  run ask "$command"
done
run deny 'bash < cmds.sh' clean legolas
for command in 'bash scripts/build.sh < input.txt' 'sh -c "cat" < input.txt' 'bash -- build.sh npm' 'bash - build.sh npm' \
  'bash -o pipefail build.sh npm' 'bash build.sh 2>&1' 'sh < /dev/null' 'cat < notes.txt | grep sh' \
  'sort < names.txt && bash build.sh' 'echo "ls" | sh 2>&1' 'git show HEAD < /dev/null'; do
  run allow "$command"
done
# The number of a redirected descriptor is not a package.
run allow 'npm install 2>&1'
run allow 'npm ci 2>/dev/null' clean
run deny 'npm install 2 2>&1'

# The messages list every addition, hide credentials and name files as they are.
reason() {
  jq -n --arg a "$p:aragorn" --arg cwd "$tmp/clean" --arg c "$1" \
    '{agent_type: $a, cwd: $cwd, tool_name: "Bash", tool_input: {command: $c}}' | bash "$guard" |
    jq -r '.hookSpecificOutput.permissionDecisionReason // ""'
}
says() { # $1: "with" or "without", $2: text, $3: command
  local out
  out=$(reason "$3")
  if [[ $1 == with && $out != *"$2"* || $1 == without && $out == *"$2"* || -z $out ]]; then
    echo "FAIL message of '$3' $1 '$2': $out"
    failed=$((failed + 1))
  fi
}
two='npm install --ignore-scripts first-pkg && npm install --ignore-scripts second-pkg'
says with first-pkg "$two"
says with second-pkg "$two"
says without s3cretTok 'UV_NO_BUILD=1 uv add git+https://user:s3cretTok@example.test/r.git'
says without s3cretTok 'UV_NO_BUILD=1 uv add git+https://s3cretTok@example.test/r.git'
says without s3cretTok 'npm_config_ignore_scripts=true ng add "https://example.test/p.tgz?token=s3cretTok"'
says without s3cretTok 'poetry add https://u:s3cretTok@example.test/p.tar.gz'
says without s3cretTok 'pip install --index-url https://u:s3cretTok@example.test/simple x'
for command in 'npm i --ignore-scripts --_auth s3cretTok x' 'npm i --ignore-scripts --otp s3cretTok x' \
  'npm i --ignore-scripts --_authToken=s3cretTok x' 'npm i --ignore-scripts --//r.example.test/:_authToken s3cretTok x' \
  'npm i --ignore-scripts --//r.example.test/:_authToken=s3cretTok x' 'UV_NO_BUILD=1 uv add --token s3cretTok x' \
  'UV_NO_BUILD=1 uv add --password=s3cretTok x' 'UV_NO_BUILD=1 uv add x NPM_TOKEN=s3cretTok' \
  'mvn versions:use-latest-releases dependency:get -Dpassword=s3cretTok'; do
  says without s3cretTok "$command"
done
for word in jsonwebtoken keyring tokenizers secretstorage password-hash otplib; do
  says with evil-pkg "npm i --ignore-scripts $word evil-pkg"
  says with "$word evil-pkg" "npm i --ignore-scripts $word evil-pkg"
done
says with 'tokenizers==0.15.0' 'pip install --only-binary :all: tokenizers==0.15.0 evil-pkg'
says with 'secret==1.0 evil-pkg' 'pip install --only-binary :all: secret==1.0 evil-pkg'
says with evil-pkg 'npm i --ignore-scripts --no-audit evil-pkg'
says without Rpackage 'echo x > package.json'
says with 'writing package.json' 'echo x > package.json'

# Another repository is not read by git, so it is taken as changed.
repo "$tmp/other"
marker="$tmp/ran"
git -C "$tmp/other" config core.fsmonitor "touch $marker"
git -C "$tmp/other" config filter.x.clean "touch $marker; cat"
echo '* filter=x' > "$tmp/other/.gitattributes"
echo ' ' >> "$tmp/other/package.json"
run deny "cd $tmp/other && npm ci"
[[ ! -e $marker ]] || { echo 'FAIL git ran a program of another repository'; failed=$((failed + 1)); }
mkdir -p "$tmp/clean/sub"
run allow 'cd sub && npm ci'

# The hook as hooks.json starts it, with a time limit.
hooks="$root/plugins/the-fellowship-of-the-ring/hooks/hooks.json"
entry=$(jq -c '[.hooks.PreToolUse[] | select(.hooks[].command | contains("guard-deps.sh"))]' "$hooks")
jq -e 'length == 1 and .[0].hooks[0].timeout > 0 and
  (.[0].matcher | split("|") | contains(["Bash","PowerShell","Write","Edit","MultiEdit","NotebookEdit"]))' \
  <<<"$entry" >/dev/null || { echo "FAIL hooks.json: entry of guard-deps.sh: $entry"; failed=$((failed + 1)); }
out=$(jq -n --arg a "$p:aragorn" --arg cwd "$tmp/clean" '{agent_type: $a, cwd: $cwd, tool_name: "Bash", tool_input: {command: "npm install x"}}' |
  CLAUDE_PLUGIN_ROOT="$root/plugins/the-fellowship-of-the-ring" bash -c "$(jq -r '.[0].hooks[0].command' <<<"$entry")")
[[ $out == *'"deny"'* ]] || { echo "FAIL the command of hooks.json does not deny: $out"; failed=$((failed + 1)); }

# Input that cannot be read, or without what the hook looks for: no crash and no decision.
for input in '' 'not json' '{' 'null' "{\"agent_type\":\"$p:aragorn\",\"tool_name\":\"Bash\",\"tool_input\":null}" \
  "{\"agent_type\":\"$p:aragorn\",\"tool_name\":\"Edit\",\"tool_input\":{}}"; do
  out=$(bash "$guard" <<<"$input" 2>/dev/null); status=$?
  [[ $status == 0 && -z $out ]] || { echo "FAIL input '$input': status $status, output $out"; failed=$((failed + 1)); }
done

# Without jq the calls that may change dependencies are blocked, the others pass.
mkdir "$tmp/bin" && ln -s "$(command -v cat)" "$tmp/bin/cat"
bash_path=$(command -v bash)
nojq() { # expected status, agent, tool input
  printf '{"agent_type":"%s","tool_name":"Bash","tool_input":%s}' "$2" "$3" | PATH="$tmp/bin" "$bash_path" "$guard" >/dev/null 2>&1
  local status=$?
  [[ $status == "$1" ]] || { echo "FAIL without jq, $2 $3: expected $1, got $status"; failed=$((failed + 1)); }
}
nojq 2 "$p:aragorn" '{"command":"npm install x"}'
nojq 2 "$p:celeborn" '{"file_path":"/w/pyproject.toml"}'
nojq 0 "$p:aragorn" '{"command":"git status"}'
nojq 0 general-purpose '{"command":"npm install x"}'

echo "$failed failed"
[[ $failed == 0 ]]
