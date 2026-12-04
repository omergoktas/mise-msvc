-- mise-msvc, https://github.com/omergoktas/mise-msvc
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Hands on the variables that build with the MSVC toolset and the Windows
-- SDK the directive's options select, such as
-- _.msvc = { version = "14.44", sdk = "10.0.22621.0" }.
function PLUGIN:MiseEnv(ctx)
    return require("msvc").environment(ctx.options or {})
end
