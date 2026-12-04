# Homebrew cask for NBar. The release workflow updates version and sha256.
#
#   brew tap jackzhoumg/nbar https://github.com/jackzhoumg/nbar
#   brew trust jackzhoumg/nbar
#   brew install --cask nbar
cask "nbar" do
  version "1.1.0"
  sha256 "e9827911a7f977b4aa33ff2a31bc060d37e5e25564b164462c1a6ff9668aa337"

  url "https://github.com/jackzhoumg/nbar/releases/download/v#{version}/NBar-#{version}.zip"
  name "NBar"
  desc "Collapse menu bar icons into a searchable vertical list"
  homepage "https://github.com/jackzhoumg/nbar"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "NBar.app"

  uninstall quit: "io.github.jackzhoumg.nbar"

  zap trash: "~/Library/Preferences/io.github.jackzhoumg.nbar.plist"

  caveats <<~EOS
    NBar needs Accessibility permission to read and open menu bar icons.
    Its first-run guide walks you through it.

    NBar is signed with the project's own certificate, not an Apple
    Developer ID. If macOS says NBar cannot be opened, allow it once in
    System Settings → Privacy & Security → Open Anyway. The permission
    is kept across updates.
  EOS
end
