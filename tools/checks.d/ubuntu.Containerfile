# GitHub's ubuntu-latest runner, as tools/checks runs checks.yml's jobs in
# it: Ubuntu with the runner's Debian packages (ubuntu-packages, from the SBOM
# GitHub publishes with the runner image) but those ubuntu-leave-out names,
# node and PowerShell where the runner has them, the runner's user with sudo
# and its environment. Nothing the runner lacks: the build fails on a
# package that isn't on the list. tools/runner-check compares the runner with
# this every day (packaging/ci/upkeep).
FROM docker.io/library/ubuntu:26.04

# The runner image's toolset: node's major version and PowerShell's minor one
# (runner-check compares them). The checksums are the projects' own.
ARG NODE=24.24.0
ARG NODE_SHA256=e18f625c59096773a08eabc889e41a9b44a265478ca3ad36441b66f8216dde17
ARG PWSH=7.6.11
ARG PWSH_SHA256=8c0150127a24e1d2058b725d205fde9c64217934f9ff7bb1b5e14ccc68a2d798
ARG DEBIAN_FRONTEND=noninteractive

COPY ubuntu-packages ubuntu-leave-out install-packages /usr/local/share/karchy-checks/
# A runner's packages have their manuals and translations, and apt keeps
# what it downloads (Ubuntu's image strips both). The package lists stay, as
# on the runner, so a job's apt-get install works without an update.
RUN rm -f /etc/dpkg/dpkg.cfg.d/excludes /etc/apt/apt.conf.d/docker-clean \
 && apt-get update \
 && bash /usr/local/share/karchy-checks/install-packages \
 && apt-get clean

RUN curl -fsSL -o /tmp/node.tar.xz "https://nodejs.org/dist/v$NODE/node-v$NODE-linux-x64.tar.xz" \
 && echo "$NODE_SHA256  /tmp/node.tar.xz" | sha256sum -c - \
 && tar -xJf /tmp/node.tar.xz -C /usr/local --strip-components=1 --no-same-owner \
      --exclude=CHANGELOG.md --exclude=LICENSE --exclude=README.md \
 && curl -fsSL -o /tmp/pwsh.tar.gz \
      "https://github.com/PowerShell/PowerShell/releases/download/v$PWSH/powershell-$PWSH-linux-x64.tar.gz" \
 && echo "$PWSH_SHA256  /tmp/pwsh.tar.gz" | sha256sum -c - \
 && mkdir -p /opt/microsoft/powershell/7 \
 && tar -xzf /tmp/pwsh.tar.gz -C /opt/microsoft/powershell/7 --no-same-owner \
 && chmod 755 /opt/microsoft/powershell/7/pwsh \
 && ln -s /opt/microsoft/powershell/7/pwsh /usr/bin/pwsh \
 && rm /tmp/node.tar.xz /tmp/pwsh.tar.gz

# systemd starts the container, as it starts a runner, with a user manager
# and session bus for runner (/run/user/1001/bus). The network is podman's,
# so networkd and its wait for the network stay off.
COPY init sysctl /usr/local/sbin/
COPY karchy-checks.service /etc/systemd/system/
RUN mv /usr/local/sbin/init /usr/local/sbin/karchy-checks-init \
 && systemctl enable karchy-checks.service \
 && systemctl mask systemd-networkd.service systemd-networkd-wait-online.service systemd-firstboot.service \
      getty@.service console-getty.service \
 && mkdir -p /var/lib/systemd/linger && touch /var/lib/systemd/linger/runner \
 && mkdir -p /home/runner/work/_temp /home/runner/.config \
 && chown -R runner: /home/runner

# The runner's own variables (its /etc/environment and the runner service's).
ENV CI=true \
    GITHUB_ACTIONS=true \
    RUNNER_OS=Linux \
    RUNNER_ARCH=X64 \
    RUNNER_TEMP=/home/runner/work/_temp \
    RUNNER_TOOL_CACHE=/opt/hostedtoolcache \
    ImageOS=ubuntu26 \
    DEBIAN_FRONTEND=noninteractive \
    ACCEPT_EULA=Y \
    XDG_CONFIG_HOME=/home/runner/.config \
    LANG=C.UTF-8 \
    HOME=/home/runner \
    USER=runner \
    SHELL=/bin/bash \
    PATH=/home/runner/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

CMD ["/sbin/init"]
