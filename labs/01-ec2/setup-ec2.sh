#!/usr/bin/env bash
set -euo pipefail

sudo dnf install -y git java-21-amazon-corretto-devel
git --version
javac -version
