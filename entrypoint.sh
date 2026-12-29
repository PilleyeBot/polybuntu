#!/bin/bash
# Box init (runs under tini). There is no systemd under gVisor, so this sets the
# box up and then supervises sshd, dockerd (--docker boxes) and `box` services.
set -u

SVC_DIR=/home/dev/.config/box/services
STATE_DIR=/home/dev/.local/state/box
HOSTKEY_DIR=/home/.polybox/ssh

# The image is generic: fill in this installation's domain on first start.
sed -i "s/__DOMAIN__/${POLYBOX_DOMAIN:-example.com}/g" /etc/motd /usr/local/bin/box

# /home is the box's persistent disk. A new one starts empty: give dev a home from /etc/skel.
if [ ! -d /home/dev ]; then
    cp -a /etc/skel /home/dev
    chown -R dev:dev /home/dev

    # Initialize the private CortexKit store in the actual home, not in /etc/skel.
    # Setup also registers a second copy; keep the image-managed one instead.
    if ! runuser -u dev -- timeout 45s bash -c '
        set -e
        ext="$(npm root -g)/@cortexkit/pi-anthropic-auth"
        version="$(node -p '\''require(process.argv[1]).version'\'' "$ext/package.json")"
        opencode-anthropic-auth setup --host pi --yes --no-claustrum
        pi remove "npm:@cortexkit/pi-anthropic-auth@$version"
    '; then
        echo 'Pi Anthropic auth setup did not complete; see README for manual setup.' >&2
    fi
fi
# Keep SSH host keys there so they survive image upgrades, and refresh dev's authorized_keys.
install -d -m 700 "$HOSTKEY_DIR"
for t in ed25519 rsa; do
    [ -f "$HOSTKEY_DIR/ssh_host_${t}_key" ] || ssh-keygen -q -t "$t" -N '' -f "$HOSTKEY_DIR/ssh_host_${t}_key"
    ln -sf "$HOSTKEY_DIR/ssh_host_${t}_key" "/etc/ssh/ssh_host_${t}_key"
    ln -sf "$HOSTKEY_DIR/ssh_host_${t}_key.pub" "/etc/ssh/ssh_host_${t}_key.pub"
done
install -d -m 700 -o dev -g dev /home/dev/.ssh
if [ -s /etc/polybox/authorized_keys ]; then
    install -m 600 -o dev -g dev /etc/polybox/authorized_keys /home/dev/.ssh/authorized_keys
fi
# Services defined before `box` took over from `box-svc` keep running.
if [ -d /home/dev/.config/box-svc ] && [ ! -e "$SVC_DIR" ]; then
    runuser -u dev -- install -d /home/dev/.config/box
    mv /home/dev/.config/box-svc "$SVC_DIR"
fi
runuser -u dev -- install -d "$SVC_DIR" "$STATE_DIR"

# Restart a command forever, in its own process group.
supervise() {
    local name=$1; shift
    setsid bash -c 'while true; do "$@"; echo "$(date -Is) '"$name"' exited ($?), restarting in 2s"; sleep 2; done' _ "$@" \
        >>"/var/log/$name.log" 2>&1 &
}

supervise sshd /usr/sbin/sshd -D -e
if [ "${POLYBOX_DOCKER:-0}" = 1 ]; then
    supervise dockerd /usr/bin/dockerd
fi

# `box` services: one file per service in $SVC_DIR holding its command.
# New files are started, removed ones stopped, touched ones restarted.
declare -A PGID MTIME

start_svc() {
    local n=$1
    setsid bash -c 'while true; do runuser -l dev -c "$(cat "$1")"; echo "$(date -Is) exited ($?), restarting in 2s"; sleep 2; done' _ "$SVC_DIR/$n" \
        >>"$STATE_DIR/$n.log" 2>&1 &
    PGID[$n]=$!
    MTIME[$n]=$(stat -c %Y "$SVC_DIR/$n")
    echo "${PGID[$n]}" >"$STATE_DIR/$n.pid"
    chown dev:dev "$STATE_DIR/$n.log" "$STATE_DIR/$n.pid"
}

stop_svc() {
    kill -TERM -- "-${PGID[$1]}" 2>/dev/null
    rm -f "$STATE_DIR/$1.pid"
    unset "PGID[$1]" "MTIME[$1]"
}

shutdown() {
    for n in "${!PGID[@]}"; do stop_svc "$n"; done
    pkill -TERM -x dockerd; pkill -TERM -x sshd
    exit 0
}
trap shutdown TERM INT

rm -f "$STATE_DIR"/*.pid
while true; do
    for f in "$SVC_DIR"/*; do
        [ -f "$f" ] || continue
        n=${f##*/}
        if [ -z "${PGID[$n]:-}" ]; then
            start_svc "$n"
        elif [ "$(stat -c %Y "$f")" != "${MTIME[$n]}" ]; then
            stop_svc "$n"; start_svc "$n"
        fi
    done
    for n in "${!PGID[@]}"; do
        [ -f "$SVC_DIR/$n" ] || stop_svc "$n"
    done
    sleep 3 &
    wait $!
done
