-- mise-msvc, https://github.com/omergoktas/mise-msvc
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Finding Visual Studio, its MSVC toolsets and the Windows SDKs, and working
-- out the environment that builds with one of each, kept in the plugin's
-- cache folder by the options that asked for it.

local cmd = require("cmd")
local file = require("file")
local json = require("json")
local log = require("log")

local M = {}


-- The variables a build reads beside PATH, each as vcvarsall.bat sets it.
-- The four of the compiler and the linker come only from vcvarsall.bat; the
-- rest name folders and versions.
local COMPILER_VARIABLES = { "INCLUDE", "EXTERNAL_INCLUDE", "LIB", "LIBPATH" }
local FOLDER_VARIABLES = {
    "VSINSTALLDIR",
    "VisualStudioVersion",
    "VCINSTALLDIR",
    "VCToolsInstallDir",
    "VCToolsVersion",
    "VCToolsRedistDir",
    "WindowsSdkDir",
    "WindowsSDKVersion",
    "WindowsSDKLibVersion",
    "WindowsSdkBinPath",
    "WindowsSdkVerBinPath",
    "WindowsLibPath",
    "UniversalCRTSdkDir",
    "UCRTVersion",
    "VSCMD_ARG_HOST_ARCH",
    "VSCMD_ARG_TGT_ARCH",
}

-- The last part of a path.
local function base_name(path)
    return path:match("([^\\/]+)[\\/]*$")
end

-- The numbers of a version, such as { 14, 44, 35207 }.
local function numbers(version)
    local result = {}
    for number in version:gmatch("%d+") do
        table.insert(result, tonumber(number))
    end
    return result
end

-- Compares two versions by their numbers. Returns -1, 0 or 1.
local function compare(a, b)
    local x, y = numbers(a), numbers(b)
    for i = 1, math.max(#x, #y) do
        local p, q = x[i] or 0, y[i] or 0
        if p ~= q then
            return p < q and -1 or 1
        end
    end
    return 0
end

-- The subfolders of a folder, by name, or an empty list.
local function subfolders(folder)
    local names = {}
    if file.exists(folder) then
        for _, path in ipairs(file.list(folder)) do
            table.insert(names, base_name(path))
        end
    end
    return names
end

-- Visual Studio's name for an architecture: x64, arm64 or x86.
local function vs_arch(arch)
    return ({ amd64 = "x64", x64 = "x64", arm64 = "arm64", x86 = "x86" })[arch]
end

-- This machine's architecture, in Visual Studio's name.
function M.host_arch()
    return vs_arch(RUNTIME.archType) or error("Visual Studio has no tools for " .. RUNTIME.archType, 0)
end

-- What the options ask for, with the defaults filled in: the toolset
-- version, the env mode (vcvars or paths), the target architecture, the SDK
-- version, or empty for the newest, and whether a Preview of Visual Studio
-- counts. An environment directive's options keep their TOML types, so true
-- and "true" both count.
function M.request(options)
    options = options or {}
    if type(options.version) ~= "string" or options.version == "" then
        error('the msvc plugin needs a toolset version, such as _.msvc = { version = "14.44" }', 0)
    end
    local env = options.env or "vcvars"
    if env ~= "vcvars" and env ~= "paths" then
        error('the env option takes "vcvars" or "paths", not "' .. tostring(env) .. '"', 0)
    end
    local target = M.host_arch()
    if options.target then
        target = vs_arch(options.target)
        if not target then
            error('the target option takes "x64", "arm64" or "x86", not "' .. tostring(options.target) .. '"', 0)
        end
    end
    return {
        version = options.version,
        env = env,
        target = target,
        sdk = options.sdk or "",
        prerelease = options.prerelease == true or options.prerelease == "true",
    }
end

-- Every Visual Studio and Build Tools install that vswhere.exe knows, newest
-- first, as { path, version, prerelease }. vswhere.exe comes with every
-- Visual Studio since 2017, at one fixed place.
function M.installs(prerelease)
    local root = os.getenv("ProgramFiles(x86)") or "C:\\Program Files (x86)"
    local vswhere = file.join_path(root, "Microsoft Visual Studio", "Installer", "vswhere.exe")
    if not file.exists(vswhere) then
        return {}
    end
    local command = '"' .. vswhere .. '" -all -products * -sort -format json -utf8'
    if prerelease then
        command = command .. " -prerelease"
    end
    local result = {}
    for _, install in ipairs(json.decode(cmd.exec(command))) do
        table.insert(result, {
            path = install.installationPath,
            version = install.installationVersion,
            prerelease = install.isPrerelease == true,
        })
    end
    return result
end

-- The toolset versions a Visual Studio holds, such as 14.44.35207.
local function toolsets(vs)
    return subfolders(file.join_path(vs, "VC", "Tools", "MSVC"))
end

-- Whether a toolset version answers a request: the same version, or one
-- the request begins, as 14.44.35207 answers 14.44.
local function answers(toolset, request)
    return toolset == request or toolset:sub(1, #request + 1) == request .. "."
end

-- The folder of a toolset's compilers for a host and a target.
local function compiler_dir(tools, host, target)
    return file.join_path(tools, "bin", "Host" .. host, target)
end

-- The Visual Studio and the toolset a version selects: the newest toolset
-- that answers it and has compilers for this host and the target, in the
-- first Visual Studio that holds it. Stops with the toolsets found when none
-- does.
function M.select_toolset(version, request)
    local host = M.host_arch()
    local best, found = nil, {}
    for _, install in ipairs(M.installs(request.prerelease)) do
        for _, toolset in ipairs(toolsets(install.path)) do
            local tools = file.join_path(install.path, "VC", "Tools", "MSVC", toolset)
            local usable = file.exists(file.join_path(compiler_dir(tools, host, request.target), "cl.exe"))
            table.insert(found, "  " .. toolset .. " in " .. install.path .. (usable and "" or " (no " .. host .. " to " .. request.target .. " compilers)"))
            if usable and answers(toolset, version) and (not best or compare(toolset, best.toolset) > 0) then
                best = { vs = install.path, vs_version = install.version, toolset = toolset, tools = tools }
            end
        end
    end
    if not best then
        error(
            "no MSVC toolset " .. version .. " with " .. host .. " to " .. request.target .. " compilers is installed. "
                .. "Add it with the Visual Studio Installer, as the component \"MSVC v143 ... build tools\" of its version. Found:\n"
                .. (#found > 0 and table.concat(found, "\n") or "  none"),
            0
        )
    end
    return best
end

-- The Windows SDK root, Windows Kits\10, as the registry names it, or else
-- its usual place.
function M.kits_root()
    for _, key in ipairs({
        "HKLM\\SOFTWARE\\Microsoft\\Windows Kits\\Installed Roots",
        "HKLM\\SOFTWARE\\WOW6432Node\\Microsoft\\Windows Kits\\Installed Roots",
    }) do
        local ok, out = pcall(cmd.exec, 'reg query "' .. key .. '" /v KitsRoot10')
        local root = ok and out:match("KitsRoot10%s+REG_SZ%s+([^\r\n]-)%s*[\r\n]")
        if root and root ~= "" then
            return (root:gsub("\\+$", ""))
        end
    end
    local programs = os.getenv("ProgramFiles(x86)") or "C:\\Program Files (x86)"
    return file.join_path(programs, "Windows Kits", "10")
end

-- The Windows SDK a request selects: the one it names, or else the newest
-- with the Windows headers. Stops with the SDKs found when it lacks the one
-- named.
function M.select_sdk(request)
    local kits = M.kits_root()
    local found = {}
    for _, name in ipairs(subfolders(file.join_path(kits, "Include"))) do
        if name:match("^10%.") and file.exists(file.join_path(kits, "Include", name, "um", "windows.h")) then
            table.insert(found, name)
        end
    end
    table.sort(found, function(a, b)
        return compare(a, b) > 0
    end)
    if request.sdk == "" then
        if #found == 0 then
            error("no Windows SDK is installed in " .. kits .. "; add one with the Visual Studio Installer", 0)
        end
        return kits, found[1]
    end
    for _, name in ipairs(found) do
        if name == request.sdk then
            return kits, name
        end
    end
    error(
        "Windows SDK " .. request.sdk .. " is not installed in " .. kits .. "; add it with the Visual Studio Installer. Found: "
            .. (#found > 0 and table.concat(found, ", ") or "none"),
        0
    )
end

-- Writes text into a file, replacing it.
local function write(path, text)
    local handle, err = io.open(path, "w")
    if not handle then
        error("cannot write " .. path .. ": " .. tostring(err), 0)
    end
    handle:write(text)
    handle:close()
end

-- math.random may start alike in every process, so a fresh table's address,
-- which differs between processes, keeps two names apart.
local function unique()
    local address = tostring({}):match("(%x+)$") or ""
    return tostring(os.time()) .. "-" .. address .. "-" .. tostring(math.random(100000, 999999))
end

-- vcvarsall.bat's name for a host and target pair, such as arm64 or
-- amd64_arm64.
local function vcvars_arch(host, target)
    local names = { x64 = "amd64", arm64 = "arm64", x86 = "x86" }
    if host == target then
        return names[host]
    end
    return names[host] .. "_" .. names[target]
end

-- Whether a folder lies in another, Windows' way: without regard to case or
-- slashes.
local function within(path, folder)
    local function norm(value)
        return (value:gsub("/", "\\"):gsub("\\+$", ""):lower())
    end
    path, folder = norm(path), norm(folder)
    return path == folder or path:sub(1, #folder + 1) == folder .. "\\"
end

-- The PATH folders vcvarsall.bat added that belong to the toolset or the
-- SDK. Visual Studio's own CMake, Ninja, Git, vcpkg and LLVM, which it adds
-- too, are left out, so they never stand in front of the project's own.
local function toolset_paths(path, environment)
    local result = {}
    for entry in path:gmatch("[^;]+") do
        if within(entry, environment.VCToolsInstallDir) or within(entry, environment.WindowsSdkDir) then
            table.insert(result, entry)
        end
    end
    return result
end

-- Runs vcvarsall.bat once for the selection and returns the variables it
-- set, in the order of COMPILER_VARIABLES and FOLDER_VARIABLES, and its PATH
-- folders. The script runs from a batch file in the cache folder, which
-- prints the environment after it, in UTF-8. Visual Studio's telemetry and
-- debug output stay off. The script starts from none of the variables
-- vcvarsall.bat sets, since it adds to some and takes others as they are,
-- such as VSINSTALLDIR and WindowsSdkDir, so a Developer Prompt it runs in
-- would change its result. Its PATH holds Windows' own folders alone, since
-- vcvarsall.bat runs Windows' programs, such as reg.exe and findstr.exe, by
-- name, and on a PATH that lacks them, or that a shell wrote in its own
-- form, it skips parts of the SDK without failing.
local function capture_vcvars(folder, selection)
    local vcvarsall = file.join_path(selection.vs, "VC", "Auxiliary", "Build", "vcvarsall.bat")
    local marker = "__MISE_MSVC_ENVIRONMENT__"
    local script = file.join_path(folder, "capture-" .. unique() .. ".bat")
    local lines = {
        "@echo off",
        'set "PATH=%SystemRoot%\\System32;%SystemRoot%;%SystemRoot%\\System32\\Wbem;'
            .. '%SystemRoot%\\System32\\WindowsPowerShell\\v1.0"',
        "chcp 65001 >nul",
        'for /f "delims==" %%v in (\'set VSCMD_ 2^>nul\') do set "%%v="',
        'for /f "delims==" %%v in (\'set __VSCMD_ 2^>nul\') do set "%%v="',
        "set DevEnvDir=",
    }
    for _, list in ipairs({ COMPILER_VARIABLES, FOLDER_VARIABLES }) do
        for _, name in ipairs(list) do
            table.insert(lines, "set " .. name .. "=")
        end
    end
    for _, line in ipairs({
        "set VSCMD_SKIP_SENDTELEMETRY=1",
        'call "' .. vcvarsall .. '" ' .. vcvars_arch(M.host_arch(), selection.target) .. " " .. selection.sdk
            .. " -vcvars_ver=" .. selection.toolset,
        "echo " .. marker,
        "set",
        "",
    }) do
        table.insert(lines, line)
    end
    write(script, table.concat(lines, "\n"))
    local ok, out = pcall(cmd.exec, '"' .. script .. '"')
    pcall(file.remove, script)
    if not ok then
        error("vcvarsall.bat failed: " .. tostring(out), 0)
    end
    local said, listing = out:match("^(.-)" .. marker .. "(.*)$")
    if not listing then
        error("vcvarsall.bat printed no environment:\n" .. out, 0)
    end
    local values = {}
    for line in listing:gmatch("[^\r\n]+") do
        local name, value = line:match("^([^=]+)=(.*)$")
        if name then
            values[name:upper()] = value
        end
    end
    local environment = {}
    for _, name in ipairs(COMPILER_VARIABLES) do
        environment[name] = values[name:upper()]
    end
    for _, name in ipairs(FOLDER_VARIABLES) do
        environment[name] = values[name:upper()]
    end
    -- vcvarsall.bat goes on with other versions when it lacks the ones asked
    -- for, and prints its errors without failing, so its result is checked.
    local tools_version = environment.VCToolsVersion or ""
    local sdk_version = (environment.WindowsSDKVersion or ""):gsub("\\+$", "")
    local target = (environment.VSCMD_ARG_TGT_ARCH or ""):lower()
    if
        not environment.INCLUDE
        or not environment.LIB
        or not environment.VCToolsInstallDir
        or not environment.WindowsSdkDir
        or tools_version ~= selection.toolset
        or sdk_version ~= selection.sdk
        or target ~= selection.target
    then
        error(
            "vcvarsall.bat gave toolset " .. (tools_version ~= "" and tools_version or "none") .. ", SDK "
                .. (sdk_version ~= "" and sdk_version or "none") .. " and target " .. (target ~= "" and target or "none")
                .. " for " .. selection.toolset .. ", " .. selection.sdk .. " and " .. selection.target
                .. ". It said:\n" .. said,
            0
        )
    end
    return environment, toolset_paths(values.PATH or "", environment)
end

-- Works out the folder variables and the PATH folders that vcvarsall.bat
-- would set, without running it, as it names them, trailing backslashes
-- included.
local function work_out_paths(selection)
    local host, target = M.host_arch(), selection.target
    local vs, kits, sdk = selection.vs, selection.kits, selection.sdk
    local function folder(...)
        return file.join_path(...) .. "\\"
    end
    local environment = {
        VSINSTALLDIR = vs .. "\\",
        VCINSTALLDIR = folder(vs, "VC"),
        VCToolsInstallDir = selection.tools .. "\\",
        VCToolsVersion = selection.toolset,
        WindowsSdkDir = kits .. "\\",
        WindowsSDKVersion = sdk .. "\\",
        WindowsSDKLibVersion = sdk .. "\\",
        WindowsSdkBinPath = folder(kits, "bin"),
        WindowsSdkVerBinPath = folder(kits, "bin", sdk),
        WindowsLibPath = file.join_path(kits, "UnionMetadata", sdk) .. ";" .. file.join_path(kits, "References", sdk),
        UniversalCRTSdkDir = kits .. "\\",
        UCRTVersion = sdk,
        VSCMD_ARG_HOST_ARCH = host,
        VSCMD_ARG_TGT_ARCH = target,
    }
    local redist = file.join_path(vs, "VC", "Auxiliary", "Build", "Microsoft.VCRedistVersion.default.txt")
    if file.exists(redist) then
        local version = file.read(redist):match("[%d%.]+")
        if version then
            environment.VCToolsRedistDir = folder(vs, "VC", "Redist", "MSVC", version)
        end
    end
    local major = selection.vs_version and selection.vs_version:match("^(%d+)%.")
    if major then
        environment.VisualStudioVersion = major .. ".0"
    end
    local paths = { compiler_dir(selection.tools, host, target) }
    if host ~= target then
        table.insert(paths, compiler_dir(selection.tools, host, host))
    end
    table.insert(paths, file.join_path(kits, "bin", sdk, host))
    table.insert(paths, file.join_path(kits, "bin", host))
    return environment, paths
end

-- The cache file of a request, named by its options, in the plugin's cache
-- folder, or in the system's temporary folder when mise gives it none.
local function cache_file(request)
    local folder = RUNTIME.cacheDirPath or os.getenv("TEMP") or "."
    local name = table.concat({
        request.version, request.sdk ~= "" and request.sdk or "newest", request.env, request.target,
        request.prerelease and "prerelease" or "release",
    }, "-")
    return folder, file.join_path(folder, (name:gsub("[^%w%.%-]", "_")) .. ".json")
end

-- Whether a kept result still holds: its toolset's compiler for this host
-- and its target, and its SDK's windows.h, are still there, say after a
-- Visual Studio update.
local function still_valid(kept)
    return kept
        and kept.tools
        and type(kept.request) == "table"
        and kept.request.target
        and file.exists(file.join_path(compiler_dir(kept.tools, M.host_arch(), kept.request.target), "cl.exe"))
        and file.exists(file.join_path(kept.kits, "Include", kept.sdk, "um", "windows.h"))
end

-- A folder with forward slashes and no trailing slash, for CMake and clang.
local function plain(folder)
    return (folder:gsub("\\", "/"):gsub("/+$", ""))
end

-- The result kept in a cache file, or nil when it is missing, unreadable or
-- no longer holds.
local function kept_result(path)
    local ok, kept = pcall(function()
        return json.decode(file.read(path))
    end)
    if ok and still_valid(kept) then
        return kept
    end
end

-- Writes a result into its cache file through a new file beside it, so no
-- command reads half of one. A result another run put there first stays.
local function keep(path, text)
    local partial = path .. ".tmp-" .. unique()
    local ok, err = pcall(write, partial, text)
    if not ok then
        pcall(os.remove, partial)
        error(err, 0)
    end
    -- Windows refuses to rename onto a file that exists.
    if not os.rename(partial, path) then
        if not kept_result(path) then
            os.remove(path)
            local moved, why = os.rename(partial, path)
            if not moved then
                pcall(os.remove, partial)
                error("cannot write " .. path .. ": " .. tostring(why), 0)
            end
        end
        pcall(os.remove, partial)
    end
end

-- Selects the toolset and the SDK for the options and works out the
-- environment that builds with them: by running vcvarsall.bat, or by
-- working it out, as the env option says. The result is kept in the cache
-- folder, and taken from there while it still holds, so vcvarsall.bat runs
-- once for a set of options.
local function result_for(request)
    local folder, path = cache_file(request)
    local kept = kept_result(path)
    if kept then
        return kept
    end
    local selection = M.select_toolset(request.version, request)
    selection.target = request.target
    selection.kits, selection.sdk = M.select_sdk(request)
    file.mkdir(folder)
    local environment, paths
    if request.env == "vcvars" then
        environment, paths = capture_vcvars(folder, selection)
    else
        environment, paths = work_out_paths(selection)
    end
    local variables = {}
    for _, list in ipairs({ request.env == "vcvars" and COMPILER_VARIABLES or {}, FOLDER_VARIABLES }) do
        for _, name in ipairs(list) do
            if environment[name] and environment[name] ~= "" then
                table.insert(variables, { key = name, value = environment[name] })
            end
        end
    end
    -- The plugin's own three, for a build that names the folders itself,
    -- such as clang-cl's /vctoolsdir, /winsdkdir and /winsdkversion: plain
    -- paths, since a quoted path that ends in a backslash escapes its quote.
    table.insert(variables, { key = "MSVC_TOOLS_DIR", value = plain(selection.tools) })
    table.insert(variables, { key = "MSVC_WINSDK_DIR", value = plain(selection.kits) })
    table.insert(variables, { key = "MSVC_WINSDK_VERSION", value = selection.sdk })
    local result = {
        request = request,
        visual_studio = selection.vs,
        toolset = selection.toolset,
        tools = selection.tools,
        sdk = selection.sdk,
        kits = selection.kits,
        variables = variables,
        paths = paths,
    }
    keep(path, json.encode(result))
    log.info(
        "selected MSVC " .. selection.toolset .. " in " .. selection.vs .. " and Windows SDK " .. selection.sdk
            .. ", for " .. request.target .. " (" .. request.env .. ")"
    )
    return result
end

-- The environment for the options, as MiseEnv returns it, which mise may
-- cache until the kept result changes or the toolset's compiler or the
-- SDK's windows.h goes away. Elsewhere than on Windows it is empty, so a
-- project can name the plugin on every system.
function M.environment(options)
    if RUNTIME.osType ~= "windows" then
        return { env = {}, cacheable = true }
    end
    local request = M.request(options)
    local result = result_for(request)
    local _, path = cache_file(request)
    return {
        env = result.variables,
        cacheable = true,
        watch_files = {
            path,
            file.join_path(compiler_dir(result.tools, M.host_arch(), request.target), "cl.exe"),
            file.join_path(result.kits, "Include", result.sdk, "um", "windows.h"),
        },
    }
end

-- The PATH folders for the options, as MisePath returns them.
function M.paths(options)
    if RUNTIME.osType ~= "windows" then
        return {}
    end
    return result_for(M.request(options)).paths
end

return M
