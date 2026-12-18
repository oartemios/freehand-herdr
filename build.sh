#!/usr/bin/env sh
# Сборка архива релиза: dist/freehand-herdr-<версия>.tar.gz + .sha256.
# Версия — файл VERSION в корне. Состав — отслеживаемые git файлы (рабочее дерево).
set -eu
cd "$(dirname "$0")"
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "build: нужен git-клон репозитория" >&2; exit 1; }
git ls-files --error-unmatch VERSION >/dev/null 2>&1 || { echo "build: VERSION не отслеживается этим git-репо — нужен клон freehand-herdr" >&2; exit 1; }
VERSION="$(cat VERSION)"
[ -n "$VERSION" ] || { echo "build: пустой VERSION" >&2; exit 1; }
NAME="freehand-herdr-$VERSION"
[ -z "$(git status --porcelain)" ] || echo "build: внимание — незакоммиченные изменения отслеживаемых файлов попадут в архив" >&2
UNTRACKED="$(git ls-files --others --exclude-standard)"
[ -z "$UNTRACKED" ] || printf 'build: внимание — новые файлы НЕ попадут в архив (сначала git add):\n%s\n' "$UNTRACKED" >&2
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/$NAME"
git -c core.quotepath=false ls-files | while IFS= read -r f; do
  mkdir -p "$TMP/$NAME/$(dirname "$f")"
  cp "$f" "$TMP/$NAME/$f"
done
mkdir -p dist
COPYFILE_DISABLE=1 tar -czf "dist/$NAME.tar.gz" -C "$TMP" "$NAME"  # без ._ файлов macOS
if command -v shasum >/dev/null 2>&1; then SHA="shasum -a 256"
elif command -v sha256sum >/dev/null 2>&1; then SHA="sha256sum"
else echo "build: нужны shasum или sha256sum для контрольной суммы" >&2; exit 1; fi
# shellcheck disable=SC2086  # намеренно: "shasum -a 256" — два слова
(cd dist && $SHA "$NAME.tar.gz" > "$NAME.tar.gz.sha256")
echo "готово: dist/$NAME.tar.gz"
cat "dist/$NAME.tar.gz.sha256"
