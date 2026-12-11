#!/usr/bin/env bash
# Bootstrap only: never replace an existing Journal signing key.
# --gh restores secrets only for the existing verified production certificate.
set -euo pipefail
set +x
umask 077

OUT_DIR="${OUT_DIR:-$HOME/journal-signing}"
KEYSTORE="$OUT_DIR/journal-release.jks"
PASS_FILE="$OUT_DIR/keystore.password"
B64_FILE="$OUT_DIR/keystore.base64"
ALIAS=journal
REPO=eugggeneee/journal

if [[ $# -gt 1 || ( $# -eq 1 && "$1" != --gh ) ]]; then
  echo 'Использование: make-keystore.sh [--gh]' >&2
  exit 2
fi
command -v keytool >/dev/null || { echo 'Не найден keytool (требуется JDK 17+).' >&2; exit 1; }
command -v openssl >/dev/null || { echo 'Не найден openssl.' >&2; exit 1; }
if [[ "${1:-}" == --gh ]]; then
  command -v gh >/dev/null || { echo 'Не найден gh.' >&2; exit 1; }
  EXPECTED_CERT=ee7b10435966fb6bfc490dad3a22b906c06ad8d4fe05901e53071e3f516c8677
  if [[ ! -f "$KEYSTORE" || ! -f "$PASS_FILE" || -L "$KEYSTORE" || -L "$PASS_FILE" ]]; then
    echo 'Для --gh нужны действующий ключ Journal и файл его пароля в OUT_DIR.' >&2
    exit 1
  fi
  CERT="$(keytool -exportcert -keystore "$KEYSTORE" -alias "$ALIAS" \
    -storepass:file "$PASS_FILE" | openssl dgst -sha256 -r | awk '{print tolower($1)}')"
  if [[ "$CERT" != "$EXPECTED_CERT" ]]; then
    echo 'Отпечаток ключа не совпадает с текущей линией Journal. Секреты не изменены.' >&2
    exit 1
  fi
  base64 < "$KEYSTORE" | tr -d '\n' | gh secret set ANDROID_KEYSTORE_BASE64 --repo "$REPO"
  gh secret set ANDROID_KEYSTORE_PASSWORD --repo "$REPO" < "$PASS_FILE"
  gh secret set ANDROID_KEY_PASSWORD --repo "$REPO" < "$PASS_FILE"
  printf '%s' "$ALIAS" | gh secret set ANDROID_KEY_ALIAS --repo "$REPO"
  echo 'Секреты существующей линии Journal записаны в репозиторий.'
  exit 0
fi

mkdir -p -m 700 -- "$OUT_DIR"
for file in "$KEYSTORE" "$PASS_FILE" "$B64_FILE"; do
  if [[ -e "$file" || -L "$file" ]]; then
    echo "Файл уже существует: $file. Не заменяйте действующий ключ Journal." >&2
    exit 1
  fi
done

STAGE="$(mktemp -d "$OUT_DIR/.journal-signing.XXXXXX")"
trap 'rm -rf -- "$STAGE"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
openssl rand -hex 24 > "$STAGE/password"
keytool -genkeypair \
  -keystore "$STAGE/key" -storetype PKCS12 \
  -alias "$ALIAS" -keyalg RSA -keysize 4096 -validity 36500 \
  -storepass:file "$STAGE/password" -keypass:file "$STAGE/password" \
  -dname 'CN=Journal, OU=Journal, O=Journal, C=BY' >/dev/null
base64 < "$STAGE/key" | tr -d '\n' > "$STAGE/base64"

# No overwrite, including concurrent invocations. Persist the password first so
# a partially interrupted bootstrap never leaves the key without its password.
ln -- "$STAGE/password" "$PASS_FILE"
ln -- "$STAGE/key" "$KEYSTORE"
ln -- "$STAGE/base64" "$B64_FILE"

printf 'Ключ: %s\nПароль: %s\nBase64: %s\n' "$KEYSTORE" "$PASS_FILE" "$B64_FILE"
echo 'Перенесите пароль и резервную копию ключа в защищённое хранилище. Не печатайте их содержимое.'
echo 'Новый ключ не подходит для обновления уже установленных сборок Journal.'
