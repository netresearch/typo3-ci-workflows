#!/usr/bin/env bash
#
# Checks that the bootstrap stub can install the runner on a host whose PHP a
# dev dependency does not allow. The stub ran a plain `composer install` with
# the host PHP before it read any option, so on a host newer than a dependency's
# PHP cap the install failed and `-p` or `-s composerUpdate` never took effect.
#
# Real composer, offline: packagist is disabled and both packages come from path
# repositories. One caps PHP below every supported host; the other stands in for
# netresearch/typo3-ci-workflows and ships a runner that prints its arguments.
#
# Usage: check-stub-bootstrap.sh [path/to/runTests.stub.sh]

set -uo pipefail

STUB="${1:-assets/Build/Scripts/runTests.stub.sh}"
[[ -f "${STUB}" ]] || { printf 'not found: %s\n' "${STUB}" >&2; exit 2; }
STUB="$(realpath "${STUB}")"
type composer >/dev/null 2>&1 || { printf 'composer is not on PATH\n' >&2; exit 2; }

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT
TMP="$(realpath "${TMP}")"
export COMPOSER_HOME="${TMP}/composer-home" COMPOSER_CACHE_DIR="${TMP}/composer-cache"

FAILED=0

fail() { printf '  FAIL: %s\n' "${1}" >&2; FAILED=1; return 0; }
pass() { printf '  ok: %s\n' "${1}"; return 0; }

mkdir -p "${TMP}/packages/capped" "${TMP}/packages/runner/assets"
printf '{"name":"fixture/capped","version":"1.0.0","require":{"php":"<7.0"}}\n' \
    > "${TMP}/packages/capped/composer.json"
printf '{"name":"netresearch/typo3-ci-workflows","version":"1.0.0","bin":["assets/runTests.sh"]}\n' \
    > "${TMP}/packages/runner/composer.json"
cat > "${TMP}/packages/runner/assets/runTests.sh" <<'RUNNER'
#!/usr/bin/env bash
printf 'runner reached: %s\n' "$*"
RUNNER
chmod +x "${TMP}/packages/runner/assets/runTests.sh"

# Writes a fresh extension with the stub at Build/Scripts/runTests.sh.
fixture() {
    local root="${TMP}/${1}"
    mkdir -p "${root}/Build/Scripts"
    cat > "${root}/composer.json" <<JSON
{
    "name": "netresearch/fixture-stub",
    "repositories": [
        {"packagist.org": false},
        {"type": "path", "url": "${TMP}/packages/capped", "options": {"symlink": false}},
        {"type": "path", "url": "${TMP}/packages/runner", "options": {"symlink": false}}
    ],
    "require-dev": {"fixture/capped": "1.0.0", "netresearch/typo3-ci-workflows": "1.0.0"},
    "config": {"bin-dir": ".Build/bin", "vendor-dir": ".Build/vendor"}
}
JSON
    cp "${STUB}" "${root}/Build/Scripts/runTests.sh"
    chmod +x "${root}/Build/Scripts/runTests.sh"
    printf '%s' "${root}"
}

printf 'Bootstrap stub (%s)\n' "${STUB#"$(pwd)/"}"

# Control: the fixture must be one the host PHP cannot install as it stands,
# or the case below proves nothing.
control="$(fixture control)"
if (cd "${control}" && composer install --no-interaction --no-progress) >/dev/null 2>&1; then
    fail "control: a plain composer install succeeded — the case never reached the point under test"
else
    pass "control: a plain composer install fails on this host's PHP"
fi

root="$(fixture stub)"
out="$("${root}/Build/Scripts/runTests.sh" -p 8.2 -s composerUpdate </dev/null 2>"${TMP}/stub.err")"
rc=$?
if [[ ${rc} -ne 0 ]]; then
    fail "stub: exit ${rc}: $(tail -n 5 "${TMP}/stub.err")"
elif [[ "${out}" == "runner reached: -p 8.2 -s composerUpdate" ]]; then
    pass "stub: installed the runner and handed over the arguments"
else
    fail "stub: unexpected output: ${out}"
fi

exit "${FAILED}"
