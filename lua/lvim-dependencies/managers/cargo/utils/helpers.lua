-- lvim-dependencies.managers.cargo.utils.helpers: shared cargo path/section helpers used by
-- the api and cargo_ops. Exposes manifest accessors (file/lock patterns, dependency sections),
-- finds which section a package is declared in, and reads a package's currently-installed
-- version straight out of Cargo.lock (bounded line scan). The section a package lives in is
-- looked up among the dependency headers the FILE actually has (find_dependency_headers), not
-- among the three bare names — a workspace root declares everything under
-- `[workspace.dependencies]`. find_package_section deliberately returns nil if a special
-- (non-dependency) key is present, to avoid misclassifying it.
---@module "lvim-dependencies.managers.cargo.utils.helpers"

local init = require("lvim-dependencies.core.init")
local utils = require("lvim-dependencies.utils")
local file_ops = require("lvim-dependencies.managers.cargo.core.file_ops")
local toml_ops = require("lvim-dependencies.managers.cargo.core.toml_ops")
local project = require("lvim-dependencies.core.project")

local debug = utils.debug

---@class CargoHelpers
local M = {}

M.DEFAULT_INDENT = "    " -- Cargo uses 4 spaces

-- ============================================================================
-- Helpers
-- ============================================================================

--- Get manifest (init.lua owns the cache)
---@return CargoManifest|nil
function M.get_manifest()
    local m = init.get_manifest("cargo")
    ---@cast m CargoManifest|nil
    return m
end

--- Manifest file patterns (falls back to { "Cargo.toml" }).
---@return string[]
function M.get_file_patterns()
    local manifest = M.get_manifest()
    return (manifest and manifest.file_patterns) or { "Cargo.toml" }
end

--- Dependency section names (falls back to the three cargo defaults).
---@return string[]
function M.get_dependency_sections()
    local manifest = M.get_manifest()
    return (manifest and manifest.dependency_sections) or { "dependencies", "dev-dependencies", "build-dependencies" }
end

--- The dependency-table headers actually PRESENT in `lines`, in file order:
--- `[dependencies]`, `[workspace.dependencies]`, `[target.'cfg(unix)'.dev-dependencies]` …
--- A header's kind is its trailing dotted component. Resolving a scope by the three bare
--- names alone meant a workspace root (which has no `[dependencies]`) got one CREATED, and
--- the crate written into a section cargo does not read, beside its real declaration.
--- Falls back to the bare section names when the file declares nothing yet, so a fresh
--- manifest still gets a `[dependencies]` section made for it.
---@param lines string[]|nil
---@return string[]
function M.find_dependency_headers(lines)
    local kinds = {}
    for _, section in ipairs(M.get_dependency_sections()) do
        kinds[section] = true
    end

    local headers, seen = {}, {}
    for _, line in ipairs(lines or {}) do
        local header = line:match("^%s*%[([^%]]+)%]")
        local kind = header and header:match("([%w%-_]+)$")
        if kind and kinds[kind] and not seen[header] then
            seen[header] = true
            headers[#headers + 1] = header
        elseif toml_ops.package_from_header(line) then
            -- `[dependencies.foo]` is a declaration in `dependencies`, with or without a
            -- `[dependencies]` header in the file.
            local outer = header:match("^(.*)%.[\"']?[%w%-_]+[\"']?$")
            if not seen[outer] then
                seen[outer] = true
                headers[#headers + 1] = outer
            end
        end
    end

    if #headers == 0 then
        return M.get_dependency_sections()
    end
    return headers
end

--- Find last dependency section index in lines
---@param lines string[]
---@param sections string[]
---@return integer|nil
function M.find_last_section_index(lines, sections)
    local last_idx = 0
    for i, line in ipairs(lines) do
        for _, sec in ipairs(sections) do
            if line:match("^%s*%[" .. vim.pesc(sec) .. "%]") then
                last_idx = i
                break
            end
        end
    end
    return last_idx > 0 and last_idx or nil
end

--- URL encode a string
---@param str string|nil
---@return string
function M.urlencode(str)
    str = str or ""
    str = string.gsub(str, "\n", "\r\n")
    str = string.gsub(str, "([^%w %-%_%.%~])", function(c)
        return string.format("%%%02X", string.byte(c))
    end)
    return (string.gsub(str, " ", "+"))
end

--- The version of a crate the project has locked. The lock is read in one place, the installed-data
--- module, so the picker and the virtual text cannot disagree about it.
---@param pkg_name string
---@return string|nil
function M.read_current_from_lock(pkg_name)
    local version
    require("lvim-dependencies.managers.cargo.data.installed").get_package_installed(pkg_name, function(_, found)
        version = found
    end)
    return version
end

--- Find which section a package belongs to in Cargo.toml
---@param pkg_name string
---@param path? string  the manifest, when the caller already knows it
---@return string|nil
function M.find_package_section(pkg_name, path)
    path = path or file_ops.find_cargo_toml_path()
    if not path then
        return nil
    end

    local lines = file_ops.read_lines(path)
    if not lines then
        return nil
    end

    local manifest = M.get_manifest()
    local sections = M.find_dependency_headers(lines)

    if manifest and manifest.special_keys and vim.tbl_contains(manifest.special_keys, pkg_name) then
        return nil
    end

    local at_cursor = project.section_at_cursor(path, sections, function(buf_lines, section)
        return toml_ops.locate_package(buf_lines, section, pkg_name)
    end)
    if at_cursor then
        return at_cursor
    end

    for _, section in ipairs(sections) do
        if toml_ops.locate_package(lines, section, pkg_name) then
            debug(string.format("Package %s found in section %s", pkg_name, section), vim.log.levels.DEBUG)
            return section
        end
    end

    return nil
end

--- Clear cache — no-op, init.lua owns manifest cache.
function M.clear_cache()
    debug("Cargo helpers cache cleared (no-op, init.lua owns manifest cache)", vim.log.levels.DEBUG)
end

return M
