class Tesela < Formula
  desc "Keyboard-first tiling window manager for macOS that never hides a window"
  homepage "https://github.com/jonaprieto/tesela"
  url "https://github.com/jonaprieto/tesela/releases/download/v0.16.1/tesela-0.16.1-macos-arm64.tar.gz"
  sha256 "55ea82cc645d9d6d3971e91d623a5ae806fc67da7ce8d5dbe291b4e84d4e06e4"
  license "MIT"

  depends_on arch: :arm64
  depends_on "fd"
  depends_on "jonaprieto/tap/folio"
  depends_on :macos

  def install
    bin.install "tesela"
    prefix.install "tesela.app"
  end

  def caveats
    <<~EOS
      Start it now and at login (it needs macOS 27):
        brew services start tesela
      macOS asks once for Accessibility access. Browser history in the picker
      also needs Full Disk Access for #{opt_bin}/tesela.
      Check setup:
        tesela doctor
      To open it from Finder or Spotlight (Settings, or tesela again after Quit):
        cp -R #{opt_prefix}/tesela.app /Applications/
      Coming from tess, keep your settings with:
        mv ~/.config/tess ~/.config/tesela
    EOS
  end

  service do
    run [opt_bin/"tesela", "serve"]
    keep_alive successful_exit: false
    process_type :interactive
    error_log_path var/"log/tesela.log"
  end

  test do
    assert_equal "tesela #{version}", shell_output("#{bin}/tesela --version").strip
  end
end
