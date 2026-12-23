# Homebrew formula for Eskiu. This is the source of truth; copy it to the tap repo
# (homebrew-eskiu/Formula/eskiu.rb) and refresh the sha256 values (macOS arm64 and x86_64, Linux
# x86_64, Linux arm64) from the release's SHA256SUMS on each version bump.
# See packaging/homebrew/README.md.
class Eskiu < Formula
  desc "Self-hosting systems language with a C-style surface and an LLVM backend"
  homepage "https://eskiu-lang.org"
  version "0.17.1"
  license "MIT"

  on_macos do
    on_arm do
      url "https://github.com/eskiu-lang/eskiu/releases/download/v0.17.1/eskiuc-macos-arm64.tar.gz"
      sha256 "4ce14d8c5d22fad73edbf6bb198f7f0f1a96556188dc8e5839e3c6813a8bab47"
    end
    on_intel do
      url "https://github.com/eskiu-lang/eskiu/releases/download/v0.17.1/eskiuc-macos-x86_64.tar.gz"
      sha256 "3f3fcbd6bfed7eb2dd53c180334c340931de569a28f8f8e3b7fe683be29dbe2e"
    end
  end

  on_linux do
    on_intel do
      url "https://github.com/eskiu-lang/eskiu/releases/download/v0.17.1/eskiuc-linux-x86_64.tar.gz"
      sha256 "33f3d4610a347a2a42e21b560a8e1765fe82a7108c0f01f84953ed364e9aa300"
    end
    on_arm do
      url "https://github.com/eskiu-lang/eskiu/releases/download/v0.17.1/eskiuc-linux-arm64.tar.gz"
      sha256 "32bc07601addb0a9012f5ed0de8bf6aab483b85d9d4c3143891ef1762d14d0ce"
    end
  end

  def install
    # Tarball layout: bin/eskiuc + lib/eskiu/stdlib (+ lib/deps bundled dylibs on macOS).
    # eskiuc finds its stdlib relative to its own path, so keep bin/ and lib/ siblings.
    prefix.install "bin", "lib"
  end

  def caveats
    <<~EOS
      eskiuc compiles programs by shelling out to `clang` to link native output.
      Make sure a C toolchain is installed:
        macOS:  xcode-select --install
        Linux:  brew install llvm   (or your distro's clang / gcc)
    EOS
  end

  test do
    assert_match "Eskiu #{version}", shell_output("#{bin}/eskiuc --version")
  end
end
