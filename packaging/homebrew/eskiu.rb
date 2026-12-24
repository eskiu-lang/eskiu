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
      sha256 "536045c74574e29957f2b4badafd5cf8022eb283e561dc0652cecbdacd9368d1"
    end
    on_intel do
      url "https://github.com/eskiu-lang/eskiu/releases/download/v0.17.1/eskiuc-macos-x86_64.tar.gz"
      sha256 "8c0639e9dd6e9dcc07bd09851ef6095cfcb5a7d8d38384320a5aca4207826af7"
    end
  end

  on_linux do
    on_intel do
      url "https://github.com/eskiu-lang/eskiu/releases/download/v0.17.1/eskiuc-linux-x86_64.tar.gz"
      sha256 "31f2353556fbdfb91cb348602cc2a8522c81e07ff9de553129dd601ae81fa7e1"
    end
    on_arm do
      url "https://github.com/eskiu-lang/eskiu/releases/download/v0.17.1/eskiuc-linux-arm64.tar.gz"
      sha256 "6b99168444b54dde958b279329f4ab26af89c61ca2e53299d5140d04dc5aff5f"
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
