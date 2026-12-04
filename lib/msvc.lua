-- mise-msvc, https://github.com/omergoktas/mise-msvc
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Finding Visual Studio, its MSVC toolsets and the Windows SDKs, working out
-- the environment that builds with one of each, and recording it in the
-- tool's install folder, which the hooks share.

local cmd = require("cmd")
local file = require("file")
local json = require("json")
local log = require("log")

local M = {}

-- The file in the install folder that records the environment.
local RECORD = "msvc.json"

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

-- What the options ask for, with the defaults filled in, as a table the
-- record keeps, so a changed option shows: the env mode (vcvars or paths),
-- the target architecture, the SDK version, or empty for the newest, and
-- whether a Preview of Visual Studio counts.
function M.request(options)
    options = options or {}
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
        env = env,
        target = target,
        sdk = options.sdk or "",
        prerelease = options.prerelease == "true",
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

-- The toolset families installed, such as 14.44, newest first, for mise's
-- list of versions.
function M.families()
    local seen, result = {}, {}
    for _, install in ipairs(M.installs(true)) do
        for _, toolset in ipairs(toolsets(install.path)) do
            local family = toolset:match("^(%d+%.%d+)")
            if family and not seen[family] then
                seen[family] = true
                table.insert(result, family)
            end
        end
    end
    table.sort(result, function(a, b)
        return compare(a, b) > 0
    end)
    return result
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
                best = { vs = install.path, toolset = toolset, tools = tools }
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
local function toolset_paths(path, before, environment)
    local old = {}
    for entry in (before or ""):gmatch("[^;]+") do
        old[entry:lower()] = true
    end
    local result = {}
    for entry in path:gmatch("[^;]+") do
        if not old[entry:lower()] and (within(entry, environment.VCToolsInstallDir) or within(entry, environment.WindowsSdkDir)) then
            table.insert(result, entry)
        end
    end
    return result
end

-- Runs vcvarsall.bat once for the selection and returns the variables it
-- set, in the order of COMPILER_VARIABLES and FOLDER_VARIABLES, and its PATH
-- folders. The script runs from a batch file of the install folder, which
-- prints the environment after it, in UTF-8. Visual Studio's telemetry and
-- debug output stay off, and the four compiler variables start empty, since
-- vcvarsall.bat adds to what it finds.
local function capture_vcvars(root, selection)
    local vcvarsall = file.join_path(selection.vs, "VC", "Auxiliary", "Build", "vcvarsall.bat")
    local marker = "__MISE_MSVC_ENVIRONMENT__"
    local script = file.join_path(root, "capture.bat")
    write(script, table.concat({
        "@echo off",
        "chcp 65001 >nul",
        "set VSCMD_SKIP_SENDTELEMETRY=1",
        "set VSCMD_DEBUG=",
        "set VSCMD_TEST=",
        "set INCLUDE=",
        "set EXTERNAL_INCLUDE=",
        "set LIB=",
        "set LIBPATH=",
        'call "' .. vcvarsall .. '" ' .. vcvars_arch(M.host_arch(), selection.target) .. " " .. selection.sdk
            .. " -vcvars_ver=" .. selection.toolset,
        "echo " .. marker,
        "set",
        "",
    }, "\n"))
    local ok, out = pcall(cmd.exec, '"' .. script .. '"')
    file.remove(script)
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
    if not environment.INCLUDE or not environment.LIB or tools_version ~= selection.toolset or sdk_version ~= selection.sdk then
        error(
            "vcvarsall.bat gave toolset " .. (tools_version ~= "" and tools_version or "none") .. " and SDK "
                .. (sdk_version ~= "" and sdk_version or "none") .. " for " .. selection.toolset .. " and "
                .. selection.sdk .. ". It said:\n" .. said,
            0
        )
    end
    return environment, toolset_paths(values.PATH or "", os.getenv("PATH"), environment)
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

-- Selects the toolset and the SDK for a version and the options, and
-- records the environment that builds with them in the install folder.
function M.install(root, version, options)
    if RUNTIME.osType ~= "windows" then
        error('MSVC runs only on Windows; limit the tool to it with os = ["windows"] in mise.toml', 0)
    end
    local request = M.request(options)
    local selection = M.select_toolset(version, request)
    selection.target = request.target
    selection.kits, selection.sdk = M.select_sdk(request)
    for _, install in ipairs(M.installs(true)) do
        if install.path == selection.vs then
            selection.vs_version = install.version
        end
    end
    local environment, paths
    if request.env == "vcvars" then
        environment, paths = capture_vcvars(root, selection)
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
    -- A small program that prints the record, msvc-env, which a lazy tool
    -- names in lazy_bins.
    local bin = file.join_path(root, "bin")
    file.mkdir(bin)
    write(file.join_path(bin, "msvc-env.cmd"), '@type "%~dp0..\\' .. RECORD .. '"\n')
    write(
        file.join_path(root, RECORD),
        json.encode({
            request = request,
            visual_studio = selection.vs,
            toolset = selection.toolset,
            sdk = selection.sdk,
            kits = selection.kits,
            variables = variables,
            paths = paths,
        })
    )
    log.info(
        "selected MSVC " .. selection.toolset .. " in " .. selection.vs .. " and Windows SDK " .. selection.sdk
            .. ", for " .. request.target .. " (" .. request.env .. ")"
    )
end

-- The record of an install, or nil.
function M.record(root)
    local path = file.join_path(root, RECORD)
    if file.exists(path) then
        return json.decode(file.read(path))
    end
    return nil
end

-- The variables and PATH folders an install records, as EnvKeys returns
-- them.
function M.env_keys(root)
    local record = M.record(root)
    if not record then
        return {}
    end
    local keys = {}
    for _, variable in ipairs(record.variables) do
        table.insert(keys, { key = variable.key, value = variable.value })
    end
    for _, path in ipairs(record.paths) do
        table.insert(keys, { key = "PATH", value = path })
    end
    table.insert(keys, { key = "PATH", value = file.join_path(root, "bin") })
    return keys
end

-- Whether an install still answers its options, and its toolset and SDK are
-- still there. When not, mise runs PostInstall again, which selects anew.
function M.satisfied(root, options)
    local record = M.record(root)
    if not record then
        return { satisfied = false, reason = "the install has no record" }
    end
    local ok, request = pcall(M.request, options)
    if not ok then
        return { satisfied = true }
    end
    for _, key in ipairs({ "env", "target", "sdk", "prerelease" }) do
        if record.request[key] ~= request[key] then
            return { satisfied = false, reason = "the " .. key .. " option changed" }
        end
    end
    local tools = file.join_path(record.visual_studio, "VC", "Tools", "MSVC", record.toolset)
    if not file.exists(tools) then
        return { satisfied = false, reason = "toolset " .. record.toolset .. " is gone" }
    elseif not file.exists(file.join_path(record.kits, "Include", record.sdk, "um", "windows.h")) then
        return { satisfied = false, reason = "Windows SDK " .. record.sdk .. " is gone" }
    end
    return { satisfied = true }
end

return M
