-- mise-msvc, https://github.com/omergoktas/mise-msvc
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Reports an install whose options changed, or whose toolset or SDK is gone,
-- so that mise runs PostInstall again, which selects anew.
function PLUGIN:MiseInstallSatisfied(ctx)
    return require("msvc").satisfied(ctx.path, ctx.options or {})
end
