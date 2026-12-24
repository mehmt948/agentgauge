#!/bin/zsh
# Prints the Homebrew cask for a released DMG (goes to Casks/agentgauge.rb in the homebrew-tap repo).
# Usage: scripts/make-cask.sh <version> <sha256>   (env REPO=owner/name, default mehmt948/agentgauge)
set -euo pipefail

VERSION=${1:?usage: scripts/make-cask.sh <version> <sha256>}
SHA256=${2:?usage: scripts/make-cask.sh <version> <sha256>}
REPO=${REPO:-mehmt948/agentgauge}

cat <<EOF
cask "agentgauge" do
  version "$VERSION"
  sha256 "$SHA256"

  url "https://github.com/$REPO/releases/download/v#{version}/AgentGauge-#{version}.dmg"
  name "AgentGauge"
  desc "Show Codex plan limits and Claude Code activity for local profiles"
  homepage "https://github.com/$REPO"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "AgentGauge.app"

  # The app is ad-hoc signed, not notarized: drop the quarantine flag before it is moved
  # to Applications so Gatekeeper doesn't block it.
  preflight_steps do
    run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "AgentGauge.app"],
                          chdir: ".", writable_paths: ["AgentGauge.app"]
  end

  zap trash: "~/Library/Preferences/io.github.mehmt948.agentgauge.plist"
end
EOF
