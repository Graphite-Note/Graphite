cask "graphite" do
  version "0.0.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/Graphite-Note/Graphite/releases/download/v#{version}/Graphite-#{version}.zip"
  name "Graphite"
  desc "Note-taking app for Markdown notes and PDFs"
  homepage "https://github.com/Graphite-Note/Graphite"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: :tahoe

  app "Graphite.app"

  uninstall quit: "com.graphite.study"

  # Settings and caches only. The container also holds the Guide vault (Data/Documents), and drafts, recovery
  # copies and signatures (Data/Library/Application Support); iCloud Drive's Graphite folder holds vaults.
  # None of these is listed here, so --zap never deletes a note.
  zap trash: [
    "~/Library/Application Scripts/com.graphite.study",
    "~/Library/Containers/com.graphite.study/Data/Library/Caches",
    "~/Library/Containers/com.graphite.study/Data/Library/HTTPStorages",
    "~/Library/Containers/com.graphite.study/Data/Library/Preferences",
    "~/Library/Containers/com.graphite.study/Data/Library/Saved Application State",
    "~/Library/Containers/com.graphite.study/Data/Library/WebKit",
    "~/Library/Containers/com.graphite.study/Data/tmp",
  ]
end
