cask "whippet" do
  version "@VERSION@"
  sha256 "@SHA256@"

  url "https://github.com/Zawalid/Whippet/releases/download/v#{version}/Whippet-#{version}.dmg"
  name "Whippet"
  desc "File launcher that finds, previews and acts on files from any app"
  homepage "https://github.com/Zawalid/Whippet"

  depends_on arch: :arm64
  depends_on macos: :tahoe

  app "Whippet.app"

  uninstall quit: "com.zawalid.whippet"

  zap trash: [
    "~/Library/Application Support/Whippet",
    "~/Library/Containers/com.zawalid.whippet.finder",
    "~/Library/Preferences/com.zawalid.whippet.plist",
  ]
end
