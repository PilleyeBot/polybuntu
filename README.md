# Polybuntu

The guest image for [polybox](https://github.com/pilleye/polybox) boxes: Ubuntu 26.04 with sshd,
Node, Python, Go, Rust, uv, GitHub CLI, headless Chrome, FFmpeg, Docker and Pi.

    docker pull ghcr.io/pilleyebot/polybuntu:latest

GitHub Actions rebuilds it without a cache every Monday, and on pushes to `main`. It is published
(linux/amd64) only if `smoke-test.sh` passes. Each build also gets a `YYYYMMDD-<run>` tag to roll
back to. Tools are the newest available at build time; the Ubuntu release is pinned in `Dockerfile`.

Set `POLYBOX_DOMAIN` when creating a container; the `box` command and the login message use it.
It defaults to `example.com`.

Build and test locally:

    docker build --pull --no-cache -t polybuntu:latest .
    ./smoke-test.sh polybuntu:latest
