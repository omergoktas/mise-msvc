-- mise-msvc, https://github.com/omergoktas/mise-msvc
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Puts the toolset's and the Windows SDK's bin folders on PATH, for the
-- same options as MiseEnv.
function PLUGIN:MisePath(ctx)
    return require("msvc").paths(ctx.options or {})
end
