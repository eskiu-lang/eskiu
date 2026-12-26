# Homebrew formula for Eskiu. This is the source of truth; copy it to the tap repo
# (homebrew-eskiu/Formula/eskiu.rb) and refresh the sha256 values (macOS arm64 and x86_64, Linux
# x86_64, Linux arm64) from the release's SHA256SUMS on each version bump.
# See packaging/homebrew/README.md.
class Eskiu < Formula
  desc "Self-hosting systems language with a C-style surface and an LLVM backend"
  homepage "https://eskiu-lang.org"
  version "0.18.0"
  license "MIT"

  on_macos do
    on_arm do
      url "https://github.com/eskiu-lang/eskiu/releases/download/v0.18.0/eskiuc-macos-arm64.tar.gz"
      sha256 "fa4e9169f66560fd422db2c3784e9d8e5ab8e1d43065b47c3eb20368f4ab862a"
    end
    on_intel do
      url "https://github.com/eskiu-lang/eskiu/releases/download/v0.18.0/eskiuc-macos-x86_64.tar.gz"
      sha256 "ce1f6475f424ca1d8834c5c94928a6db58f90396b1cee9ace1087f8d6ed3d666"
    end
  end

  on_linux do
    on_intel do
      url "https://github.com/eskiu-lang/eskiu/releases/download/v0.18.0/eskiuc-linux-x86_64.tar.gz"
      sha256 "e93db09be75d246328ab301cfea167a92bc90c60e74bf9fcc41bb135cc4bea39"
    end
    on_arm do
      url "https://github.com/eskiu-lang/eskiu/releases/download/v0.18.0/eskiuc-linux-arm64.tar.gz"
      sha256 "9e1c6b96256e00e58d6172e9d1d01b5700e475c54ee8090c1be0cbd264c202d8"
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
