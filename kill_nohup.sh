#!/bin/bash

# Robust script to terminate a process and all its descendants
# Takes a PID as argument and gracefully stops them, then kills if necessary

set -euo pipefail

usage() {
    cat <<EOF
Usage: $0 <PID>

Terminates a process and all its descendant processes.
First attempts graceful termination (SIGTERM), then forces termination (SIGKILL) if needed.

Example:
    $0 3083588

EOF
    exit 1
}

if [[ $# -ne 1 ]]; then
    usage
fi

PID=$1

# Check if PID is a valid number
if ! [[ "$PID" =~ ^[0-9]+$ ]]; then
    echo "Error: PID must be a number"
    exit 1
fi

# Check if process exists
if ! kill -0 "$PID" 2>/dev/null; then
    echo "Error: Process with PID $PID does not exist"
    exit 1
fi

echo "Targeting process $PID and its descendants..."

# Function to get all descendant processes of a given PID
get_descendants() {
    local pid=$1
    local descendants=()
    
    # Find direct children and recursively get their descendants
    local children
    children=$(pgrep -P "$pid" 2>/dev/null || true)
    
    for child in $children; do
        descendants+=("$child")
        # Recursively get descendants of this child
        local grandchildren
        grandchildren=$(get_descendants "$child")
        if [[ -n "$grandchildren" ]]; then
            descendants+=($grandchildren)
        fi
    done
    
    echo "${descendants[@]}"
}

# Get all descendant processes
descendants=($(get_descendants "$PID" || true))

# Create list of all processes to terminate (parent + descendants)
all_pids=("$PID" "${descendants[@]}")

echo "Found ${#all_pids[@]} process(es) to terminate: ${all_pids[*]}"

# Phase 1: Graceful termination
echo "Phase 1: Sending SIGTERM to processes..."
for pid in "${all_pids[@]}"; do
    if kill -0 "$pid" 2>/dev/null; then
        kill -TERM "$pid" 2>/dev/null || true
        echo "  SIGTERM sent to $pid"
    fi
done

# Wait for processes to terminate gracefully
echo "Waiting for graceful termination (5 seconds)..."
sleep 5

# Phase 2: Check which processes are still alive
echo "Checking for remaining processes..."
remaining_pids=()
for pid in "${all_pids[@]}"; do
    if kill -0 "$pid" 2>/dev/null; then
        remaining_pids+=("$pid")
    fi
done

if [[ ${#remaining_pids[@]} -eq 0 ]]; then
    echo "✓ All processes terminated gracefully"
    exit 0
fi

# Phase 3: Force kill remaining processes
echo "Found ${#remaining_pids[@]} process(es) still running. Force killing..."
for pid in "${remaining_pids[@]}"; do
    if kill -0 "$pid" 2>/dev/null; then
        kill -KILL "$pid" 2>/dev/null || true
        echo "  SIGKILL sent to $pid"
    fi
done

# Final verification
echo "Waiting for force kill to take effect (2 seconds)..."
sleep 2

echo "Final check..."
still_alive=()
for pid in "${all_pids[@]}"; do
    if kill -0 "$pid" 2>/dev/null; then
        still_alive+=("$pid")
    fi
done

if [[ ${#still_alive[@]} -eq 0 ]]; then
    echo "✓ All processes successfully terminated"
    exit 0
else
    echo "✗ Warning: Some processes still running: ${still_alive[*]}"
    echo "  These may be zombie processes or require higher privileges to kill"
    exit 1
fi
