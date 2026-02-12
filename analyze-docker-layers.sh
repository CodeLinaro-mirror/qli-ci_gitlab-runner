#!/bin/bash
# Script to analyze Docker image layers and identify optimization opportunities

# Usage: ./analyze-docker-layers.sh [image_name]

IMAGE_NAME=${1:-qcom-6.6.116-qli.1.7-ver.1.0_qim-product-sdk-2.2.0_20.04}
OUTPUT_FILE="docker-layers-analysis-$(date +%Y%m%d-%H%M%S).txt"

# Check if Docker is running
if ! docker info >/dev/null 2>&1; then
  echo "Error: Docker is not running or you don't have permission to access it."
  exit 1
fi

# Check if image exists
if ! docker image inspect "$IMAGE_NAME" >/dev/null 2>&1; then
  echo "Error: Image '$IMAGE_NAME' not found."
  exit 1
fi

echo "Analyzing Docker image: $IMAGE_NAME"
echo "Results will be saved to $OUTPUT_FILE"

# Get image details
echo "=== Docker Image Details ===" | tee "$OUTPUT_FILE"
docker image inspect "$IMAGE_NAME" --format '{{.Id}}' | tee -a "$OUTPUT_FILE"
docker image inspect "$IMAGE_NAME" --format '{{.Size}}' | awk '{ printf "Size: %.2f MB\n", $1/1024/1024 }' | tee -a "$OUTPUT_FILE"
echo "" | tee -a "$OUTPUT_FILE"

# Analyze layers
echo "=== Layer Analysis ===" | tee -a "$OUTPUT_FILE"
docker history --no-trunc --format "{{.Size}}\t{{.CreatedBy}}" "$IMAGE_NAME" | \
  awk 'BEGIN {total=0} {size=$1; $1=""; cmd=$0; total+=size; printf "%.2f MB\t%s\n", size/1024/1024, cmd}' | \
  tee -a "$OUTPUT_FILE"
echo "" | tee -a "$OUTPUT_FILE"

# Find largest layers
echo "=== Top 5 Largest Layers ===" | tee -a "$OUTPUT_FILE"
docker history --no-trunc --format "{{.Size}}\t{{.CreatedBy}}" "$IMAGE_NAME" | \
  awk '{size=$1; $1=""; cmd=$0; print size "\t" cmd}' | \
  sort -nr | head -5 | \
  awk '{printf "%.2f MB\t%s\n", $1/1024/1024, substr($0, index($0,$2))}' | \
  tee -a "$OUTPUT_FILE"
echo "" | tee -a "$OUTPUT_FILE"

# Identify potential optimizations
echo "=== Optimization Recommendations ===" | tee -a "$OUTPUT_FILE"

# Check for multiple RUN commands that could be combined
RUN_COUNT=$(docker history --no-trunc "$IMAGE_NAME" | grep -c "RUN")
if [ "$RUN_COUNT" -gt 5 ]; then
  echo "- Consider combining multiple RUN commands to reduce layer count ($RUN_COUNT found)" | tee -a "$OUTPUT_FILE"
fi

# Check for package installations without cleanup
APT_INSTALL_COUNT=$(docker history --no-trunc "$IMAGE_NAME" | grep -c "apt-get install")
APT_CLEAN_COUNT=$(docker history --no-trunc "$IMAGE_NAME" | grep -c "apt-get clean")
if [ "$APT_INSTALL_COUNT" -gt "$APT_CLEAN_COUNT" ]; then
  echo "- Some package installations may not be cleaning up apt caches" | tee -a "$OUTPUT_FILE"
fi

# Check for large files in the image
echo "- Checking for large files in the image..." | tee -a "$OUTPUT_FILE"
CONTAINER_ID=$(docker create "$IMAGE_NAME")
docker export "$CONTAINER_ID" | tar -tvf - | sort -k 3 -nr | head -10 | \
  awk '{printf "  %s\t%.2f MB\t%s\n", $1, $3/1024/1024, $6}' | tee -a "$OUTPUT_FILE"
docker rm "$CONTAINER_ID" > /dev/null

echo "" | tee -a "$OUTPUT_FILE"
echo "Analysis complete. See $OUTPUT_FILE for details."