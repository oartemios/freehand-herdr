#!/usr/bin/env sh
# Проверки интеграции: синтаксис, версия, сборка архива, состав и права файлов в архиве.
# Локально: sh test.sh. В CI запускается на Linux и macOS (.github/workflows/ci.yml).
# Полная установка (install.sh) требует freehand — в CI не проверяется, только сборка.
set -eu
cd "$(dirname "$0")"
say() { printf '\n== %s\n' "$*"; }

say "синтаксис"
python3 -m py_compile herdr.py
for f in install.sh build.sh test.sh; do sh -n "$f"; done
bash -n bin/fh-agent bin/fh-machine
python3 -m py_compile bin/fh-connect-proxy

say "версия"
V="$(cat VERSION)"
[ -n "$V" ] || { echo "test: пустой VERSION" >&2; exit 1; }
printf '%s' "$V" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "test: VERSION '$V' не semver" >&2; exit 1; }

say "мод fh-machine (js/json)"
if command -v node >/dev/null 2>&1; then
  node --input-type=module --check < mods/fh-machine/main.js
else
  echo "test: node не найден — пропускаю проверку main.js" >&2
fi
python3 -m json.tool mods/fh-machine/mod.json >/dev/null
python3 -m json.tool mods/fh-machine/jsconfig.json >/dev/null

say "примеры конфигов (toml)"
python3 - <<'PYEOF'
try:
    import tomllib
except ImportError:
    print("test: python < 3.11 — пропускаю проверку toml")
else:
    for f in ("config.example.toml", "roles.example.toml"):
        with open(f, "rb") as fh:
            tomllib.load(fh)
PYEOF

say "fh-connect-proxy: только CONNECT, только 443, pidfile"
python3 - <<'PYEOF'
import os, signal, socket, subprocess, sys, time
port = 18999
proc = subprocess.Popen([sys.executable, "bin/fh-connect-proxy", str(port)],
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
try:
    for _ in range(50):
        try:
            socket.create_connection(("127.0.0.1", port), timeout=0.2).close()
            break
        except OSError:
            time.sleep(0.1)
    else:
        raise AssertionError("прокси не поднялся")
    def ask(req):
        with socket.create_connection(("127.0.0.1", port), timeout=5) as s:
            s.sendall(req)
            return s.recv(4096)
    assert b"405" in ask(b"GET http://x/ HTTP/1.1\r\nHost: x\r\n\r\n"), "не-CONNECT должен быть 405"
    assert b"403" in ask(b"CONNECT example.com:80 HTTP/1.1\r\n\r\n"), "порт не 443 должен быть 403"
    pid = int(open(f"/tmp/fh-connect-proxy-{port}.pid").read())
    assert pid == proc.pid, "pidfile должен содержать pid прокси"
finally:
    proc.send_signal(signal.SIGTERM)
    proc.wait(timeout=5)
    os.unlink(f"/tmp/fh-connect-proxy-{port}.pid")
PYEOF

say "herdr.py: вне Herdr — no-op, маппинг событий"
HC_TERMINAL_ID='' python3 - <<'PYEOF'
import herdr
b = herdr.HerdrBridge()
assert b.enabled is False
b.status("working"); b.observe("tool_start"); b.resume("freehand --resume x"); b.close()
assert b._last == "working"
b.observe("blocked"); assert b._last == "blocked"
b.status("не-состояние"); assert b._last == "blocked"
PYEOF

say "fh-machine: help и валидация флагов (без ssh/hc)"
bash bin/fh-machine --help | grep -q "fh-machine"
if bash bin/fh-machine --чушь >/dev/null 2>&1; then
  echo "test: неизвестный флаг должен завершаться ошибкой" >&2; exit 1
fi

say "патч agent.py: хуки herdr на месте"
grep -q 'import herdr as _herdr' agent.py.patch
grep -q 'self.herdr = _herdr.HerdrBridge()' agent.py.patch

say "сборка архива"
sh build.sh
NAME="freehand-herdr-$V"
if command -v shasum >/dev/null 2>&1; then (cd dist && shasum -a 256 -c "$NAME.tar.gz.sha256")
else (cd dist && sha256sum -c "$NAME.tar.gz.sha256"); fi
# состав архива == отслеживаемые git файлы
LIST="$(mktemp)"
git -c core.quotepath=false ls-files | sed "s|^|$NAME/|" | sort > "$LIST"
tar -tzf "dist/$NAME.tar.gz" | grep -v '/$' | sort | diff "$LIST" -
rm -f "$LIST"
T="$(mktemp -d)"
tar -xzf "dist/$NAME.tar.gz" -C "$T"
# отдельными командами: цепочка && под set -e не роняет скрипт
[ -x "$T/$NAME/install.sh" ]
[ -x "$T/$NAME/build.sh" ]
[ -x "$T/$NAME/test.sh" ]
[ -x "$T/$NAME/bin/fh-agent" ]
[ -x "$T/$NAME/bin/fh-machine" ]
[ -f "$T/$NAME/herdr.py" ]
[ -f "$T/$NAME/agent.py.patch" ]
rm -rf "$T"

say "OK"
