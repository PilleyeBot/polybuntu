#!/bin/bash
# Boot an image and check that its tools run: ./smoke-test.sh IMAGE
set -euo pipefail
# Polybox mounts an empty /home for new boxes. Don't copy the image's
# build-time /home/dev into the volume, or first-boot setup will be skipped.
c=$(docker run -d --hostname smoke -e POLYBOX_DOMAIN=box.test \
    --mount type=volume,destination=/home,volume-nocopy "$1")
trap 'if (( $? != 0 )); then docker logs "$c" >&2 || true; fi; docker rm -fv "$c" >/dev/null' EXIT
# First boot initializes Pi's account store before starting sshd.
for ((i=0; i<60; i++)); do
    if docker exec "$c" pgrep -x sshd; then break; fi
    sleep 1
done
docker exec "$c" pgrep -x sshd
docker exec "$c" grep -q box.test /etc/motd
[ "$(docker exec "$c" runuser -l dev -c 'box url')" = https://smoke.box.test ]
docker exec -i "$c" runuser -l dev -c 'bash -s' <<'IN'
set -ex
node --version
node -e 'process.exit(process.version.includes("-") ? 1 : 0)' # no prereleases
npm --version
pi --version
pi list | grep '/node_modules/@cortexkit/pi-anthropic-auth'
if pi list | grep 'npm:@cortexkit/pi-anthropic-auth'; then exit 1; fi
test -s "$HOME/.pi/agent/anthropic-auth-migration.json"
opencode-anthropic-auth setup --help | grep -- '--host'
threads --version
python3 --version
uv --version
go version
cmake --version
cargo --version
rust-analyzer --version
gh --version
gitui --version
cmp /etc/skel/.config/gitui/key_bindings.ron "$HOME/.config/gitui/key_bindings.ron"
grep -Fq "move_down: Some(( code: Char('j')" "$HOME/.config/gitui/key_bindings.ron"
docker --version
ffmpeg -hide_banner -version | head -n 1
test -x "$CHROME_PATH"
if ldd "$CHROME_PATH" | grep "not found"; then exit 1; fi
IN
echo "smoke test passed"
