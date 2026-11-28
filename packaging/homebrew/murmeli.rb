# Template for Casks/murmeli.rb in nolvane/homebrew-tap. scripts/make-release.sh fills in the version
# and the checksum of the disk image and writes the finished cask to dist/murmeli.rb.
cask "murmeli" do
  version "@VERSION@"
  sha256 "@SHA256@"

  url "https://github.com/nolvane/murmeli/releases/download/v#{version}/Murmeli-#{version}.dmg"
  name "Murmeli"
  desc "On-device speech-to-text dictation"
  homepage "https://github.com/nolvane/murmeli"

  livecheck do
    url "https://github.com/nolvane/murmeli/releases/latest/download/appcast.xml"
    strategy :sparkle, &:short_version
  end

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "Murmeli.app"

  zap trash: [
    "~/Library/Application Support/Murmeli",
    "~/Library/Caches/io.github.nolvane.murmeli",
    "~/Library/HTTPStorages/io.github.nolvane.murmeli",
    "~/Library/Preferences/io.github.nolvane.murmeli.plist",
  ]
end
