-- mise-msvc, https://github.com/omergoktas/mise-msvc
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- A mise environment plugin that finds an MSVC toolset and a Windows SDK in an
-- installed Visual Studio or its Build Tools, by their versions, and hands on
-- the environment that builds with them. It installs nothing: Visual Studio
-- comes from Microsoft's installer, and the plugin only finds it.
PLUGIN = {
    name = "msvc",
    version = "2.0.0",
    description = "Select an installed MSVC toolset and Windows SDK by version and hand on their environment",
    homepage = "https://github.com/omergoktas/mise-msvc",
    license = "MIT",
}
