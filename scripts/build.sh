#!/bin/bash
# Build script for Qualcomm Linux Integration builds
# This script is the entrypoint for the Docker container

set -e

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
# Initialize repo
repo init -u "$URL" -b "$BRANCH" -m "$MANIFEST_FILE"
echo "repo has been initialized in $(pwd)"

# Sync repo
time repo sync

echo "Don't remove: Temp Fix: before Source"

# Debug: List files in current directory
echo "Contents of $(pwd):"
ls -la

# Debug: Find setup scripts in the repository
echo "Searching for setup scripts..."
find . -name "setup-environment.sh" -o -name "oe-init-build-env" -o -name "setup*.sh" | sort

# Try to find the setup script
SETUP_SCRIPT=""

# Check for common setup script names
for script in "setup-environment.sh" "poky/oe-init-build-env" "setup.sh" "qcom-setup-environment.sh"; do
    if [ -f "$script" ]; then
        SETUP_SCRIPT="$script"
        echo "Found setup script: $SETUP_SCRIPT"
        break
    fi
done

# If not found, search for any setup script
if [ -z "$SETUP_SCRIPT" ]; then
    SETUP_SCRIPT=$(find . -name "setup-environment.sh" -o -name "oe-init-build-env" -o -name "setup*.sh" | head -n 1)
    if [ -n "$SETUP_SCRIPT" ]; then
        echo "Found setup script at $SETUP_SCRIPT"
    fi
fi

# If still not found, try to create a minimal build environment
if [ -z "$SETUP_SCRIPT" ]; then
    echo "WARNING: No setup script found. Creating minimal build environment."
    
    # Create build directory
    mkdir -p build-$DISTRO
    cd build-$DISTRO
    
    # Create minimal configuration
    mkdir -p conf
    echo "MACHINE = \"$MACHINE\"" > conf/local.conf
    echo "DISTRO = \"$DISTRO\"" >> conf/local.conf
    
    # Try to find and include bblayers.conf if available
    BBLAYERS_SAMPLE=$(find .. -name "bblayers.conf.sample" | head -n 1)
    if [ -n "$BBLAYERS_SAMPLE" ]; then
        echo "Found bblayers.conf.sample at $BBLAYERS_SAMPLE"
        cp "$BBLAYERS_SAMPLE" conf/bblayers.conf
        # Adjust paths if needed
        sed -i "s|##OEROOT##|$(pwd)/..|g" conf/bblayers.conf
    else
        echo "ERROR: Could not find bblayers.conf.sample"
        echo "Available files in repository:"
        find .. -name "*.conf*" | sort
        exit 1
    fi
else
    # Source the setup script
    echo "Sourcing setup script: $SETUP_SCRIPT"
    source "$SETUP_SCRIPT" "$MACHINE" "$DISTRO" || {
        echo "ERROR: Failed to source setup script"
        exit 1
    }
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
time bitbake "$IMAGE"

# If this is a clean build and we want to save for incremental builds
if [ "$CLEAN_BUILD" = "true" ] && [ -d "/build-cache" ]; then
    echo "Saving build directory for future incremental builds"
    cp -r . /build-cache/
fi

echo "Build completed successfully"
exit 0