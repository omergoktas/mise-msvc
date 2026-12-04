-- mise-msvc, https://github.com/omergoktas/mise-msvc
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Selects the toolset and the Windows SDK, and records the environment that
-- builds with them in the install folder.
function PLUGIN:PostInstall(ctx)
    require("msvc").install(ctx.rootPath, ctx.runtimeVersion, ctx.options or {})
end
