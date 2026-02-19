#!/bin/bash
# Build script for Qualcomm Linux Integration builds
# This script is the entrypoint for the Docker container

set -e

# Ensure PATH includes /usr/local/bin
export PATH="/usr/local/bin:${PATH}"

# Default values
URL=""
BRANCH=""
MANIFEST_FILE=""
MACHINE=""
DISTRO=""
IMAGE=""
WORK_DIR=""
ARCH=""
CLEAN_BUILD="false"

# Parse command line arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        -u|--url)
            URL="$2"
            shift 2
            ;;
        -b|--branch)
            BRANCH="$2"
            shift 2
            ;;
        -m|--manifest)
            MANIFEST_FILE="$2"
            shift 2
            ;;
        -M|--machine)
            MACHINE="$2"
            shift 2
            ;;
        -d|--distro)
            DISTRO="$2"
            shift 2
            ;;
        -i|--image)
            IMAGE="$2"
            shift 2
            ;;
        -w|--work-dir)
            WORK_DIR="$2"
            shift 2
            ;;
        -a|--arch)
            ARCH="$2"
            shift 2
            ;;
        -c|--clean)
            CLEAN_BUILD="true"
            shift
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

# Validate required parameters
if [ -z "$URL" ] || [ -z "$BRANCH" ] || [ -z "$MANIFEST_FILE" ] || [ -z "$MACHINE" ] || [ -z "$DISTRO" ] || [ -z "$IMAGE" ] || [ -z "$WORK_DIR" ] || [ -z "$ARCH" ]; then
    echo "Missing required parameters"
    echo "Usage: $0 -u URL -b BRANCH -m MANIFEST_FILE -M MACHINE -d DISTRO -i IMAGE -w WORK_DIR -a ARCH [-c]"
    exit 1
fi

# Create work directory if it doesn't exist
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

echo "Initializing repo in $(pwd)"
# Configure git to use HTTPS instead of SSH
git config --global url.https://github.com/.insteadOf git@github.com:
# Initialize repo
repo init -u "$URL" -b "$BRANCH" -m "$MANIFEST_FILE"
echo "repo has been initialized in $(pwd)"

# Sync repo
time repo sync

echo "Don't remove: Temp Fix: before Source"

# Debug: List files in current directory
echo "Contents of $(pwd):"
ls -la

# Debug: Find all shell scripts
echo "All shell scripts in repository:"
find . -name "*.sh" | sort

# Debug: Find all setup-related files
echo "All setup-related files:"
find . -name "*setup*" -o -name "*init*" | sort

# Debug: Check for README files that might contain setup instructions
echo "README files:"
find . -name "README*" | xargs -I{} echo "File: {}"
find . -name "README*" | xargs -I{} head -n 20 {} 2>/dev/null || true

# Create a simple setup environment
echo "Creating build environment manually..."

# Check for setup-environment symlink in current directory
if [ -L "setup-environment" ]; then
    echo "Found setup-environment symlink, using it"
    # Export MACHINE and DISTRO as environment variables
    export MACHINE="$MACHINE"
    export DISTRO="$DISTRO"
    # Source the setup script
    source setup-environment build-$DISTRO
elif [ -f "layers/meta-qcom-distro/set_bb_env.sh" ]; then
    echo "Found set_bb_env.sh in layers/meta-qcom-distro, using it"
    # Export MACHINE and DISTRO as environment variables
    export MACHINE="$MACHINE"
    export DISTRO="$DISTRO"
    # Source the setup script
    source layers/meta-qcom-distro/set_bb_env.sh build-$DISTRO
elif [ -d "layers/poky" ]; then
    echo "Found poky directory in layers, using standard Yocto setup"
    source layers/poky/oe-init-build-env build-$DISTRO
    
    # Configure build
    echo "Configuring build for $MACHINE and $DISTRO"
    echo "MACHINE = \"$MACHINE\"" > conf/local.conf
    echo "DISTRO = \"$DISTRO\"" >> conf/local.conf
    
    # Add additional layers if they exist
    for layer in ../layers/meta-* ../layers/poky/meta-*; do
        if [ -d "$layer" ] && [ -f "$layer/conf/layer.conf" ]; then
            echo "Adding layer: $layer"
            bitbake-layers add-layer "$layer"
        fi
    done
elif [ -d "poky" ]; then
    echo "Found poky directory, using standard Yocto setup"
    source poky/oe-init-build-env build-$DISTRO
    
    # Configure build
    echo "Configuring build for $MACHINE and $DISTRO"
    echo "MACHINE = \"$MACHINE\"" > conf/local.conf
    echo "DISTRO = \"$DISTRO\"" >> conf/local.conf
    
    # Add additional layers if they exist
    for layer in ../meta-* ../poky/meta-*; do
        if [ -d "$layer" ] && [ -f "$layer/conf/layer.conf" ]; then
            echo "Adding layer: $layer"
            bitbake-layers add-layer "$layer"
        fi
    done
else
    echo "ERROR: Could not find poky directory or any standard Yocto setup"
    echo "Repository structure:"
    find . -type d -maxdepth 2 | sort
    exit 1
fi

echo "Don't remove: Temp Fix: After Source"

# Check if we should use incremental build
if [ "$USE_INCREMENTAL" = "true" ] && [ -d "/build-cache" ] && [ "$CLEAN_BUILD" != "true" ]; then
    echo "Using incremental build from cache"
    # Copy cached build directory if it exists
    if [ -d "/build-cache" ]; then
        echo "Copying build cache to current directory"
        cp -r /build-cache/* .
    fi
fi

# Configure build optimizations
cat >> conf/local.conf << EOF
# Optimization settings
BB_NUMBER_THREADS = "${BB_NUMBER_THREADS:-$(nproc)}"
PARALLEL_MAKE = "-j ${BB_NUMBER_THREADS:-$(nproc)}"

# Cache directories
DL_DIR = "${DL_DIR:-/downloads}"
SSTATE_DIR = "${SSTATE_DIR:-/sstate-cache}"

# Enable shared state cache
BB_HASHSERVE = "auto"
EOF

# Build the image
echo "Starting bitbake build for $IMAGE..."

# Create a log directory
LOG_DIR="${WORK_DIR}/build_logs"
mkdir -p "$LOG_DIR"

# Run bitbake with output to both console and log file
BITBAKE_LOG="${LOG_DIR}/bitbake_$(date +%Y%m%d_%H%M%S).log"
echo "Logging bitbake output to $BITBAKE_LOG"

# Enable command echo for debugging
set -x

# Before bitbake
echo "Current directory: $(pwd)"
echo "Available disk space:"
df -h
echo "Available memory:"
free -m
echo "Environment variables:"
env | sort

# Run bitbake with tee to capture output
bitbake "$IMAGE" 2>&1 | tee "$BITBAKE_LOG" || {
    BITBAKE_EXIT_CODE=$?
    echo "ERROR: bitbake command failed with exit code $BITBAKE_EXIT_CODE"
    
    # Check for common error patterns in the log
    echo "Checking for common errors in the bitbake log..."
    if grep -q "No space left on device" "$BITBAKE_LOG"; then
        echo "ERROR: No space left on device. Increase disk space or clean up build directory."
    elif grep -q "Network error" "$BITBAKE_LOG"; then
        echo "ERROR: Network issues detected. Check connectivity to package repositories."
    elif grep -q "ParseError" "$BITBAKE_LOG"; then
        echo "ERROR: Recipe parsing error detected. Check recipe syntax."
    elif grep -q "Failed to fetch" "$BITBAKE_LOG"; then
        echo "ERROR: Failed to fetch packages. Check network connectivity."
    fi
    
    # Print the last 200 lines of the bitbake log
    echo "Last 200 lines of bitbake log:"
    tail -n 200 "$BITBAKE_LOG"
    
    # List all error logs
    echo "Searching for error logs..."
    find . -name "*.log" -type f -exec grep -l "ERROR:" {} \; | head -n 10
    
    # Print system resource information
    echo "System resource information:"
    df -h
    free -m
    
    exit $BITBAKE_EXIT_CODE
}

# After bitbake
echo "Bitbake exit code: $?"

echo "Bitbake build completed successfully"

# If this is a clean build and we want to save for incremental builds
if [ "$CLEAN_BUILD" = "true" ] && [ -d "/build-cache" ]; then
    echo "Saving build directory for future incremental builds"
    cp -r . /build-cache/
fi

echo "Build completed successfully"
exit 0