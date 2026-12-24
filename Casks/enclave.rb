cask "enclave" do
  version "0.3.0"
  sha256 "ea033810742d1666bc147d49678c94de993f5f3b66e0fcbaaa236f402f7d45bc"

  url "https://github.com/markushaug/enclave/releases/download/v#{version}/Enclave-v#{version}.dmg"
  name "Enclave"
  desc "Environment trust, endpoint watchdogs & automatic lockdown for macOS"
  homepage "https://github.com/markushaug/enclave"

  depends_on macos: ">= :sonoma"

  app "Enclave.app"
  binary "#{appdir}/Enclave.app/Contents/MacOS/enclavectl"

  zap trash: [
    "~/Library/Application Support/Enclave",
    "~/Library/Preferences/com.mhds.enclave.app.plist",
  ]
end
