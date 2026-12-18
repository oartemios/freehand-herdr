#!/usr/bin/env bash
# Установка/переapply глобальной интеграции Freehand ↔ Herdr. Идемпотентно.
# Запускать после `freehand update` или на свежей установке:  sh apply.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"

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

mkdir -p ~/.config/herdr-core/templates
cp "$HERE"/templates/*.md ~/.config/herdr-core/templates/

mkdir -p ~/.config/freehand-herdr
chmod 700 ~/.config/freehand-herdr
for ex in config roles; do
  if [ ! -e ~/.config/freehand-herdr/$ex.example.toml ]; then
    cp "$HERE/$ex.example.toml" ~/.config/freehand-herdr/$ex.example.toml
  fi
done

echo "готово: модуль+хуки, скилл, ~/.local/bin/fh-agent, шаблоны fh*"
echo "проверка: hc run --bg --name fh-smoke --cwd <папка> fh-scout; hc get fh-smoke --json -> status {app:freehand}"
