# freehand-herdr

Интеграция Freehand ↔ [Herdr](https://herdr.dev): Freehand становится живым агентом Herdr из **любой**
папки — статус хода в сайдбаре (OSC 7501), восстановление сессии (OSC 7577), и шаблоны агентов-ролей
для делегирования через `hc`.

**Self-contained:** нужны только Freehand и Herdr; провайдер и модели — из собственного конфига
freehand/пользователя.
Интеграция — локальный патч runtime Freehand (модуль `herdr.py` + хуки в `agent.py`); ядро Herdr
парсит протокол generic, правки ядра не нужны.

## Быстрая установка

Нужны: Herdr (`hc` в PATH), Freehand (python-venv, python ≥ 3.11), `python3`, `gh` или `git`.

```sh
curl -fsSL https://raw.githubusercontent.com/oartemios/freehand-herdr/main/install.sh | sh
```

Скрипт сам клонирует репо в `~/.freehand/herdr-integration` (git, без git — tarball через curl)
и применяет интеграцию. Нужны только `curl` или `git` плюс Freehand/Herdr/python3.
Каталог установки переопределяется `FREEHAND_HERDR_HOME`. Для разработки клонируйте репо
куда удобно (например `~/Development/freehand-herdr`) и применяйте изменения локально:
`sh install.sh` из клона.

Вручную из клона:

```sh
git clone https://github.com/oartemios/freehand-herdr.git ~/.freehand/herdr-integration
sh ~/.freehand/herdr-integration/install.sh
```

`install.sh` идемпотентен и ставит всё сам:
- модуль `runtime/herdr.py` и хуки в `runtime/agent.py` (патч применяется, только если хуков ещё нет);
- навык делегирования → `~/.freehand/skills/herdr-live-agents/SKILL.md`;
- лаунчер агентов → `~/.local/bin/fh-agent`;
- шаблоны Herdr `fh`, `fh-implementer`, `fh-reviewer`, `fh-scout`, `fh-verifier` → `~/.config/herdr-core/templates/`;
- примеры конфигов → `~/.config/freehand-herdr/*.example.toml` (существующие конфиги не трогает).

**После `freehand update`** (патч перезаписывается обновлением) и для обновления интеграции —
та же одна команда: `curl -fsSL https://raw.githubusercontent.com/oartemios/freehand-herdr/main/install.sh | sh`
(существующий клон обновляется через `git pull --ff-only`, грязный клон не трогается).

## Настройка (опционально)

По умолчанию ничего настраивать не нужно: агент идёт на **провайдере пользователя по умолчанию**
(`freehand login` / `OPENAI_API_KEY` / конфиг freehand) и его модели по умолчанию. Свои endpoint и
модели — в `~/.config/freehand-herdr/` (примеры ставит install.sh):

`config.toml` — свой openai-compatible endpoint для сабагентов:
```toml
api_base = "https://your-endpoint.example/v1"
key_file = "~/.config/freehand-herdr/api.key"   # chmod 600; или api_key_env = "MY_API_KEY"
```

`roles.toml` — модели ролей:
```toml
[models]
default = "your-default-model"
implementer = "your-strong-model"
reviewer = "your-strong-model"
scout = "your-fast-model"
verifier = "your-fast-model"
```

Профили: `fh-agent --profile NAME` (или `FH_AGENT_PROFILE=NAME`) читает `config-NAME.toml` / `roles-NAME.toml`
вместо базовых файлов. Пример: `config-qwen.toml` + `roles-qwen.toml` — endpoint Qwen; без профиля —
`config.toml`, а если его нет — дефолтный провайдер freehand (например, OpenAI через `freehand login openai`).

Канал через удалённую машину вместо VPN: `via = "ams"` (ssh-хост) в config-профиле — и трафик
провайдера идёт через неё. fh-agent сам доставляет на ту машину `fh-connect-proxy` (stdlib-python,
loopback, только CONNECT на 443), поднимает его и ssh-туннель, и ставит `HTTPS_PROXY` только агенту.
TLS сквозной — ключи на той машине не видны. Пример `config-openai.toml`:

```toml
api_base = "https://api.openai.com/v1"
api_key_env = "OPENAI_API_KEY"
provider = "openai-responses"   # новые модели OpenAI с инструментами требуют /v1/responses
via = "ams"
```

Запуск как обычно: `fh-agent --profile openai ...`. Удалённая машина: linux, python3, ss; root не нужен.

Приоритет модели: `--model` > `FH_AGENT_MODEL` > `roles.toml` (профиля) > дефолт freehand.
Папку агент один раз автоматически доверяет в `~/.freehand/config.json` (явное `untrusted` не перетирает).

## Интерактив

Стандартный вход — `fh-agent`: интерактивная сессия на провайдере из `config.toml` (или дефолтном
провайдере freehand) с моделью `roles.toml default`. Совсем без лаунчера — просто `freehand`.
Отдельные обёртки не нужны.

## Агенты из любого проекта

```sh
hc run --bg --timeout 5 --name <proj>-<pkg> --cwd <repo> fh-scout   # или fh / fh-implementer / fh-reviewer / fh-verifier
hc read <name> --lines 6                                          # дождаться промпта (~2-4 с)
hc send <name> "<задание: scope, пути, как проверять, правила отчёта>"
hc wait --children any --timeout 180
```

- Роли: `fh` — универсальный исполнитель; `fh-implementer` — фикс/фича по плану; `fh-reviewer` —
  read-only ревью; `fh-scout` — read-only разведка; `fh-verifier` — тесты/сборка/линтеры.
- Тело шаблона (правила роли) приходит ребёнку первым сообщением; задание шли отдельно через `hc send`.
- Freehand шлёт OSC-статус нативно: в сайдбаре спиннер и состояние, `hc keep` восстанавливает сессию.
- У Freehand нет песочницы прав: read-only роли держатся на инструкции — работу ребёнка проверяй сам.
- Переопределение модели: `hc run --bg --name dev --cwd <repo> -- fh-agent --model <id>`, затем `hc send dev "<задание>"`.
  Голый ребёнок тоже работает: `hc run --bg --name dev --cwd <repo> -- freehand`.

## Удалённая машина: fh-machine

Подключить SSH-машину к Herdr и поставить на неё fh-agent одной командой — воспроизводимый
сетап удалённых агентов: `hc machine add` → freehand в venv → интеграция → ключи:

```sh
fh-machine <ssh-target>                     # интерактивно: источник ключей + подтверждение плана
fh-machine vps --yes --keys local --smoke   # без вопросов, с дымовым тестом
```

Есть и GUI: мод Herdr `fh-machine` (ставится тем же install.sh в `~/.config/herdr-app/mods/`).
Палитра `Cmd+Shift+P` → «Подключить машину с fh-agent»: форма (таргет, имя, источник ключей,
дымовой тест) → реальный план с машины (`fh-machine --plan`) → кнопка «Подключить».
Каталог с конфигами выбирается системным диалогом; значения ключей мод не видит.

- `<ssh-target>` — всё, что понимает ssh: `vps`, `user@10.0.0.7`, `user@host:2222`, Host из `~/.ssh/config`.
  Имя машины в Herdr — хост из таргета, переопределяется `--name`.
- Зависимости (python3 ≥ 3.11 + venv, patch, curl/git) проверяются и доставляются через `sudo -n`
  на машине или через `--root <ssh-target>`; без того и другого скрипт печатает точную команду для root.
  Версия freehand по умолчанию — как локально (`--fh-version V` переопределяет).
- Ключи — вопрос с вариантами (или флаг `--keys`): `local` — копия из локального
  `~/.config/freehand-herdr` (config + roles + key-файл, путь key_file переписывается на удалённый);
  `path:DIR` — свой каталог; `env:VAR` — ключ остаётся в окружении машины, пишется только config
  с api_key_env; `none` — провайдер freehand по умолчанию. Значения ключей не печатаются и не ходят
  в argv: только scp, права 700/600. Совпадающие файлы не трогаются, перезапись другого конфига —
  с подтверждения.
- `--smoke` — дымовой тест: fh-scout на машине отвечает hostname, экран показывается, агент убирается.
- Идемпотентно: повторный запуск пропускает всё, что уже стоит.

Дальше агенты запускаются как локальные, только с `--on` (адреса удалённых — `<машина>/<имя>`):

```sh
hc run --bg --on vps --name dev --cwd <репо> fh-implementer
hc send vps/dev "<задание>"
hc attach vps/dev               # консоль локально, detach — ctrl+\
```

Так можно разделять сабагентов: лидер и код остаются локально, а агенты, которым нужно жить
на другой машине, запускаются там (`hc run --bg --on <машина> --name dev --cwd <репо> fh-scout`).
Шаблон при `--on` резолвится удалённым ядром — шаблон, агент и ключи провайдера ставятся на той машине;
файлов локальных проектов там нет, задание делай самодостаточным (код — текстом или `hc put`).

Гео-чувствительный провайдер больше не требует удалённого агента: `via` в config-профиле гонит трафик
через ssh-машину без VPN. Так работает `fh-architect` (OpenAI gpt-6.3-astra) — локально, рядом с кодом:
`hc run --bg --name arch fh-architect "<задание>"` (нужен config-openai.toml с `via`, см. выше).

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
| `bin/fh-agent` | лаунчер: провайдер/модели из конфига пользователя, доверие папке |
| `bin/fh-machine` | мастер: подключить SSH-машину к Herdr и поставить на неё fh-agent (ключи безопасно) |
| `mods/fh-machine` | мод Herdr: диалог подключения машины (форма → план → установка) |
| `templates/fh*.md` | шаблоны Herdr: роли на Freehand |
| `SKILL.md` | навык делегирования живым детям Herdr |
| `install.sh` | идемпотентная установка/переapply: одна публичная команда или локально из клона |
| `config.example.toml`, `roles.example.toml` | примеры настройки провайдера и моделей ролей |
| `VERSION`, `build.sh`, `test.sh` | версия, сборка архива релиза, локальные проверки |
| `.github/workflows` | CI (push/PR: Linux+macOS) и Release по тегу `v*` |

## Проверки и релиз

- Локально: `sh test.sh` — синтаксис (python/sh/bash/js/json/toml), версия, no-op моста вне Herdr,
  сборка архива и его состав (== отслеживаемые git файлы), права файлов в архиве.
- CI (`.github/workflows/ci.yml`): push в `main` и PR → `test.sh` на ubuntu + macOS (Intel-образ `macos-15-intel` — без очереди arm64), shellcheck,
  артефакт `dist` (tar.gz + sha256).
- Релиз (`.github/workflows/release.yml`): поднять `VERSION`, закоммитить, затем
  `git tag v$(cat VERSION) && git push origin main --tags`. Тег обязан совпадать с `VERSION`;
  workflow прогоняет проверки и создаёт GitHub Release с `dist/freehand-herdr-<версия>.tar.gz` + `.sha256`.

## Upstream

Патч локальный: `freehand update` перезаписывает runtime, поэтому существует `install.sh`.
Решение о переносе в upstream Freehand — за владельцем.
