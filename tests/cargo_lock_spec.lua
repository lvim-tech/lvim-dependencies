-- A Cargo.lock may hold several versions of one crate: the project's own and the ones its
-- dependencies pulled in. The installed version shown for a declaration is the project's, not
-- whichever the file lists first (that made `rand = "0.10"` read as installed 0.9.5, outdated).

local installed = require("lvim-dependencies.managers.cargo.data.installed")

describe("cargo installed: the project's own version of a crate held twice in the lock")

local LOCK = {
    "version = 4",
    "",
    "[[package]]",
    'name = "hyper-util"',
    'version = "0.1.0"',
    'source = "registry+https://github.com/rust-lang/crates.io-index"',
    'dependencies = [ "rand 0.9.5" ]',
    "",
    "[[package]]",
    'name = "rand"',
    'version = "0.9.5"',
    'source = "registry+https://github.com/rust-lang/crates.io-index"',
    "",
    "[[package]]",
    'name = "rand"',
    'version = "0.10.5"',
    'source = "registry+https://github.com/rust-lang/crates.io-index"',
    "",
    "[[package]]",
    'name = "se-core"',
    'version = "0.1.0"',
    'dependencies = [ "rand 0.10.5", "serde" ]',
    "",
    "[[package]]",
    'name = "serde"',
    'version = "1.0.230"',
    'source = "registry+https://github.com/rust-lang/crates.io-index"',
}

local function lookup(name)
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile(LOCK, dir .. "/Cargo.lock")
    vim.fn.writefile({ "[workspace]" }, dir .. "/Cargo.toml")
    local found
    installed.get_package_installed(name, function(_, version)
        found = version
    end, { root = dir })
    return found, installed.get_data({ [name] = true }, { root = dir })[name]
end

it("takes the version a workspace member depends on", function()
    local one, bulk = lookup("rand")
    eq("0.10.5", one)
    eq("0.10.5", bulk)
end)

it("still answers for a crate the lock holds once", function()
    local one, bulk = lookup("serde")
    eq("1.0.230", one)
    eq("1.0.230", bulk)
end)

it("shows the same version as current in the version picker", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile(LOCK, dir .. "/Cargo.lock")
    vim.fn.writefile({ "[dependencies]", 'rand = "0.10"' }, dir .. "/Cargo.toml")
    vim.cmd.edit(dir .. "/Cargo.toml")
    eq("0.10.5", require("lvim-dependencies.managers.cargo.utils.helpers").read_current_from_lock("rand"))
    vim.cmd("bwipeout!")
end)
