class GraphiteCli < Formula
  desc "Check and change Obsidian and Graphite vaults"
  homepage "https://github.com/Graphite-Note/Graphite"
  url "https://github.com/Graphite-Note/Graphite/releases/download/graphite-cli-0.0.0/graphite-cli-0.0.0.zip"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"
  license "Apache-2.0"

  livecheck do
    url :stable
    regex(/^graphite-cli-(\d+(?:\.\d+)+)$/i)
    strategy :github_releases
  end

  depends_on arch: :arm64
  depends_on macos: :tahoe

  def install
    bin.install "graphite"
    prefix.install "licenses"
    pkgshare.install "graphite-vault"
    generate_completions_from_executable(bin/"graphite", "completions")
  end

  def caveats
    <<~TEXT
      A skill and a hook for Claude Code are in
        #{opt_pkgshare}/graphite-vault
      How to turn them on: https://github.com/Graphite-Note/Graphite/blob/main/Docs/Agent-CLI.md
    TEXT
  end

  test do
    (testpath/"Vault/.obsidian").mkpath
    (testpath/"Vault/Target.md").write "# Heading\n"
    (testpath/"Vault/Note.md").write "[[Target#Heading]]\n"
    system bin/"graphite", "check", testpath/"Vault"

    (testpath/"Vault/Broken.md").write "[[Missing]]\n"
    assert_match "unresolved-link", shell_output("#{bin}/graphite check #{testpath}/Vault", 1)
  end
end
