#!/bin/bash
# Build script for Qualcomm Linux Integration builds
# This script is the entrypoint for the Docker container

# Enable debugging
set -e
# Uncomment the line below for verbose debugging
# set -x

# Ensure PATH includes /usr/local/bin
export PATH="/usr/local/bin:${PATH}"

# Function to install bitbake if not found
install_bitbake() {
    echo "Attempting to install bitbake..."
    
    # Check if we can use apt to install it
    if command -v apt-get &> /dev/null; then
        echo "Using apt to install bitbake"
        apt-get update
        apt-get install -y bitbake || {
            echo "Failed to install bitbake via apt"
            return 1
        }
        return 0
    fi
    
    # If apt is not available, try to install from source
    echo "Installing bitbake from source"
    TEMP_DIR=$(mktemp -d)
    cd "$TEMP_DIR"
    
    # Clone poky repository which contains bitbake
    git clone --depth 1 https://git.yoctoproject.org/git/poky || {
        echo "Failed to clone poky repository"
        return 1
    }
    
    # Add bitbake to PATH
    export PATH="$TEMP_DIR/poky/bitbake/bin:$PATH"
    
    # Verify installation
    if command -v bitbake &> /dev/null; then
        echo "Successfully installed bitbake from source"
        return 0
    else
        echo "Failed to install bitbake from source"
        return 1
    fi
}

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

# Debug: Show repository structure before setup
echo "Repository structure before setup:"
find . -maxdepth 2 -type d | sort
echo "Looking for setup scripts:"
find . -name "setup-environment" -o -name "set_bb_env.sh" -o -name "oe-init-build-env" | sort

# Create a wrapper function to source the setup script
# This prevents the 'exit' in the sourced script from terminating our script
source_with_exit_trap() {
    # Create a temporary script that sources the target script
    local target_script="$1"
    local build_dir="$2"
    
    # Create a temporary file
    local temp_script=$(mktemp)
    
    # Write a wrapper script that sources the target script
    cat > "$temp_script" << EOF
#!/bin/bash
source "$target_script" "$build_dir"
echo "SETUP_SCRIPT_SOURCED=1" > /tmp/setup_sourced
echo "SETUP_SCRIPT_PWD=\$(pwd)" >> /tmp/setup_sourced
echo "SETUP_SCRIPT_PATH=\$PATH" >> /tmp/setup_sourced
echo "SETUP_SCRIPT_BBPATH=\$BBPATH" >> /tmp/setup_sourced
echo "SETUP_SCRIPT_BUILDDIR=\$BUILDDIR" >> /tmp/setup_sourced
EOF
    
    # Make it executable
    chmod +x "$temp_script"
    
    # Source it
    source "$temp_script"
    
    # Clean up
    rm -f "$temp_script"
    
    # Source the saved environment variables
    if [ -f "/tmp/setup_sourced" ]; then
        source /tmp/setup_sourced
        echo "Setup script environment sourced successfully"
    else
        echo "WARNING: Setup script did not create environment file"
    fi
}

# Check for setup-environment symlink in current directory
if [ -L "setup-environment" ]; then
    echo "Found setup-environment symlink, using it"
    # Export MACHINE and DISTRO as environment variables
    export MACHINE="$MACHINE"
    export DISTRO="$DISTRO"
    
    # Source the setup script using our wrapper
    source_with_exit_trap "./setup-environment" "build-$DISTRO"
    
    # Check if we need to change directory to the build directory
    if [ -n "$SETUP_SCRIPT_PWD" ] && [ -d "$SETUP_SCRIPT_PWD" ]; then
        echo "Changing to build directory: $SETUP_SCRIPT_PWD"
        cd "$SETUP_SCRIPT_PWD"
    elif [ -d "build-$DISTRO" ]; then
        echo "Changing to build directory: build-$DISTRO"
        cd "build-$DISTRO"
    fi
    
    # Debug: Check if environment was set up correctly
    echo "Environment after sourcing setup-environment:"
    env | grep -E 'BBPATH|BUILDDIR|MACHINE|DISTRO'
    echo "Current directory after setup: $(pwd)"
    echo "Directory contents after setup:"
    ls -la
elif [ -f "layers/meta-qcom-distro/set_bb_env.sh" ]; then
    echo "Found set_bb_env.sh in layers/meta-qcom-distro, using it"
    # Export MACHINE and DISTRO as environment variables
    export MACHINE="$MACHINE"
    export DISTRO="$DISTRO"
    
    # Source the setup script using our wrapper
    source_with_exit_trap "./layers/meta-qcom-distro/set_bb_env.sh" "build-$DISTRO"
    
    # Check if we need to change directory to the build directory
    if [ -n "$SETUP_SCRIPT_PWD" ] && [ -d "$SETUP_SCRIPT_PWD" ]; then
        echo "Changing to build directory: $SETUP_SCRIPT_PWD"
        cd "$SETUP_SCRIPT_PWD"
    elif [ -d "build-$DISTRO" ]; then
        echo "Changing to build directory: build-$DISTRO"
        cd "build-$DISTRO"
    fi
    
    # Debug: Check if environment was set up correctly
    echo "Environment after sourcing set_bb_env.sh:"
    env | grep -E 'BBPATH|BUILDDIR|MACHINE|DISTRO'
    echo "Current directory after setup: $(pwd)"
    echo "Directory contents after setup:"
    ls -la
elif [ -d "layers/poky" ]; then
    echo "Found poky directory in layers, using standard Yocto setup"
    source layers/poky/oe-init-build-env build-$DISTRO
    
    # Debug: Check if environment was set up correctly
    echo "Environment after sourcing oe-init-build-env from layers/poky:"
    env | grep -E 'BBPATH|BUILDDIR|MACHINE|DISTRO'
    echo "Current directory after setup: $(pwd)"
    echo "Directory contents after setup:"
    ls -la
    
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
    
    # Debug: Check if environment was set up correctly
    echo "Environment after sourcing oe-init-build-env from poky:"
    env | grep -E 'BBPATH|BUILDDIR|MACHINE|DISTRO'
    echo "Current directory after setup: $(pwd)"
    echo "Directory contents after setup:"
    ls -la
    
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
    find . -type d -maxdepth 3 | sort
    echo "Searching for any setup scripts in the repository:"
    find . -name "*setup*" -o -name "*init*" -o -name "*env*" | grep -v ".git" | sort
    exit 1
fi

# Verify that we're in the build directory
if [ ! -d "conf" ]; then
    echo "ERROR: Not in build directory after sourcing setup script"
    echo "Current directory: $(pwd)"
    echo "Directory contents:"
    ls -la
    echo "Trying to find build directory..."
    BUILD_DIR=$(find . -name "conf" -type d | head -n 1)
    if [ -n "$BUILD_DIR" ]; then
        echo "Found potential build directory at: $BUILD_DIR"
        cd "$(dirname "$BUILD_DIR")"
        echo "Changed to directory: $(pwd)"
    else
        echo "Could not find build directory"
        exit 1
    fi
fi

echo "Don't remove: Temp Fix: After Source"

# Check if bitbake is available, try to install it if not
if ! command -v bitbake &> /dev/null; then
    echo "WARNING: bitbake command not found. Attempting to install it..."
    
    # Debug: Check PATH and current directory
    echo "Current PATH: $PATH"
    echo "Current directory: $(pwd)"
    echo "Directory contents:"
    ls -la
    
    # Try to install bitbake
    if install_bitbake; then
        echo "Successfully installed bitbake"
    else
        echo "ERROR: Failed to install bitbake. The Yocto environment may not be properly set up."
        echo "Current PATH: $PATH"
        echo "Current directory: $(pwd)"
        echo "Directory contents:"
        ls -la
        
        # Check if we're in a Yocto environment
        echo "Checking for Yocto environment..."
        if [ -d "poky" ]; then
            echo "Found poky directory, trying to set up environment manually"
            source poky/oe-init-build-env
            if ! command -v bitbake &> /dev/null; then
                echo "ERROR: Still cannot find bitbake after sourcing oe-init-build-env"
                exit 1
            fi
        elif [ -d "layers/poky" ]; then
            echo "Found layers/poky directory, trying to set up environment manually"
            source layers/poky/oe-init-build-env
            if ! command -v bitbake &> /dev/null; then
                echo "ERROR: Still cannot find bitbake after sourcing oe-init-build-env"
                exit 1
            fi
        elif [ -d "../poky" ]; then
            echo "Found ../poky directory, trying to set up environment manually"
            source ../poky/oe-init-build-env
            if ! command -v bitbake &> /dev/null; then
                echo "ERROR: Still cannot find bitbake after sourcing oe-init-build-env"
                exit 1
            fi
        elif [ -d "../layers/poky" ]; then
            echo "Found ../layers/poky directory, trying to set up environment manually"
            source ../layers/poky/oe-init-build-env
            if ! command -v bitbake &> /dev/null; then
                echo "ERROR: Still cannot find bitbake after sourcing oe-init-build-env"
                exit 1
            fi
        else
            echo "ERROR: Could not find poky directory to set up Yocto environment"
            echo "Searching for poky directory:"
            find .. -name "poky" -type d | sort
            exit 1
        fi
    fi
else
    echo "Bitbake is available in PATH"
    which bitbake
    bitbake --version
fi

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

# Check bitbake version
+if command -v bitbake &> /dev/null; then
    echo "Bitbake version:"
    bitbake --version
fi

# Verify we're in the right directory and have the right environment before running bitbake
echo "Pre-bitbake verification:"
echo "Current directory: $(pwd)"
echo "Checking for conf/local.conf:"
if [ -f "conf/local.conf" ]; then
    echo "conf/local.conf exists"
    grep -E "MACHINE|DISTRO" conf/local.conf
else
    echo "ERROR: conf/local.conf does not exist in current directory"
    echo "Directory contents:"
    ls -la
    echo "Trying to find conf/local.conf:"
    find . -name "local.conf" | sort
    
    # Try to find and change to build directory
    BUILD_DIR=$(find . -name "local.conf" -type f -path "*/conf/*" | head -n 1)
    if [ -n "$BUILD_DIR" ]; then
        BUILD_DIR=$(dirname "$BUILD_DIR")
        BUILD_DIR=$(dirname "$BUILD_DIR")
        echo "Found build directory at: $BUILD_DIR"
        cd "$BUILD_DIR"
        echo "Changed to directory: $(pwd)"
    else
        echo "Could not find build directory with conf/local.conf"
        exit 1
    fi
fi

# Check if MACHINE and DISTRO are set in the environment
if [ -z "$MACHINE" ] || [ -z "$DISTRO" ]; then
    echo "WARNING: MACHINE or DISTRO not set in environment"
    echo "Setting from local.conf if possible"
    if [ -f "conf/local.conf" ]; then
        MACHINE_FROM_CONF=$(grep -oP 'MACHINE\s*=\s*"\K[^"]+' conf/local.conf)
        DISTRO_FROM_CONF=$(grep -oP 'DISTRO\s*=\s*"\K[^"]+' conf/local.conf)
        
        if [ -n "$MACHINE_FROM_CONF" ]; then
            export MACHINE="$MACHINE_FROM_CONF"
            echo "Set MACHINE=$MACHINE from conf/local.conf"
        fi
        
        if [ -n "$DISTRO_FROM_CONF" ]; then
            export DISTRO="$DISTRO_FROM_CONF"
            echo "Set DISTRO=$DISTRO from conf/local.conf"
        fi
    fi
fi

# Check if bitbake is in PATH, if not try to find it
if ! command -v bitbake &> /dev/null; then
    echo "WARNING: bitbake not in PATH after environment setup"
    
    # Try to find bitbake in common locations
    BITBAKE_CANDIDATES=(
        "../layers/poky/bitbake/bin/bitbake"
        "../poky/bitbake/bin/bitbake"
        "../../layers/poky/bitbake/bin/bitbake"
        "../../poky/bitbake/bin/bitbake"
    )
    
    for candidate in "${BITBAKE_CANDIDATES[@]}"; do
        if [ -x "$candidate" ]; then
            echo "Found bitbake at $candidate"
            export PATH="$(dirname "$candidate"):$PATH"
            echo "Added $(dirname "$candidate") to PATH"
            break
        fi
    done
    
    # Check if we found bitbake
    if ! command -v bitbake &> /dev/null; then
        echo "ERROR: Could not find bitbake after environment setup"
        echo "Searching for bitbake executable:"
        find .. -name "bitbake" -type f -executable | sort
        exit 1
    fi
fi

# Run bitbake with tee to capture output and timeout
echo "Running bitbake $IMAGE with timeout of ${BUILD_TIMEOUT}s..."
set -o pipefail  # Make sure pipe failures are propagated

# Create a timeout function
timeout_handler() {
    echo "ERROR: Build timed out after ${BUILD_TIMEOUT} seconds"
    ps aux | grep bitbake
    echo "Killing bitbake processes..."
    pkill -f bitbake || true
    exit 124  # Standard timeout exit code
}

# Set up timeout
( sleep ${BUILD_TIMEOUT} && timeout_handler ) &
TIMEOUT_PID=$!

# Verify bitbake is available one last time
if ! command -v bitbake &> /dev/null; then
    echo "CRITICAL ERROR: bitbake command not found just before execution"
    echo "PATH: $PATH"
    echo "Current directory: $(pwd)"
    exit 1
fi

# Run bitbake with explicit path if needed
BITBAKE_CMD=$(which bitbake)
echo "Using bitbake command: $BITBAKE_CMD"
echo "Starting bitbake build at $(date)"
"$BITBAKE_CMD" "$IMAGE" 2>&1 | tee "$BITBAKE_LOG"
BITBAKE_EXIT_CODE=${PIPESTATUS[0]}
echo "Bitbake completed at $(date) with exit code: $BITBAKE_EXIT_CODE"

# Kill the timeout process if bitbake completes
kill $TIMEOUT_PID 2>/dev/null || true

# Check if bitbake failed
if [ $BITBAKE_EXIT_CODE -ne 0 ]; then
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
    elif grep -q "ERROR:" "$BITBAKE_LOG"; then
        echo "Found ERROR messages in the log:"
        grep -n "ERROR:" "$BITBAKE_LOG" | tail -n 20
    elif grep -q "\[ERROR\]" "$BITBAKE_LOG"; then
        echo "Found [ERROR] messages in the log:"
        grep -n "\[ERROR\]" "$BITBAKE_LOG" | tail -n 20
    elif grep -q "fatal:" "$BITBAKE_LOG"; then
        echo "Found fatal error messages in the log:"
        grep -n "fatal:" "$BITBAKE_LOG" | tail -n 20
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
fi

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