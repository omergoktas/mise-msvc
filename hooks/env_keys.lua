-- mise-msvc, https://github.com/omergoktas/mise-msvc
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Hands on the recorded environment: its variables, and the toolset's and
-- the SDK's folders on PATH.
function PLUGIN:EnvKeys(ctx)
    return require("msvc").env_keys(ctx.path)
end
