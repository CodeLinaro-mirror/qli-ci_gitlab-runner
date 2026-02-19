#!/bin/bash
# Wrapper script to run setup-environment and then bitbake
# This script is designed to work around the issue where setup-environment exits

set -e

# Parse command line arguments
URL=""
BRANCH=""
MANIFEST_FILE=""
MACHINE=""
DISTRO=""
IMAGE=""
WORK_DIR=""
ARCH=""
CLEAN_BUILD="false"
BUILD_TIMEOUT=14400  # Default timeout: 4 hours (in seconds)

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
        -t|--timeout)
            BUILD_TIMEOUT="$2"
            shift 2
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

echo "Repository structure after sync:"
find . -maxdepth 2 -type d | sort

# Create a script that will be executed in a subshell
cat > run_bitbake.sh << EOF
#!/bin/bash
set -e

# Export environment variables
export MACHINE="$MACHINE"
export DISTRO="$DISTRO"

# Source the setup script
if [ -L "setup-environment" ]; then
    echo "Sourcing setup-environment..."
    source setup-environment build-$DISTRO || true
elif [ -f "layers/meta-qcom-distro/set_bb_env.sh" ]; then
    echo "Sourcing layers/meta-qcom-distro/set_bb_env.sh..."
    source layers/meta-qcom-distro/set_bb_env.sh build-$DISTRO || true
elif [ -d "layers/poky" ]; then
    echo "Sourcing layers/poky/oe-init-build-env..."
    source layers/poky/oe-init-build-env build-$DISTRO
    
    # Configure build
    echo "Configuring build for $MACHINE and $DISTRO"
    echo "MACHINE = \"$MACHINE\"" > conf/local.conf
    echo "DISTRO = \"$DISTRO\"" >> conf/local.conf
    
    # Add additional layers if they exist
    for layer in ../layers/meta-* ../layers/poky/meta-*; do
        if [ -d "\$layer" ] && [ -f "\$layer/conf/layer.conf" ]; then
            echo "Adding layer: \$layer"
            bitbake-layers add-layer "\$layer"
        fi
    done
elif [ -d "poky" ]; then
    echo "Sourcing poky/oe-init-build-env..."
    source poky/oe-init-build-env build-$DISTRO
    
    # Configure build
    echo "Configuring build for $MACHINE and $DISTRO"
    echo "MACHINE = \"$MACHINE\"" > conf/local.conf
    echo "DISTRO = \"$DISTRO\"" >> conf/local.conf
    
    # Add additional layers if they exist
    for layer in ../meta-* ../poky/meta-*; do
        if [ -d "\$layer" ] && [ -f "\$layer/conf/layer.conf" ]; then
            echo "Adding layer: \$layer"
            bitbake-layers add-layer "\$layer"
        fi
    done
else
    echo "ERROR: Could not find any setup script"
    exit 1
fi

# Print environment information
echo "Environment after setup:"
echo "Current directory: \$(pwd)"
echo "PATH: \$PATH"
echo "BBPATH: \$BBPATH"
echo "BUILDDIR: \$BUILDDIR"

# Check if we're in the build directory
if [ ! -d "conf" ]; then
    echo "Not in build directory after sourcing setup script"
    echo "Looking for build directory..."
    
    # Try to find the build directory
    BUILD_DIR=\$(find . -name "conf" -type d | head -n 1)
    if [ -n "\$BUILD_DIR" ]; then
        BUILD_DIR=\$(dirname "\$BUILD_DIR")
        echo "Found build directory at: \$BUILD_DIR"
        cd "\$BUILD_DIR"
        echo "Changed to directory: \$(pwd)"
    else
        # Try common build directory names
        for dir in "build-$DISTRO" "build" "../build-$DISTRO" "../build"; do
            if [ -d "\$dir/conf" ]; then
                echo "Found build directory at: \$dir"
                cd "\$dir"
                echo "Changed to directory: \$(pwd)"
                break
            fi
        done
    fi
    
    # Check again if we're in the build directory
    if [ ! -d "conf" ]; then
        echo "ERROR: Could not find build directory"
        exit 1
    fi
fi

# Configure build optimizations
cat >> conf/local.conf << EOL
# Optimization settings
BB_NUMBER_THREADS = "${BB_NUMBER_THREADS:-\$(nproc)}"
PARALLEL_MAKE = "-j ${BB_NUMBER_THREADS:-\$(nproc)}"

# Cache directories
DL_DIR = "${DL_DIR:-/downloads}"
SSTATE_DIR = "${SSTATE_DIR:-/sstate-cache}"

# Enable shared state cache
BB_HASHSERVE = "auto"
EOL

# Check if bitbake is available
if ! command -v bitbake &> /dev/null; then
    echo "ERROR: bitbake command not found after sourcing setup script"
    echo "PATH: \$PATH"
    echo "Looking for bitbake:"
    find .. -name "bitbake" -type f -executable | sort
    
    # Try to find bitbake in common locations
    BITBAKE_CANDIDATES=(
        "../layers/poky/bitbake/bin/bitbake"
        "../poky/bitbake/bin/bitbake"
        "../../layers/poky/bitbake/bin/bitbake"
        "../../poky/bitbake/bin/bitbake"
    )
    
    for candidate in "\${BITBAKE_CANDIDATES[@]}"; do
        if [ -x "\$candidate" ]; then
            echo "Found bitbake at \$candidate"
            export PATH="\$(dirname "\$candidate"):\$PATH"
            echo "Added \$(dirname "\$candidate") to PATH"
            break
        fi
    done
    
    # Check again if bitbake is available
    if ! command -v bitbake &> /dev/null; then
        echo "ERROR: Could not find bitbake"
        exit 1
    fi
fi

# Create log directory
LOG_DIR="${WORK_DIR}/build_logs"
mkdir -p "\$LOG_DIR"
BITBAKE_LOG="\${LOG_DIR}/bitbake_\$(date +%Y%m%d_%H%M%S).log"

# Run bitbake
echo "Running bitbake $IMAGE..."
bitbake "$IMAGE" 2>&1 | tee "\$BITBAKE_LOG"
exit \${PIPESTATUS[0]}
EOF

chmod +x run_bitbake.sh

# Execute the script in a new bash process
echo "Starting build process..."
bash ./run_bitbake.sh

# Check the exit code
BUILD_EXIT_CODE=$?
if [ $BUILD_EXIT_CODE -ne 0 ]; then
    echo "Build failed with exit code: $BUILD_EXIT_CODE"
    exit $BUILD_EXIT_CODE
fi

echo "Build completed successfully"
exit 0