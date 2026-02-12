#!/bin/bash
# Script to monitor Docker build performance

# Usage: ./monitor-docker-build.sh [container_name]

CONTAINER_NAME=${1:-build}
INTERVAL=5  # seconds
OUTPUT_FILE="docker-build-stats-$(date +%Y%m%d-%H%M%S).csv"

# Check if Docker is running
if ! docker info >/dev/null 2>&1; then
  echo "Error: Docker is not running or you don't have permission to access it."
  exit 1
fi

# Check if container exists
if ! docker ps -a | grep -q "$CONTAINER_NAME"; then
  echo "Error: Container '$CONTAINER_NAME' not found."
  exit 1
fi

# Create CSV header
echo "Timestamp,CPU%,Memory_Usage,Memory_Limit,Memory%,Network_In,Network_Out,Block_In,Block_Out" > "$OUTPUT_FILE"

echo "Starting monitoring of container '$CONTAINER_NAME'. Press Ctrl+C to stop."
echo "Results will be saved to $OUTPUT_FILE"

# Monitor container stats
while true; do
  # Get container stats in CSV format
  STATS=$(docker stats --no-stream --format "{{.CPUPerc}},{{.MemUsage}},{{.MemPerc}},{{.NetIO}},{{.BlockIO}}" "$CONTAINER_NAME")
  
  # Parse stats
  CPU_PERC=$(echo "$STATS" | cut -d',' -f1)
  MEM_USAGE=$(echo "$STATS" | cut -d',' -f2 | sed 's/\/.*//' | sed 's/ //g')
  MEM_LIMIT=$(echo "$STATS" | cut -d',' -f2 | sed 's/.*\///' | sed 's/ //g')
  MEM_PERC=$(echo "$STATS" | cut -d',' -f3)
  NET_IO=$(echo "$STATS" | cut -d',' -f4)
  NET_IN=$(echo "$NET_IO" | sed 's/\/.*//' | sed 's/ //g')
  NET_OUT=$(echo "$NET_IO" | sed 's/.*\///' | sed 's/ //g')
  BLOCK_IO=$(echo "$STATS" | cut -d',' -f5)
  BLOCK_IN=$(echo "$BLOCK_IO" | sed 's/\/.*//' | sed 's/ //g')
  BLOCK_OUT=$(echo "$BLOCK_IO" | sed 's/.*\///' | sed 's/ //g')
  
  # Get timestamp
  TIMESTAMP=$(date +"%Y-%m-%d %H:%M:%S")
  
  # Write to CSV
  echo "$TIMESTAMP,$CPU_PERC,$MEM_USAGE,$MEM_LIMIT,$MEM_PERC,$NET_IN,$NET_OUT,$BLOCK_IN,$BLOCK_OUT" >> "$OUTPUT_FILE"
  
  # Print current stats
  echo -e "\033[2K\r[$TIMESTAMP] CPU: $CPU_PERC | Memory: $MEM_USAGE / $MEM_LIMIT ($MEM_PERC) | Net I/O: $NET_IN / $NET_OUT | Block I/O: $BLOCK_IN / $BLOCK_OUT"
  
  sleep $INTERVAL
done