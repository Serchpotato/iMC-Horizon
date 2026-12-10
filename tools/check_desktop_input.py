#!/usr/bin/env python3
"""Type-check the iOS adapter and run its key mapping test without the game build.

Requires Rust with the aarch64-apple-ios standard library installed. No Apple SDK
is required for this Rust-only check. Native bridge syntax/link checks need Xcode.
"""
from pathlib import Path
import shutil
import subprocess
import tempfile


def main():
    root = Path(__file__).resolve().parents[1]
    winit = root / "horizon/third_party/winit"
    with tempfile.TemporaryDirectory(prefix="imc-input-check-") as temporary:
        scratch = Path(temporary)
        isolated = scratch / "winit"
        shutil.copytree(winit, isolated, ignore=shutil.ignore_patterns("target"))
        subprocess.run([
            "cargo", "check", "--manifest-path", str(isolated / "Cargo.toml"),
            "--lib", "--target", "aarch64-apple-ios",
        ], check=True)
        harness = scratch / "keymap"
        (harness / "src").mkdir(parents=True)
        (harness / "Cargo.toml").write_text(
            '[package]\nname="imc-input-keymap-check"\nversion="0.1.0"\nedition="2021"\n'
            '[dependencies]\nbitflags="2"\nsmol_str="0.2"\n', encoding="utf-8")
        # Import the production mapping and winit's real types, with no copied
        # implementation, fake key enums or dependencies on gameplay resources.
        (harness / "src/lib.rs").write_text(
            '#![allow(dead_code, unexpected_cfgs)]\n'
            f'#[path="{isolated.as_posix()}/src/keyboard.rs"]\nmod keyboard;\n'
            f'#[path="{isolated.as_posix()}/src/platform_impl/ios/desktop_keymap.rs"]\n'
            'mod desktop_keymap;\n', encoding="utf-8")
        subprocess.run([
            "cargo", "test", "--manifest-path", str(harness / "Cargo.toml"), "--lib",
        ], check=True)
    print("iOS Rust adapter and physical key mapping checks passed.")


if __name__ == "__main__":
    main()
