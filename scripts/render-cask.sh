#!/bin/bash
# Called only after verification of the final distribution archive.
set -euo pipefail
[[ $# == 2 && $1 =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && $2 =~ ^[0-9a-f]{64}$ ]] || exit 1
cat <<RUBY
cask "agent-prix" do
  version "$1"
  sha256 "$2"

  url "https://github.com/sepehrrezaei/agent-prix/releases/download/v#{version}/Agent-Prix-#{version}.zip"
  name "Agent Prix"
  desc "Menu bar race tracker for coding agents and usage limits"
  homepage "https://github.com/sepehrrezaei/agent-prix"

  depends_on macos: ">= :sonoma"

  app "Agent Prix.app"

  caveats <<~EOS
    Before uninstalling, open Settings > Teams > Remove connections
    in Agent Prix to remove its hooks from your agents.
  EOS
end
RUBY
