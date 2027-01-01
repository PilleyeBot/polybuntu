# Polybuntu

The guest image for [polybox](https://github.com/pilleye/polybox) boxes: Ubuntu 26.04 with sshd,
Node, Python, Go, Rust, uv, GitHub CLI, GitUI, headless Chrome, FFmpeg, Docker, CMake, Threads
(`threads`) and Pi with `@cortexkit/pi-anthropic-auth`.

    docker pull ghcr.io/pilleyebot/polybuntu:latest

GitHub Actions rebuilds it without a cache every Monday, and on pushes to `main`. It is published
(linux/amd64) only if `smoke-test.sh` passes. Each build also gets a `YYYYMMDD-<run>` tag to roll
back to. Tools are the newest available at build time; the Ubuntu release is pinned in `Dockerfile`.

Set `POLYBOX_DOMAIN` when creating a container; the `box` command and the login message use it.
It defaults to `example.com`.

### GitUI keybindings

New boxes use GitUI's Vim preset (`h`, `j`, `k`, `l` for navigation). Existing home directories
are left untouched. To enable the preset there without replacing your own keybindings, run:

```sh
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/gitui"
mkdir -p "$config_dir" && cp -n /etc/skel/.config/gitui/key_bindings.ron "$config_dir/"
```

### Claude subscription sign-in in Pi

New boxes initialize the private account store on first boot, which requires npm registry access.
Existing homes are left untouched. If **Start OAuth sign-in** says **Action failed** in an existing
box, or first-boot setup failed, close all Pi, OpenCode, and LiteCode sessions in the box and run
this once as `dev` (not with `sudo`):

```sh
opencode-anthropic-auth setup --host pi --yes --no-claustrum
```

On older images without the bundled setup command, use
`npm_config_legacy_peer_deps=true npx --yes @cortexkit/opencode-anthropic-auth@2.32.1 setup --host pi --yes --no-claustrum`
for the bundled extension version `2.32.1`.

Setup registers an npm copy of the Pi extension. If `pi list` also shows the image's copy, remove
only the npm registration using `pi remove` with the exact `npm:` entry from `pi list`. This keeps
one copy loaded and lets future image upgrades update it. Then reopen Pi and use **Start OAuth
sign-in** and **Finish OAuth sign-in** in the same `/claude` session.

Build and test locally:

    docker build --pull --no-cache -t polybuntu:latest .
    ./smoke-test.sh polybuntu:latest
