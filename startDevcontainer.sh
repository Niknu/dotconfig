#!/usr/bin/env bash
set -euo pipefail

# docker-buildx >= 0.38 requires explicit --allow=fs.read=... for files read
# outside the build context. The devcontainer CLI generates its
# "Dockerfile-with-features" under /tmp, which is outside the build context,
# so the build fails with:
#   additional privileges requested: pass "--allow=fs.read=..." to grant ...
# Disabling the bake filesystem-entitlement check restores the old behaviour.
export BUILDX_BAKE_ENTITLEMENTS_FS=false

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS] [NAME]

Options:
  -n, --no-cache    Rebuild image without Docker cache and force a fresh container
  -h, --help        Show this help

Arguments:
  NAME              Optional subfolder under .devcontainer/ (uses .devcontainer/<NAME>/devcontainer.json)
                     If omitted, uses .devcontainer/devcontainer.json
EOF
}

NO_CACHE=false
NAME=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        -n|--no-cache)
            NO_CACHE=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        --)
            shift
            break
            ;;
        -*)
            echo "Error: unknown option: $1" >&2
            usage
            exit 1
            ;;
        *)
            if [[ -n "$NAME" ]]; then
                echo "Error: unexpected extra argument: $1" >&2
                exit 1
            fi
            NAME="$1"
            shift
            ;;
    esac
done

if [[ -z "$NAME" ]]; then
    CONFIG=".devcontainer/devcontainer.json"
else
    CONFIG=".devcontainer/${NAME}/devcontainer.json"
fi

if [[ ! -f "$CONFIG" ]]; then
    echo "Error: config not found: $CONFIG" >&2
    exit 1
fi

echo "Using config:   $CONFIG"
echo "No cache:       $NO_CACHE"

BUILD_ARGS=(--config "$CONFIG" --workspace-folder .)
UP_ARGS=(--config "$CONFIG" --workspace-folder .)

if $NO_CACHE; then
    BUILD_ARGS+=(--no-cache)
    # up also (re)builds internally; force it to skip cache and
    # tear down/recreate the container so the new image is actually used
    UP_ARGS+=(--build-no-cache --remove-existing-container)
fi

devcontainer build "${BUILD_ARGS[@]}"

devcontainer up "${UP_ARGS[@]}"

# The interactive shell owns the session. A non-zero exit here (e.g. colcon
# returning 2 on a compile error) must not kill the launcher, otherwise the
# terminal is torn down and the container's keep-alive gets SIGHUP'd.
#
# Three details matter for this shell:
#
# 1. `devcontainer exec` runs `docker exec`, which does NOT go through the
#    image's entrypoint (/ros_entrypoint.sh). The entrypoint is what sources
#    /opt/ros/$ROS_DISTRO/setup.bash, so an exec shell starts with an empty
#    AMENT_PREFIX_PATH and `colcon build` dies immediately with
#    "ModuleNotFoundError: No module named 'ament_package'".
#    Source the ROS setup explicitly.
#
# 2. `bash -i` is forced. The devcontainer CLI only adds `docker exec -t`
#    when it detects a TTY on stdin; without a TTY the shell is
#    non-interactive, reads commands from stdin, and exits with the status of
#    the last command as soon as stdin ends -- which looked exactly like
#    "a failing build kicked me out of the container".
#
# 3. `exec bash -i` replaces the wrapper shell, so the session ends only
#    when the user leaves it. A failing command never terminates it.
set +e
devcontainer exec \
    --config "$CONFIG" \
    --workspace-folder . \
    -- bash -i -c 'source "/opt/ros/${ROS_DISTRO:-lyrical}/setup.bash" -- ; exec bash -i'
status=$?
set -e

if (( status != 0 )); then
    # This is the exit status of the last command run inside the container
    # (e.g. a failing `colcon build`), not a failure of the launcher.
    echo "Shell exited with status $status (status of the last command run" \
         "inside the container); container is still running." >&2
fi
