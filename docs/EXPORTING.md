# Building Linux and Windows exports

This guide documents repeatable **Linux x86_64** and **Windows x86_64** release exports for the Rush Protocol prototype. It does not designate the project as release-ready. Do not publish or redistribute game binaries while the license decision tracked in [issue #44](https://github.com/Mr1Err0r1/rush_protocol/issues/44) is unresolved.

## Requirements

- Godot **4.7.2.stable** (the exact project/CI version).
- The matching **4.7.2.stable export templates** installed in Godot. Use the official [Godot 4.7.2 archive page](https://godotengine.org/download/archive/4.7.2-stable/) and select the Export templates download. Do not mix templates from another Godot version.
- Linux: a Linux x86_64 host can build both targets. Windows users can run these commands in PowerShell with Godot on `PATH`, or use the Godot editor export menu.

## Install templates

In the Godot editor, choose **Editor → Manage Export Templates → Download and Install** for 4.7.2.stable. Alternatively, download the official `.tpz` archive, open **Editor → Manage Export Templates → Install from File**, and select it. Confirm that the editor reports templates installed for the exact engine version.

## One-command export

From the repository root on Linux, run:

```sh
GODOT_BIN=godot bash scripts/release/export-linux-windows.sh
```

`GODOT_BIN` may be set to the absolute path of the Godot executable. The script verifies the engine version, performs a headless editor import, then exports both release presets. Outputs are ignored by Git:

- Linux package: `.export/linux/Rush_Protocol.x86_64` **and** `.export/linux/Rush_Protocol.pck`
- Windows package: `.export/windows/Rush_Protocol.exe` **and** `.export/windows/Rush_Protocol.pck`

Keep each executable beside its matching `.pck` when copying or packaging it; the PCK contains the game resources. The Linux preset targets x86_64, so a headless launch requires an x86_64 Linux host (or a suitable emulator).

On Windows PowerShell, the same steps can be run individually (the output directories must exist):

```powershell
New-Item -ItemType Directory -Force .export/linux, .export/windows | Out-Null
godot --headless --editor --path . --quit
godot --headless --path . --export-release "Linux/X11" ".export/linux/Rush_Protocol.x86_64"
godot --headless --path . --export-release "Windows Desktop" ".export/windows/Rush_Protocol.exe"
```

The presets are in `export_presets.cfg`. They use x86_64 release templates and include project resources. The output paths are relative to the repository; generated `.export/` contents are intentionally not committed.

## Verify the files

On Linux, check that all four package files are non-empty and that the target binaries have the expected formats:

```sh
test -s .export/linux/Rush_Protocol.x86_64 && test -s .export/linux/Rush_Protocol.pck
test -s .export/windows/Rush_Protocol.exe && test -s .export/windows/Rush_Protocol.pck
file .export/linux/Rush_Protocol.x86_64 .export/windows/Rush_Protocol.exe
```

On an x86_64 Linux host, run the Linux build headlessly as a basic packaged-project smoke check (the matching PCK must remain beside it):

```sh
.export/linux/Rush_Protocol.x86_64 --headless --quit
```

A successful export and headless launch do not replace interactive gameplay, graphics/audio QA, or native Windows testing. Windows builds should be launched on Windows before any eventual distribution. For project regression and scene smoke tests, see the commands in the main [README](../README.md).

## Reproducibility notes

Keep the Godot executable and export templates on the same exact version, use the committed presets and script, and start from a clean Git checkout. The script makes the build steps repeatable; it does not promise byte-for-byte identical binaries across operating systems, engine builds, or different environments. Record the Git commit, Godot version, target platform, and SHA-256 hashes when preparing an authorized test package. Do not call a test artifact a public release until issue #44 is resolved and the project has passed release QA.
