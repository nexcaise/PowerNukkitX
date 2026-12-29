#!/usr/bin/env bash
#
# Build and run PowerNukkitX on Ubuntu 24.04 LTS (KVM).
#
# Requirements: Ubuntu 24.04, root or sudo, internet access for apt and Gradle.
#
# Usage:
#   ./build-and-run.sh            # install JDK, build (shadowJar), then run
#   ./build-and-run.sh build      # install JDK and build only, do not run
#   ./build-and-run.sh run        # build (if needed) and run only
#   ./build-and-run.sh install    # install the JDK only
#
# The server runs in the background from the data directory (default
# /root/pnx-test, override with PNX_DATA_DIR), logs to logs/server.log, and
# writes worlds/config there. Stop it with:
#   kill "$(cat /root/pnx-test/.pnx.pid)"

set -euo pipefail

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

PNX_JAR="$SCRIPT_DIR/build/powernukkitx.jar"
GRADLEW="$SCRIPT_DIR/gradlew"
PID_FILE=".pnx.pid"
LOG_DIR="logs"
LOG_FILE="${LOG_DIR}/server.log"
# Server data directory (worlds, config, plugins, logs). Override with the
# PNX_DATA_DIR environment variable. Kept outside the repo by default so the
# running server does not litter the source tree with world/config files.
SERVER_DIR="${PNX_DATA_DIR:-/root/pnx-test}"
MIN_JAVA_MAJOR=25                  # PowerNukkitX requires JDK 25 to build/run

# JVM flags mirroring docker/Dockerfile runtime (ZGC, string deduplication,
# and the --add-opens / native-access flags PowerNukkitX needs on JDK 25).
JAVA_FLAGS=(
    "-Dfile.encoding=UTF-8"
    "-Djansi.passthrough=true"
    "-Dterminal.ansi=true"
    "-XX:+UseZGC"
    "-XX:+UseStringDeduplication"
    "--add-opens" "java.base/java.lang=ALL-UNNAMED"
    "--add-opens" "java.base/java.io=ALL-UNNAMED"
    "--add-opens" "java.base/java.net=ALL-UNNAMED"
    "--enable-native-access=ALL-UNNAMED"
    "--sun-misc-unsafe-memory-access=allow"
)

MODE="${1:-all}"

log() { printf '\033[1;34m[PNX]\033[0m %s\n' "$*"; }
err() { printf '\033[1;31m[PNX ERROR]\033[0m %s\n' "$*" >&2; }

# ---------------------------------------------------------------------------
# JDK 25 installation on Ubuntu 24.04 (Eclipse Temurin, fallback to OpenJDK)
# ---------------------------------------------------------------------------
java_major() {
    command -v java >/dev/null 2>&1 || return 1
    java -version 2>&1 | awk -F'"' '/version/ { split($2, v, "."); print v[1] }'
}

install_jdk() {
    if command -v java >/dev/null 2>&1; then
        local major
        major="$(java_major || true)"
        if [[ "$major" -ge "$MIN_JAVA_MAJOR" ]]; then
            log "Found Java $major, satisfies requirement (>= $MIN_JAVA_MAJOR)."
            return 0
        fi
        log "Found Java $major, but $MIN_JAVA_MAJOR+ is required."
    fi

    log "Installing JDK $MIN_JAVA_MAJOR (needed to build with Gradle)..."
    if [[ "$(id -u)" -ne 0 ]]; then
        err "Need root/sudo to install the JDK. Re-run with sudo."
        exit 1
    fi

    local codename
    codename="$(. /etc/os-release && echo "$VERSION_CODENAME")"

    export DEBIAN_FRONTEND=noninteractive
    apt-get update
    apt-get install -y --no-install-recommends wget ca-certificates gpg

    # Prefer Eclipse Temurin from Adoptium. It publishes temurin-<v>-jdk and
    # temurin-<v>-jre (no -jre-headless for 25). A full JDK is required because
    # Gradle needs javac to compile. If the Adoptium repo is unreachable or the
    # codename is not supported, fall back to Ubuntu's openjdk-25-jdk.
    local installed=0
    if [[ -n "$codename" ]]; then
        log "Adding Adoptium apt repository (suite: $codename)..."
        local key_tmp
        key_tmp="$(mktemp)"
        wget -qO "$key_tmp" \
            "https://packages.adoptium.net/artifactory/api/gpg/key/public"
        gpg --dearmor < "$key_tmp" > /usr/share/keyrings/adoptium.gpg
        rm -f "$key_tmp"

        echo "deb [signed-by=/usr/share/keyrings/adoptium.gpg] \
https://packages.adoptium.net/artifactory/deb $codename main" \
            > /etc/apt/sources.list.d/adoptium.list

        apt-get update

        # Try the JDK first (required for building), then the JRE as a last
        # resort. -headless does not exist for Temurin 25, so omit it.
        for pkg in "temurin-${MIN_JAVA_MAJOR}-jdk" "temurin-${MIN_JAVA_MAJOR}-jre"; do
            if apt-cache show "$pkg" >/dev/null 2>&1; then
                log "Installing $pkg from Adoptium..."
                if apt-get install -y --no-install-recommends "$pkg"; then
                    installed=1
                    break
                fi
            fi
        done
    fi

    if [[ "$installed" -eq 0 ]]; then
        log "Adoptium packages unavailable; falling back to Ubuntu openjdk-25-jdk..."
        # Ubuntu 24.04 publishes openjdk-25-jdk in universe. Enable it if
        # needed, then install.
        if ! apt-cache show "openjdk-${MIN_JAVA_MAJOR}-jdk" >/dev/null 2>&1; then
            log "openjdk-${MIN_JAVA_MAJOR}-jdk not visible; enabling universe..."
            apt-get install -y --no-install-recommends software-properties-common
            add-apt-repository -y universe
            apt-get update
        fi
        apt-get install -y --no-install-recommends "openjdk-${MIN_JAVA_MAJOR}-jdk"
    fi

    command -v java >/dev/null 2>&1 || {
        err "JDK installed but 'java' not found on PATH."
        exit 1
    }
    log "JDK $MIN_JAVA_MAJOR installed: $(java -version 2>&1 | head -n1)"
}

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------
build() {
    log "Building PowerNukkitX (shadowJar)..."
    chmod +x "$GRADLEW"
    # --no-daemon avoids leaving a Gradle daemon holding memory; the wrapper
    # downloads Gradle 9.9.4 on first run.
    "$GRADLEW" shadowJar --no-daemon --no-configuration-cache --console=plain

    if [[ ! -f "$PNX_JAR" ]]; then
        err "Build finished but $PNX_JAR was not produced."
        exit 1
    fi
    log "Build complete: $PNX_JAR"
}

# ---------------------------------------------------------------------------
# Run
# ---------------------------------------------------------------------------
run() {
    if [[ ! -f "$PNX_JAR" ]]; then
        err "$PNX_JAR not found. Run with 'build' first or use the default mode."
        exit 1
    fi

    # Run the server from the data directory so worlds/config/plugins/logs stay
    # out of the repository folder.
    mkdir -p "$SERVER_DIR"
    cd "$SERVER_DIR"
    mkdir -p "$LOG_DIR"

    # Absolute classpath so it resolves regardless of the changed CWD.
    local cp="$PNX_JAR:$SCRIPT_DIR/libs/*"

    if [[ -f "$PID_FILE" ]] && kill -0 "$(cat "$PID_FILE")" 2>/dev/null; then
        err "Server already running with PID $(cat "$PID_FILE")."
        err "Stop it first: kill \$(cat $PID_FILE)"
        exit 1
    fi

    log "Starting PowerNukkitX in $SERVER_DIR (logs: $LOG_FILE)..."
    # Run with the server directory as CWD so worlds/config/plugins land here.
    nohup java "${JAVA_FLAGS[@]}" -cp "$cp" \
        org.powernukkitx.PowerNukkitX \
        --skip-setup --accept-license --language eng \
        > "$LOG_FILE" 2>&1 &

    echo $! > "$PID_FILE"
    sleep 3

    if kill -0 "$(cat "$PID_FILE")" 2>/dev/null; then
        log "Server started with PID $(cat "$PID_FILE")."
        log "Follow the logs:  tail -f $SERVER_DIR/$LOG_FILE"
        log "Stop the server:   kill \$(cat $SERVER_DIR/$PID_FILE)"
    else
        err "Server failed to start. Check $SERVER_DIR/$LOG_FILE for details."
        exit 1
    fi
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
case "$MODE" in
    install)
        install_jdk
        ;;
    build)
        install_jdk
        build
        ;;
    run)
        build
        run
        ;;
    all|"")
        install_jdk
        build
        run
        ;;
    *)
        err "Unknown mode '$MODE'. Use: all | build | run | install"
        exit 1
        ;;
esac
