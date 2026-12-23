cask "tinysa-screen" do
  # scripts/release.sh puts this cask in the tap (tolgabalci/homebrew-tap) at each release, with its version and sha256.
  version "1.1.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/tolgabalci/tinysa-screen/releases/download/v#{version}/tinySA-Screen-#{version}.zip"
  name "tinySA Screen+"
  desc "Live screen of a tinySA spectrum analyzer, with GIFs, bands and a command line"
  homepage "https://github.com/tolgabalci/tinysa-screen"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :ventura

  app "tinySA Screen+.app"
  binary "#{appdir}/tinySA Screen+.app/Contents/MacOS/tinysa-screen"

  # Up to 1.8.2 the app was "tinySA Screen.app": a hidden link keeps set-ups that name that path working. An older
  # Homebrew has no such steps, and the app makes the link itself as it opens.
  if respond_to?(:postflight_steps)
    postflight_steps do
      unless_path_exists "tinySA Screen.app", base: :appdir do
        symlink "tinySA Screen+.app", "tinySA Screen.app", source_base: :appdir, target_base: :appdir
        run "/usr/bin/chflags", args: ["-h", "hidden", "{{appdir}}/tinySA Screen.app"]
      end
    end

    uninstall_postflight_steps do
      remove "tinySA Screen.app", base: :appdir, symlink_target_contains: "tinySA Screen+.app"
    end
  end

  zap trash: [
    "~/Library/Caches/tinySA Screen",
    "~/Library/Preferences/io.github.tolgabalci.tinysa-screen.plist",
    "~/Library/Saved Application State/io.github.tolgabalci.tinysa-screen.savedState",
  ]
end
