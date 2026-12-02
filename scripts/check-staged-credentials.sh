#!/bin/sh
#
# Refuse a commit that would put a credential into git history.
#
# .gitignore already keeps conf/Configuration.toml and *.pem out of the index,
# but an ignore rule only covers the file it names. A credential pasted into a
# doc, a log excerpt quoted in TROUBLESHOOTING.md, a fixture built from a real
# request, or a `git add -f` all walk straight past it. Once such a commit is
# pushed the value is public for good, so this checks the content rather than
# the filename.
#
# Install it as the pre-commit hook (hooks are per-clone and are not themselves
# committed, so every clone has to do this once):
#
#     scripts/check-staged-credentials.sh --install
#
# Run it by hand over what is currently staged:
#
#     scripts/check-staged-credentials.sh
#
# It reads the live values out of conf/Configuration.toml at run time and never
# stores one, so this file is safe to commit.

set -eu

root=$(git rev-parse --show-toplevel)
cd "$root"

if [ "${1:-}" = "--install" ]; then
    hook="$(git rev-parse --git-path hooks)/pre-commit"
    if [ -e "$hook" ] && ! grep -q 'check-staged-credentials' "$hook" 2>/dev/null; then
        printf 'a pre-commit hook already exists and is not this one:\n  %s\n' "$hook" >&2
        printf 'add this line to it yourself:\n  scripts/check-staged-credentials.sh\n' >&2
        exit 1
    fi
    mkdir -p "$(dirname "$hook")"
    printf '#!/bin/sh\nexec "$(git rev-parse --show-toplevel)/scripts/check-staged-credentials.sh"\n' > "$hook"
    chmod +x "$hook"
    printf 'installed %s\n' "$hook"
    exit 0
fi

staged=$(git diff --cached --name-only --diff-filter=ACMR)
if [ -z "$staged" ]; then
    exit 0
fi

# the staged content, which is what actually gets committed -- not the working
# tree, which may differ from it
content=$(git diff --cached --diff-filter=ACMR)
status=0

fail() {
    if [ "$status" -eq 0 ]; then
        printf '\ncommit refused: staged content contains a credential.\n\n' >&2
    fi
    printf '  %s\n' "$1" >&2
    status=1
}

# 1. the exact values this clone is configured with. Reading them here rather
#    than hard coding them is the whole point: the check follows a rotated key,
#    and this script stays safe to commit.
config="conf/Configuration.toml"
if [ -f "$config" ]; then
    # every quoted value in the file except the ones that are not secret
    values=$(sed -n 's/^[[:space:]]*\([A-Za-z_][A-Za-z0-9_]*\)[[:space:]]*=[[:space:]]*"\([^"]\{8,\}\)".*/\1=\2/p' "$config")
    for pair in $values; do
        name=${pair%%=*}
        value=${pair#*=}
        case "$name" in
            base_url|stream_url|private_key_path|keytype) continue ;;
        esac
        case "$value" in
            *aaaaaaaa-bbbb-cccc-dddd-*) continue ;;
        esac
        if printf '%s' "$content" | grep -qF -- "$value"; then
            fail "the value of $name from $config appears in the diff"
        fi
    done
fi

# 2. a private key, whatever it is called. The *.pem rule misses key.txt.
#    The marker has to be alone on its line: a doc that explains what a PEM
#    looks like mentions the marker mid sentence, and that is not a key.
if printf '%s' "$content" | grep -qE '^\+-----BEGIN [A-Z ]*PRIVATE KEY-----[[:space:]]*$'; then
    fail "a PEM private key block appears in the diff"
fi

# 3. a credential shaped line carrying something that is not a placeholder.
#    This is what catches a pasted log excerpt from a key this clone no longer
#    has configured.
#
#    The value has to be quoted, or follow a header colon, and be long enough
#    to be a real one. Matching the marker alone gave false positives that
#    matter, because a guard that cries wolf gets bypassed: prose about
#    `KALSHI-ACCESS-KEY: ...`, a redacted `<key>`, and the line
#    `key_id = _configuration_entry(credentials, "key_id", path)` in
#    src/Utility.jl are all legitimate. Project.toml is also full of real
#    dependency UUIDs, which is why nothing here scans for a bare UUID.
value='[A-Za-z0-9+/=_-]{16,}'
suspect=$(printf '%s' "$content" | grep -E '^\+' \
    | grep -oE \
        -e "KALSHI-ACCESS-(KEY|SIGNATURE):[[:space:]]*\"?${value}" \
        -e "\"KALSHI-ACCESS-(KEY|SIGNATURE)\"[[:space:]]*=>[[:space:]]*\"${value}\"" \
        -e "key_id[[:space:]]*=[[:space:]]*\"${value}\"" \
        -e "\"key_id\"[[:space:]]*=>[[:space:]]*\"${value}\"" \
    | grep -viE 'aaaaaaaa-bbbb-cccc-dddd-|EXAMPLE|test-key-id' \
    || true)
if [ -n "$suspect" ]; then
    fail "a credential shaped line has a value that is not a placeholder:"
    printf '%s\n' "$suspect" | sed 's/^/      /' >&2
fi

if [ "$status" -ne 0 ]; then
    printf '\nReplace the value with a placeholder. If it really is already\n' >&2
    printf 'public and you mean to commit it: git commit --no-verify\n\n' >&2
fi

exit "$status"
