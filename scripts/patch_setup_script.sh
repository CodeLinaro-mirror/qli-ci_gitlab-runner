#!/bin/bash
# This script patches the setup-environment script to prevent it from exiting

# Find the setup-environment script
SETUP_SCRIPT="setup-environment"

if [ ! -L "$SETUP_SCRIPT" ] && [ ! -f "$SETUP_SCRIPT" ]; then
    echo "Error: setup-environment script not found"
    exit 1
fi

# If it's a symlink, get the target
if [ -L "$SETUP_SCRIPT" ]; then
    TARGET_SCRIPT=$(readlink "$SETUP_SCRIPT")
    echo "setup-environment is a symlink to $TARGET_SCRIPT"
    
    # Check if the target exists
    if [ ! -f "$TARGET_SCRIPT" ]; then
        echo "Error: Target script $TARGET_SCRIPT not found"
        exit 1
    fi
    
    # Make a backup of the target script
    cp "$TARGET_SCRIPT" "${TARGET_SCRIPT}.bak"
    echo "Created backup of $TARGET_SCRIPT at ${TARGET_SCRIPT}.bak"
    
    # Modify the target script to remove any exit commands
    # Replace "exit" with "# exit" to comment it out
    sed -i 's/exit /# exit /g' "$TARGET_SCRIPT"
    echo "Modified $TARGET_SCRIPT to prevent exit"
else
    # Make a backup of the script
    cp "$SETUP_SCRIPT" "${SETUP_SCRIPT}.bak"
    echo "Created backup of $SETUP_SCRIPT at ${SETUP_SCRIPT}.bak"
    
    # Modify the script to remove any exit commands
    # Replace "exit" with "# exit" to comment it out
    sed -i 's/exit /# exit /g' "$SETUP_SCRIPT"
    echo "Modified $SETUP_SCRIPT to prevent exit"
fi

echo "Patch completed successfully"