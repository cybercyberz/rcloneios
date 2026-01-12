#!/bin/bash

# Build script for librclone iOS framework
# This script compiles rclone's Go library for iOS using gomobile

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
BUILD_DIR="$PROJECT_DIR/build"
FRAMEWORKS_DIR="$PROJECT_DIR/Frameworks"
RCLONE_DIR="$BUILD_DIR/rclone"

echo "=== Building librclone for iOS ==="
echo "Project directory: $PROJECT_DIR"
echo "Build directory: $BUILD_DIR"

# Check for Go installation
if ! command -v go &> /dev/null; then
    echo "Error: Go is not installed. Please install Go 1.21 or later."
    echo "Visit: https://go.dev/dl/"
    exit 1
fi

GO_VERSION=$(go version | awk '{print $3}' | sed 's/go//')
echo "Go version: $GO_VERSION"

# Create build directory
mkdir -p "$BUILD_DIR"
mkdir -p "$FRAMEWORKS_DIR"

# Install gomobile if not present
if ! command -v gomobile &> /dev/null; then
    echo "Installing gomobile..."
    go install golang.org/x/mobile/cmd/gomobile@latest
    go install golang.org/x/mobile/cmd/gobind@latest
fi

# Add Go bin to PATH
export PATH="$PATH:$(go env GOPATH)/bin"

# Initialize gomobile (downloads Android/iOS SDKs)
echo "Initializing gomobile..."
gomobile init

# Clone rclone if not present
if [ ! -d "$RCLONE_DIR" ]; then
    echo "Cloning rclone..."
    git clone --depth 1 https://github.com/rclone/rclone.git "$RCLONE_DIR"
else
    echo "Updating rclone..."
    cd "$RCLONE_DIR"
    git pull
fi

cd "$RCLONE_DIR"

# Build the iOS framework
echo "Building iOS framework..."
echo "This may take several minutes..."

gomobile bind \
    -v \
    -target=ios \
    -o "$FRAMEWORKS_DIR/Gomobile.xcframework" \
    github.com/rclone/rclone/librclone/gomobile

if [ -d "$FRAMEWORKS_DIR/Gomobile.xcframework" ]; then
    echo ""
    echo "=== Build successful! ==="
    echo "Framework created at: $FRAMEWORKS_DIR/Gomobile.xcframework"
    echo ""
    echo "Next steps:"
    echo "1. Open the Xcode project"
    echo "2. Add Gomobile.xcframework to your project:"
    echo "   - Drag the framework into Xcode"
    echo "   - Or: Target -> General -> Frameworks -> Add -> Add Other"
    echo "3. Ensure 'Embed & Sign' is selected for the framework"
    echo ""
else
    echo "Error: Framework was not created"
    exit 1
fi
