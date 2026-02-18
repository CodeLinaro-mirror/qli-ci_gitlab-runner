#!/bin/bash
# Debug script to help diagnose repo sync issues

# Create a temporary directory
TEMP_DIR=$(mktemp -d)
cd "$TEMP_DIR"

# Clone the repo
echo "Initializing repo in $TEMP_DIR"
repo init -u "https://github.com/qualcomm-linux/qcom-manifest" -b "qcom-linux-scarthgap" -m "qcom-6.6.116-QLI.1.7-Ver.1.0_qim-product-sdk-2.2.0.xml"
echo "Repo initialized"

# Sync repo (limited to metadata only for speed)
echo "Syncing repo (metadata only)"
repo sync -n

# List top-level directories and files
echo "Top-level directories and files:"
ls -la

# Find setup scripts
echo "Setup scripts found:"
find . -name "setup-environment.sh" -o -name "oe-init-build-env" | sort

# Check for README or documentation
echo "README files found:"
find . -name "README*" | sort

# Clean up
cd -
rm -rf "$TEMP_DIR"