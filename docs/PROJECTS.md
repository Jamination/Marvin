# From an empty folder to a playable build

With a compiler built from this checkout, run these commands in the parent directory of your new game.

```sh
marvin new Orbit --template game3d
cd Orbit
marvin run
```

Space or controller A pauses the rotation. Escape quits. The template needs a Vulkan 1.3 device and a desktop window. For a short startup check, use `marvin run -- --smoke`. For software rendering try `--template game2d` and move the square with the arrow keys.

The default template is `empty`. The `library` template has a public function and a unit test. Use `marvin test` or `marvin check` there. A library needs an executable entry point before you can run or package it. The [templates](../templates/) are ordinary source files embedded when the compiler builds. Edit your generated copies freely. Creation refuses an existing directory.

## Optional project settings

The compiler reads `marvin.toml` in the current directory when you omit the source path from `build`, `run`, `debug`, `test` or `check`. An explicit source path bypasses the project, including shader builds. Project files use the simple section and key/value subset understood by [std.asset](std/asset.md). Use one key per line with plain quoted strings or booleans. Full TOML syntax such as arrays and multi-line strings is outside this subset.

```toml
[project]
name = "Orbit"
version = "0.1.0"
entry = "src/main.marv"

[build]
optimize = true
# icon = "game.ico"

[assets]
directory = "assets"

[shaders]
directory = "shaders"
```

Only the project name and relative entry path are required. Use letters, digits, hyphens and underscores in the name. Build products go in `build/`. Override the executable path with `-o`. Use `optimize = false` for development or pass an explicit optimization level.

Every project invocation rebuilds the shader directory's top-level Marvin files in sorted order. A file named `mesh.marv` supplies `vertex` and `fragment` functions and produces `build/mesh.vert.spv` and `build/mesh.frag.spv`. A file named `lighting_compute.marv` supplies `compute` and produces `build/lighting_compute.spv`. Keep include-only helpers in a subdirectory. A shader error stops the build. The 3D starter uses `embed` so its binaries carry the shaders. See the [shader guide](SHADERS.md) and [display API](std/display.md).

## Debugging

```sh
marvin debug
marvin debug src/other.marv -- argument
```

This is an x86-64 debug run with symbols, optimization level zero by default, bounds and division checks, stack traces, released-memory checking and a request for Vulkan validation in std.gpu. It rejects `--unchecked`. The environment applies to the child process. Check `d.scene.gpu.validation` to see whether the Khronos validation layer was available. Use a release build for timing. The memory checker detects many lifetime errors involving marks, frames and regions. It cannot validate arbitrary raw pointers. See [memory management](MEMORY.md).

## Distribution

```sh
marvin package --target linux
marvin package --target windows
marvin package --all-targets --zip
```

The default target is the host OS. Packages target x86-64 Linux and Windows. Each build uses -O2 with checks enabled. Windows packages use the project name and numeric version for the executable metadata, plus the optional ICO file. The compiler copies the configured top-level asset directory and optional LICENSE file. It rejects links and special files. Run the game with its package folder as the working directory for relative asset paths.

Each package has its own folder such as `dist/Orbit-linux-x64/`. The hidden .marvin-package file identifies a managed folder. A successful replacement moves the previous folder to a unique backup under build/. Failed builds may leave a hidden staging directory in dist/. Remove old backups when no longer needed. A directory without the matching marker is never replaced.

Append `--zip` to also write a sorted, uncompressed ZIP32 archive with fixed timestamps and Unix executable permissions. This overwrites the corresponding dist archive. It assembles the archive in memory and omits empty directories. For large games use the folder directly. Package dependencies such as GPU drivers, Vulkan loaders and any third-party DLLs remain the developer's responsibility. The command does not install anything on the player's system.
