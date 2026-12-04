-- mise-msvc, https://github.com/omergoktas/mise-msvc
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Lists the MSVC toolset families installed in every Visual Studio and
-- Build Tools, such as 14.44, newest first. Elsewhere the list is empty,
-- since MSVC exists only on Windows.
function PLUGIN:Available(ctx)
    if RUNTIME.osType ~= "windows" then
        return {}
    end
    local result = {}
    for _, family in ipairs(require("msvc").families()) do
        table.insert(result, { version = family })
    end
    return result
end
