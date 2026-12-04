# mise-msvc

A [mise](https://mise.jdx.dev) tool plugin that finds an MSVC toolset and a Windows SDK in an installed Visual Studio or its Build Tools, by their versions, and hands on the environment that builds with them to every command mise starts. That is the environment Visual Studio's `vcvarsall.bat` sets up for a developer shell, without opening one. It downloads nothing: Visual Studio comes from Microsoft's installer, and the plugin only finds it.

## Use

```toml
[plugins]
msvc = "https://github.com/omergoktas/mise-msvc#<full commit SHA>"

[tools]
msvc = { version = "14.44", sdk = "10.0.22621.0", os = ["windows"] }
```

Pin the plugin by a full commit SHA, as above, so every machine runs the same plugin code; `mise.lock` records the version alone. To find Visual Studio only when a build needs it, make the tool lazy, waiting on the plugin's own program: `lazy = true, lazy_bins = ["msvc-env"]`.

The version is the toolset's, such as `14.44`, which selects the newest installed 14.44.x, or a whole one, such as `14.44.35207`. Any edition of Visual Studio serves, Build Tools included, and the first install that holds the newest matching toolset wins. `mise ls-remote msvc` lists the toolset versions installed.

## Options

- **`sdk`:** the Windows SDK version, such as `10.0.22621.0`. Left out, the newest installed SDK is taken.
- **`env`:** what to hand on, `vcvars` (the default) or `paths`; see below.
- **`target`:** the architecture to build for, `x64`, `arm64` or `x86`. Left out, it is this machine's own.
- **`prerelease`:** `true` lets a Preview of Visual Studio count.

## What It Hands On

With **`env = "vcvars"`**, everything a build needs, as `vcvarsall.bat` sets it for the toolset, the SDK and the target. The plugin runs `vcvarsall.bat` once, when the tool installs, and keeps the result in its install folder, so a command pays nothing for it afterwards:

- `INCLUDE`, `EXTERNAL_INCLUDE`, `LIB` and `LIBPATH`, which `cl`, `link`, `rc` and clang-cl read;
- Microsoft's folder and version variables: `VSINSTALLDIR`, `VisualStudioVersion`, `VCINSTALLDIR`, `VCToolsInstallDir`, `VCToolsVersion`, `VCToolsRedistDir`, `WindowsSdkDir`, `WindowsSDKVersion`, `WindowsSDKLibVersion`, `WindowsSdkBinPath`, `WindowsSdkVerBinPath`, `WindowsLibPath`, `UniversalCRTSdkDir`, `UCRTVersion`, `VSCMD_ARG_HOST_ARCH` and `VSCMD_ARG_TGT_ARCH`, each spelled as `vcvarsall.bat` spells it, trailing backslash included;
- the toolset's and the SDK's `bin` folders on `PATH`, with `cl`, `link`, `rc` and `mt`, and the install's own `bin`, with `msvc-env`, which prints what the install recorded. The other folders `vcvarsall.bat` adds, Visual Studio's own CMake, Ninja, Git, vcpkg and LLVM among them, stay out, so they never stand in front of a project's own tools.

With **`env = "paths"`**, the folder and version variables and the `PATH` folders alone, worked out without running `vcvarsall.bat`, and no `INCLUDE`, `LIB` or `LIBPATH`. This suits a build that names the folders itself, such as clang-cl with `/vctoolsdir`, `/winsdkdir` and `/winsdkversion` and lld-link with `/vctoolsdir:`, `/winsdkdir:` and `/winsdkversion:`, so that its build tree depends on no environment once configured.

## What Happens When

- **The toolset or the SDK is missing:** the install stops and lists what it found. `vcvarsall.bat` itself would go on with other versions; the plugin checks its result and stops instead.
- **An option changes, or the toolset or the SDK goes away,** say after a Visual Studio update: the next `mise install`, or a command that installs tools on its own, selects anew.
- **On Linux or macOS:** the install stops; limit the tool with `os = ["windows"]`.

## Requirements

Windows, Visual Studio 2017 or newer, or its Build Tools, with the C++ build tools of the toolset and the SDK, and mise 2026.12.2 or newer, the version it was tested with.

## Testing

Link the working copy in a mise of its own, so it cannot replace a plugin you use, with a shims folder of its own as well:

```sh
export MISE_DATA_DIR=$(mktemp -d) MISE_CACHE_DIR=$(mktemp -d) MISE_CONFIG_DIR=$(mktemp -d) MISE_SHIMS_DIR=$(mktemp -d)
mise plugins link msvc .
mise ls-remote msvc
mise install msvc@14.44 && mise exec msvc@14.44 -- cl
```

## License

MIT
