# mise-msvc

A [mise](https://mise.jdx.dev) environment plugin that finds an MSVC toolset and a Windows SDK in an installed Visual Studio or its Build Tools, by their versions, and hands on the environment that builds with them to every command mise starts. That is the environment Visual Studio's `vcvarsall.bat` sets up for a developer shell, without opening one. It installs nothing: Visual Studio comes from Microsoft's installer, and the plugin only finds it.

## Use

```toml
[plugins]
msvc = "https://github.com/omergoktas/mise-msvc/archive/<full commit SHA>.zip"

[env]
_.msvc = { version = "14.44", sdk = "10.0.22621.0" }
```

Or for one task alone, in the task's own `env`:

```toml
[tasks.build-windows]
env._.msvc = { version = "14.44", sdk = "10.0.22621.0" }
run = "cl"
```

Pin the plugin by a full commit SHA, as above, so every machine runs the same plugin code. The archive URL needs no git on the machine, which a `#<commit>` git URL does. mise keeps an installed plugin when its URL changes, so after moving the pin, run `mise plugins install --force msvc <new URL>` on each machine. On Linux and macOS the plugin hands on nothing, so a task that runs on every system can name it.

The version is the toolset's, such as `14.44`, which selects the newest installed 14.44.x, or a whole one, such as `14.44.35207`. Any edition of Visual Studio serves, Build Tools included, and the first install that holds the newest matching toolset wins.

## Options

- **`sdk`:** the Windows SDK version, such as `10.0.22621.0`. Left out, the newest installed SDK is taken.
- **`env`:** what to hand on, `vcvars` (the default) or `paths`; see below.
- **`target`:** the architecture to build for, `x64`, `arm64` or `x86`. Left out, it is this machine's own.
- **`prerelease`:** `true` lets a Preview of Visual Studio count.

## What It Hands On

With **`env = "vcvars"`**, everything a build needs, as `vcvarsall.bat` sets it for the toolset, the SDK and the target. The plugin runs `vcvarsall.bat` once for a set of options and keeps the result in its cache folder, `$MISE_CACHE_DIR/plugins/msvc`, so a command pays nothing for it afterwards, until the toolset's compiler for the target or the SDK goes away, say after a Visual Studio update, or `mise cache clear` empties the folder:

- `INCLUDE`, `EXTERNAL_INCLUDE`, `LIB` and `LIBPATH`, which `cl`, `link`, `rc` and clang-cl read;
- Microsoft's folder and version variables: `VSINSTALLDIR`, `VisualStudioVersion`, `VCINSTALLDIR`, `VCToolsInstallDir`, `VCToolsVersion`, `VCToolsRedistDir`, `WindowsSdkDir`, `WindowsSDKVersion`, `WindowsSDKLibVersion`, `WindowsSdkBinPath`, `WindowsSdkVerBinPath`, `WindowsLibPath`, `UniversalCRTSdkDir`, `UCRTVersion`, `VSCMD_ARG_HOST_ARCH` and `VSCMD_ARG_TGT_ARCH`, each spelled as `vcvarsall.bat` spells it, trailing backslash included;
- the plugin's own `MSVC_TOOLS_DIR`, `MSVC_WINSDK_DIR` and `MSVC_WINSDK_VERSION`: the toolset's folder, the SDK's root and the SDK's version, with forward slashes and no trailing slash, for a build that passes them to a compiler, where a quoted path that ends in a backslash would escape its own quote;
- the toolset's and the SDK's `bin` folders on `PATH`, with `cl`, `link`, `rc` and `mt`. The other folders `vcvarsall.bat` adds, Visual Studio's own CMake, Ninja, Git, vcpkg and LLVM among them, stay out, so they never stand in front of a project's own tools.

With **`env = "paths"`**, the folder and version variables, the plugin's own three and the `PATH` folders alone, worked out without running `vcvarsall.bat`, and no `INCLUDE`, `LIB` or `LIBPATH`. This suits a build that names the folders itself, such as clang-cl with `/vctoolsdir`, `/winsdkdir` and `/winsdkversion` and lld-link with `/vctoolsdir:`, `/winsdkdir:` and `/winsdkversion:`, so that its build tree depends on no environment once configured.

## What Happens When

- **The toolset or the SDK is missing:** the command stops and lists what it found. `vcvarsall.bat` itself would go on with other versions; the plugin checks its result and stops instead.
- **An option changes:** the new set of options gets a result of its own.
- **The toolset's compiler for the target or the SDK goes away,** say after a Visual Studio update: the next command selects anew.

## Requirements

Windows, Visual Studio 2017 or newer, or its Build Tools, with the C++ build tools of the toolset and the SDK, and mise 2026.12.2 or newer, the version it was tested with.

## License

MIT
