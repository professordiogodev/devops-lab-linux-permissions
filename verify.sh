#!/usr/bin/env bash
# Checks the end state of /srv/clippy. Run with: sudo ./verify.sh
set -uo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Run this with sudo:  sudo ./verify.sh" >&2
  exit 1
fi

B=/srv/clippy
pass=0; failn=0

check() {   # check "description" command...
  local d="$1"; shift
  if "$@" >/dev/null 2>&1; then echo "PASS  $d"; pass=$((pass+1)); else echo "FAIL  $d"; failn=$((failn+1)); fi
}
as() { local u="$1"; shift; sudo -u "$u" "$@"; }
# can USER r|w|x PATH: asks bash's own built-in test, run as USER. Never /usr/bin/test: on Ubuntu 26.04 that is
# the Rust coreutils version, which ignores secondary groups (deploy is in devs as a secondary group).
can()    { sudo -u "$1" bash -c 'test "$1" "$2"' _ "-$2" "$3"; }
cannot() { ! can "$@"; }
nobody_but_root_writes() { cannot intern w "$1" && cannot deploy w "$1" && cannot clippy w "$1"; }
reads_not_writes() { can "$1" r "$2" && cannot "$1" w "$2"; }
mode_is() { [ "$(stat -c '%U:%G %a' "$1")" = "$2" ]; }

echo "== Secrets =="
check "intern can NOT read config/app.env"            cannot intern r "$B/config/app.env"
check "clippy (the app) CAN read config/app.env"     can clippy r "$B/config/app.env"
check "config/app.env is root:clippy with mode 640"  mode_is "$B/config/app.env" "root:clippy 640"
check "config/ can be entered by clippy only (750 root:clippy)" mode_is "$B/config" "root:clippy 750"

echo "== Logs =="
check "logs/ is clippy:devs with SGID (2775)"        mode_is "$B/logs" "clippy:devs 2775"
check "a file clippy creates in logs/ gets group devs" bash -c "sudo -u clippy touch $B/logs/.verify && [ \"\$(stat -c %G $B/logs/.verify)\" = devs ]; r=\$?; rm -f $B/logs/.verify; exit \$r"
check "deploy (in devs) can read the logs"            can deploy r "$B/logs"
check "intern can NOT write to logs/"                 cannot intern w "$B/logs"

echo "== Deployment =="
check "deploy can walk into app/releases/ and list v1" as deploy ls "$B/app/releases/v1"
check "deploy can execute scripts/deploy.sh"          can deploy x "$B/scripts/deploy.sh"
check "nobody but root can modify scripts/deploy.sh"  nobody_but_root_writes "$B/scripts/deploy.sh"
check "clippy can read main.py but NOT modify it"    reads_not_writes clippy "$B/app/releases/v1/main.py"

echo "== Keys =="
check "keys/deploy_key is deploy:deploy with mode 600" mode_is "$B/keys/deploy_key" "deploy:deploy 600"
check "intern can NOT read the private key"           cannot intern r "$B/keys/deploy_key"

echo "== Data and backups =="
check "clippy can write to data/"                    can clippy w "$B/data"
check "intern can NOT read data/"                     cannot intern r "$B/data"

echo "== Whole tree =="
check "no world-writable files or directories"        bash -c "[ -z \"\$(find $B -perm -o+w ! -type l)\" ]"
check "no setuid or setgid files"                     bash -c "[ -z \"\$(find $B -type f -perm /6000)\" ]"

echo
if [ "$failn" -eq 0 ]; then
  echo "ALL CHECKS PASSED ($pass/$pass)"
  exit 0
else
  echo "$failn CHECK(S) FAILED ($pass passed)"
  exit 1
fi
