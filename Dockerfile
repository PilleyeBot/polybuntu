# syntax=docker/dockerfile:1
# Polybuntu: the guest operating environment, run under gVisor on a worker.
# Build with: docker build -t polybuntu:latest .
FROM docker.io/chromedp/headless-shell:stable AS chrome

FROM ubuntu:26.04

SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]

ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 LC_ALL=C.UTF-8

# Keep man pages (the base image strips them) but not /usr/share/doc, apart from licenses.
# Include the extra runtime libraries needed by Playwright's Chromium headless shell.
RUN rm -f /etc/dpkg/dpkg.cfg.d/excludes /etc/dpkg/dpkg.cfg.d/01_nodoc \
    && printf '%s\n' 'path-exclude=/usr/share/doc/*' 'path-include=/usr/share/doc/*/copyright' \
        > /etc/dpkg/dpkg.cfg.d/polybox-nodoc \
    && apt-get update \
    && apt-get -y -o Dpkg::Options::=--force-confold dist-upgrade \
    && apt-get install -y --no-install-recommends \
        tini openssh-server sudo ca-certificates curl wget gnupg \
        git build-essential pkg-config python3 python3-dev python3-pip python3-venv \
        python-is-python3 pipx make cmake \
        tmux vim neovim nano less htop btop jq sqlite3 ripgrep fd-find tree \
        unzip zip rsync file man-db manpages manpages-dev patch xxd ncurses-term \
        iproute2 iputils-ping dnsutils netcat-openbsd procps psmisc locales \
        lsof strace socat net-tools \
        gh nginx mitmproxy bubblewrap atop iotop ncdu imagemagick ghostscript \
        libnss3 libfontconfig1 fonts-noto-color-emoji fonts-symbola \
        libatk1.0-0t64 libatk-bridge2.0-0t64 libatspi2.0-0t64 libasound2t64 \
        libxcomposite1 libxdamage1 libxfixes3 libxrandr2 libgbm1 libxkbcommon0 \
    && rm -rf /var/lib/apt/lists/*

# Go (without its own test suites, which `go build` and `go test ./...` never read) and uv.
RUN arch=$(dpkg --print-architecture) \
    && go_version=$(curl -fsSL 'https://go.dev/dl/?mode=json' | jq -r '.[0].version') \
    && curl -fsSL "https://go.dev/dl/${go_version}.linux-${arch}.tar.gz" | tar -xzC /usr/local \
    && rm -rf /usr/local/go/test && find /usr/local/go/src -type d -name testdata -prune -exec rm -rf {} + \
    && ln -s /usr/local/go/bin/go /usr/local/bin/go \
    && ln -s /usr/local/go/bin/gofmt /usr/local/bin/gofmt \
    && curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR=/usr/local/bin sh

COPY --from=chrome /headless-shell /headless-shell
RUN ln -s /headless-shell/headless-shell /usr/local/bin/headless-shell

# FFmpeg: a self-contained build (its libraries load from /opt/ffmpeg/lib). Ubuntu's package
# depends on SDL2, which pulls in Mesa and LLVM (~180 MB) that nothing here can use.
# Takes the newest release branch BtbN publishes; old ones disappear.
RUN case $(dpkg --print-architecture) in amd64) a=linux64 ;; arm64) a=linuxarm64 ;; esac \
    && base=https://github.com/BtbN/FFmpeg-Builds/releases/download/latest \
    && cd /tmp && curl -fsSLO "$base/checksums.sha256" \
    && f=$(grep -oE "ffmpeg-n[0-9.]+-latest-${a}-gpl-shared-[0-9.]+\.tar\.xz" checksums.sha256 | sort -V | tail -n 1) \
    && f=${f%.tar.xz} && curl -fsSLO "$base/$f.tar.xz" \
    && grep " $f.tar.xz\$" checksums.sha256 | sha256sum -c - \
    && mkdir -p /opt/ffmpeg && tar -xJf "$f.tar.xz" -C /opt/ffmpeg --strip-components=1 \
        "$f/bin/ffmpeg" "$f/bin/ffprobe" "$f/lib" "$f/man" "$f/LICENSE.txt" \
    && rm "$f.tar.xz" checksums.sha256 \
    && ln -s /opt/ffmpeg/bin/ffmpeg /opt/ffmpeg/bin/ffprobe /usr/local/bin/ \
    && cp -r /opt/ffmpeg/man/. /usr/local/share/man/ && rm -rf /opt/ffmpeg/man \
    && ffmpeg -hide_banner -version | head -1

# The newest stable Node major (NodeSource) and Docker CE (only started in --docker boxes)
RUN install -d -m 0755 /etc/apt/keyrings \
    && node_major=$(curl -fsSL https://nodejs.org/dist/index.json | jq '[.[].version | select(contains("-") | not) | ltrimstr("v") | split(".")[0] | tonumber] | max') \
    && curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key | gpg --dearmor -o /etc/apt/keyrings/nodesource.gpg \
    && echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_${node_major}.x nodistro main" > /etc/apt/sources.list.d/nodesource.list \
    && curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc \
    && echo "deb [signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" > /etc/apt/sources.list.d/docker.list \
    && apt-get update && apt-get install -y --no-install-recommends \
        nodejs docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin \
    && rm -rf /var/lib/apt/lists/*

# Pi, the coding agent. Its npm install does not need dependency lifecycle scripts.
RUN npm install -g --ignore-scripts @earendil-works/pi-coding-agent \
    && npm cache clean --force \
    && pi --version

# Register /claude for new homes. CortexKit's setup CLI initializes/migrates private
# account state separately, as dev (see README). Match the CLI to the extension version.
RUN npm install -g --ignore-scripts --legacy-peer-deps @cortexkit/pi-anthropic-auth \
    && ext="$(npm root -g)/@cortexkit/pi-anthropic-auth" \
    && version="$(node -p 'require(process.argv[1]).version' "$ext/package.json")" \
    && npm install -g --ignore-scripts --legacy-peer-deps "@cortexkit/opencode-anthropic-auth@$version" \
    && opencode-anthropic-auth setup --help >/dev/null \
    && npm cache clean --force \
    && install -d /etc/skel/.pi/agent \
    && jq -n --arg ext "$ext" '{packages: [$ext]}' > /etc/skel/.pi/agent/settings.json

# T3 Code's CLI, newest stable release, also outside /home. Its installer unpacks into a private
# (0700) directory, so open it up for dev.
RUN curl -fsSL https://t3.codes/install.sh \
        | T3CODE_HOME=/usr/local/lib/t3 T3CODE_INSTALL_BIN_DIR=/usr/local/bin sh \
    && chmod -R a+rX /usr/local/lib/t3 \
    && t3 --version

# GitUI is not packaged in Ubuntu 26.04. Use the Vim preset from the same release.
RUN version=v0.28.1 \
    && case $(dpkg --print-architecture) in \
        amd64) arch=x86_64; sha=f6149b9ae203397158b0c89c13cfde718e7121d3d3cd2ebc597f93d6628d9b5b ;; \
        arm64) arch=aarch64; sha=2a640da05b73e9152a7bf92bfd7c23acd9d60438f4f2cabb62357014a5fd7c28 ;; \
        *) echo 'Unsupported architecture for GitUI' >&2; exit 1 ;; \
    esac \
    && archive=$(mktemp) \
    && curl -fsSL "https://github.com/gitui-org/gitui/releases/download/$version/gitui-linux-$arch.tar.gz" -o "$archive" \
    && echo "$sha  $archive" | sha256sum -c - \
    && tar -xzf "$archive" -C /usr/local/bin ./gitui \
    && rm "$archive" \
    && install -d /etc/skel/.config/gitui \
    && curl -fsSL "https://raw.githubusercontent.com/gitui-org/gitui/$version/vim_style_key_config.ron" \
        -o /etc/skel/.config/gitui/key_bindings.ron \
    && gitui --version

# The ubuntu image ships a uid-1000 "ubuntu" user; replace it with "dev".
RUN userdel -r ubuntu 2>/dev/null; \
    useradd -m -u 1000 -s /bin/bash -G sudo,docker dev \
    && echo 'dev ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/dev && chmod 440 /etc/sudoers.d/dev

# Rust (rustup, stable, minimal profile plus rustfmt, clippy and rust-analyzer). The toolchains
# live in /usr/local/rustup, owned by dev so `rustup update` and `rustup target add` work without
# sudo. The chown is in this layer because one in a later layer would store a second copy of the
# toolchain. The proxies are linked into /usr/local/bin. CARGO_HOME stays the default ~/.cargo, so
# the registry and `cargo install`ed tools persist with /home. sshd sessions get RUSTUP_HOME from
# /etc/environment (see below).
ENV RUSTUP_HOME=/usr/local/rustup
RUN curl -fsSL https://sh.rustup.rs | CARGO_HOME=/usr/local/cargo sh -s -- -y --no-modify-path \
        --profile minimal --component rustfmt,clippy,rust-analyzer \
    && rm -rf /usr/local/rustup/toolchains/*/share/doc \
    && chown -R dev:dev /usr/local/rustup \
    && ln -s /usr/local/cargo/bin/* /usr/local/bin/ \
    && echo "RUSTUP_HOME=$RUSTUP_HOME" >> /etc/environment \
    && echo 'case ":$PATH:" in *":$HOME/.cargo/bin:"*) ;; *) PATH="$HOME/.cargo/bin:$PATH" ;; esac' \
        > /etc/profile.d/cargo-bin.sh \
    && cargo --version && rust-analyzer --version

COPY sshd_config /etc/ssh/sshd_config.d/10-polybox.conf
COPY docker-daemon.json /etc/docker/daemon.json
COPY entrypoint.sh /usr/local/sbin/polybox-init
COPY box /usr/local/bin/box
# Point Puppeteer, Lighthouse, Karma and friends at the bundled Chrome instead of downloading one.
ENV PUPPETEER_EXECUTABLE_PATH=/headless-shell/headless-shell \
    PUPPETEER_SKIP_DOWNLOAD=1 \
    CHROME_PATH=/headless-shell/headless-shell \
    CHROME_BIN=/headless-shell/headless-shell
COPY motd /etc/motd
# ENV reaches only `docker exec`. SSH sessions take their environment from /etc/environment
# (pam_env), and `box` services, started with `runuser -l`, read it once pam_env is added there.
RUN printf '%s\n' "PUPPETEER_EXECUTABLE_PATH=$PUPPETEER_EXECUTABLE_PATH" \
        "PUPPETEER_SKIP_DOWNLOAD=$PUPPETEER_SKIP_DOWNLOAD" "CHROME_PATH=$CHROME_PATH" \
        "CHROME_BIN=$CHROME_BIN" >> /etc/environment \
    && echo 'session required pam_env.so readenv=1' >> /etc/pam.d/runuser-l \
    && chmod 755 /usr/local/sbin/polybox-init /usr/local/bin/box \
    && rm -f /etc/ssh/ssh_host_* /etc/update-motd.d/* \
    && if [ -e /usr/bin/man.REAL ]; then rm /usr/bin/man && dpkg-divert --quiet --remove --rename /usr/bin/man; fi \
    && mkdir -p /run/sshd

# Lets workers remove superseded guest images.
LABEL polybox.guest=1

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/sbin/polybox-init"]
