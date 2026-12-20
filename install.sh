#!/usr/bin/env sh
# Установка/переapply интеграции Freehand ↔ Herdr. Идемпотентно.
# Одна публичная команда (ставит и обновляет):
#   curl -fsSL https://raw.githubusercontent.com/oartemios/freehand-herdr/main/install.sh | sh
# Локально из клона: sh install.sh (после freehand update — то же самое).
# Режимы: рядом с файлами репо — применяет; иначе сам клонирует/обновляет репо
# в ~/.freehand/herdr-integration (переопределяется FREEHAND_HERDR_HOME) и применяет оттуда.
set -eu
HERE="$(cd "$(dirname "$0")" 2>/dev/null && pwd)" || HERE=""
if [ -z "$HERE" ] || [ ! -f "$HERE/herdr.py" ]; then
  TARGET="${FREEHAND_HERDR_HOME:-$HOME/.freehand/herdr-integration}"
  mkdir -p "$(dirname "$TARGET")"
  if [ -d "$TARGET/.git" ]; then
    git -C "$TARGET" pull --ff-only --quiet || echo "install: pull не удался — применяю локальную копию" >&2
  elif [ -f "$TARGET/install.sh" ]; then
    : # существующая копия без git — применяю как есть
  elif command -v git >/dev/null 2>&1 && git clone --depth 1 --quiet https://github.com/oartemios/freehand-herdr.git "$TARGET"; then
    :
  else
    command -v curl >/dev/null 2>&1 || { echo "install: нужны git или curl" >&2; exit 1; }
    TMP="$(mktemp -d)"
    curl -fsSL https://codeload.github.com/oartemios/freehand-herdr/tar.gz/refs/heads/main | tar -xz -C "$TMP"
    mkdir -p "$TARGET"
    cp -R "$TMP/freehand-herdr-main/." "$TARGET/"
    rm -rf "$TMP"
  fi
  exec sh "$TARGET/install.sh"
fi

FH_PY="$(python3 -c 'import os, shutil; print(os.path.join(os.path.dirname(os.path.realpath(shutil.which("freehand"))), "python3"))')"
FH="$("$FH_PY" -c 'import freehand, pathlib; print(pathlib.Path(freehand.__file__).parent)')"
echo "freehand: $FH"

cp "$HERE/herdr.py" "$FH/runtime/herdr.py"

if grep -q "herdr as _herdr" "$FH/runtime/agent.py"; then
  echo "agent.py: хуки уже на месте"
else
  patch "$FH/runtime/agent.py" < "$HERE/agent.py.patch"
fi
"$FH_PY" -c "import ast, pathlib; ast.parse((pathlib.Path('$FH')/'runtime/agent.py').read_text()); print('agent.py: синтаксис ok')"

mkdir -p ~/.freehand/skills/herdr-live-agents
cp "$HERE/SKILL.md" ~/.freehand/skills/herdr-live-agents/SKILL.md

mkdir -p ~/.local/bin
cp "$HERE/bin/fh-agent" ~/.local/bin/fh-agent
chmod +x ~/.local/bin/fh-agent
cp "$HERE/bin/fh-machine" ~/.local/bin/fh-machine
chmod +x ~/.local/bin/fh-machine
cp "$HERE/bin/fh-connect-proxy" ~/.local/bin/fh-connect-proxy
chmod +x ~/.local/bin/fh-connect-proxy

mkdir -p ~/.config/herdr-core/templates
cp "$HERE"/templates/*.md ~/.config/herdr-core/templates/

# мод Herdr: диалог подключения машины (если Herdr-приложение установлено)
APP_HOME="${HERDR_APP_HOME:-$HOME/.config/herdr-app}"
if command -v herdr-app >/dev/null 2>&1 || [ -d "$APP_HOME" ]; then
  MOD="$APP_HOME/mods/fh-machine"
  mkdir -p "$MOD"
  cp "$HERE"/mods/fh-machine/mod.json "$HERE"/mods/fh-machine/main.js "$HERE"/mods/fh-machine/jsconfig.json "$MOD"/
  [ ! -f "$HERE/mods/fh-machine/gpui-kit.d.ts" ] || cp "$HERE/mods/fh-machine/gpui-kit.d.ts" "$MOD/"
  if command -v herdr-app >/dev/null 2>&1; then herdr-app check "$MOD"; fi
fi

mkdir -p ~/.config/freehand-herdr
chmod 700 ~/.config/freehand-herdr
for ex in config roles; do
  if [ ! -e ~/.config/freehand-herdr/$ex.example.toml ]; then
    cp "$HERE/$ex.example.toml" ~/.config/freehand-herdr/$ex.example.toml
  fi
done

echo "готово: модуль+хуки, скилл, ~/.local/bin/fh-agent + fh-machine + fh-connect-proxy, шаблоны fh*, мод fh-machine, примеры конфигов"
echo "проверка: hc run --bg --name fh-smoke --cwd <папка> fh-scout; hc get fh-smoke --json -> status {app:freehand}"
