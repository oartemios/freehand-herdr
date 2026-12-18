# freehand-herdr

Интеграция Freehand ↔ [Herdr](https://herdr.dev): Freehand становится
живым агентом Herdr из **любой** папки — статус хода в сайдбаре (OSC 7501), восстановление сессии (OSC 7577),
и готовые шаблоны агентов-ролей на Freehand для делегирования через `hc`.

Ядро Herdr парсит протокол generic — правки ядра не нужны. Интеграция — локальный патч runtime Freehand:
модуль `herdr.py` + хуки в `agent.py`.

## Быстрая установка

Нужны: Herdr (`hc` в PATH), Freehand (python-venv), `python3`, `gh` или `git`.

```sh
gh repo clone oartemios/freehand-herdr ~/.freehand/herdr-integration
sh ~/.freehand/herdr-integration/apply.sh
```

Без `gh`:

```sh
git clone https://github.com/oartemios/freehand-herdr.git ~/.freehand/herdr-integration
sh ~/.freehand/herdr-integration/apply.sh
```

`apply.sh` идемпотентен и ставит всё сам:
- модуль `runtime/herdr.py` и хуки в `runtime/agent.py` (патч применяется, только если хуков ещё нет);
- навык делегирования → `~/.freehand/skills/herdr-live-agents/SKILL.md`;
- лаунчер агентов → `~/.local/bin/fh-agent`;
- шаблоны Herdr `fh`, `fh-implementer`, `fh-reviewer`, `fh-scout`, `fh-verifier` → `~/.config/herdr-core/templates/`.

**После `freehand update`** (патч перезаписывается обновлением): повтори `sh ~/.freehand/herdr-integration/apply.sh`.
**Обновление интеграции:** `git -C ~/.freehand/herdr-integration pull && sh ~/.freehand/herdr-integration/apply.sh`.

## Агенты из любого проекта

```sh
hc run --bg --timeout 5 --name <proj>-<pkg> --cwd <repo> fh-scout   # или fh / fh-implementer / fh-reviewer / fh-verifier
hc read <name> --lines 6                                          # дождаться промпта (~2-4 с)
hc send <name> "<задание: scope, пути, как проверять, правила отчёта>"
hc wait --children any --timeout 180
```

- Тело шаблона (правила роли) приходит ребёнку первым сообщением; задание шли отдельно через `hc send`.
- Модели по ролям — **только на token-plan**: `fh` / `fh-implementer` / `fh-reviewer` → `deepseek-v4.1-flash-1214`;
  `fh-scout` / `fh-verifier` → `qwen3.8-flash`. Переопределение: `--model <id>` или `FH_AGENT_MODEL`.
- Лаунчер `fh-agent` перед запуском один раз доверяет папку в `~/.freehand/config.json`
  (явное `untrusted` не перетирает) и выбирает провайдер:
  - есть ключ Alibaba token-plan (env `ALIBABA_TOKEN_PLAN_API_KEY` → `~/.local/share/opencode/opencode.db`,
    интеграция `alibaba-token-plan`) → `openai-chat` на token-plan, модель по роли
    (`FH_AGENT_MODEL` переопределяет; endpoint — `FH_AGENT_API_BASE`);
  - ключа нет → **собственный провайдер пользователя**: freehand со своим login / `OPENAI_API_KEY` /
    конфигом; модели ролей не навязываются (можно задать `FH_AGENT_MODEL` или `--model`).
  Шаблоны передают роль флагом `--role`, поэтому у пользователей без token-plan агенты работают
  на их провайдере и модели по умолчанию.
- Freehand шлёт OSC-статус нативно (в отличие от opencode/dev-agent шаблонов), поэтому в сайдбаре
  виден спиннер и состояние, а `hc keep` восстанавливает сессию.
- У Freehand нет песочницы прав: read-only роли (`fh-reviewer`, `fh-scout`, `fh-verifier`) держатся
  на инструкции — работу ребёнка проверяй сам.

## Проверка

```sh
hc run --bg --name fh-smoke --cwd <любая папка> fh-scout
hc get fh-smoke --json        # → status: {app: freehand, state: idle|working}
hc kill fh-smoke && hc rm fh-smoke
```

Запускай Freehand как программу терминала (шаблон или `-- fh-agent`), а не из shell — иначе Herdr видит shell.

## Как это работает

- `ESC ] 7501 ; state=<state>:app=freehand ESC \` — состояния `idle|working|done|blocked|error`
  (хуки: observe→working, submit/finish/interrupted→idle/done/error, start→resume+idle);
- `ESC ] 7577 ; freehand --resume <id> ESC \` — команда восстановления для `hc keep`;
- последовательности идут в controlling terminal, дедуплицируются; вне Herdr (`HC_TERMINAL_ID` пуст) — no-op.

## Нюанс сайдбара (не баг интеграции)

Строка агента в сайдбаре Herdr = `<имя спейса> · <title терминала>`. Сплит панели наследует спейс и cwd
оригинала; `cd` их не меняет (поле `cwd` ядра фиксируется при создании терминала). Нужен другой проект
в сайдбаре — открывай папку как новый спейс (`herdr <dir>`) или выноси вкладку плагином tab-to-space.
Протокол 7501/7577 имени не несёт и повлиять на это не может.

## Состав репозитория

| Файл | Назначение |
| --- | --- |
| `herdr.py` | runtime-модуль Freehand (мост OSC 7501/7577) |
| `agent.py.patch` | хуки в `runtime/agent.py` |
| `bin/fh-agent` | лаунчер агентов: ключ, доверие папке, модель |
| `templates/fh*.md` | шаблоны Herdr: роли на Freehand |
| `SKILL.md` | навык делегирования живым детям Herdr |
| `apply.sh` | идемпотентная установка/переapply всего |

## Upstream

Патч локальный: `freehand update` перезаписывает runtime, поэтому существует `apply.sh`.
Решение о переносе в upstream Freehand — за владельцем.
