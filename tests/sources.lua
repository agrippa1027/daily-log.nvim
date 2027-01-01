local test = dofile("tests/support/nvim.lua")
local journals = require("daily-log.journals")
local projects = require("daily-log.projects")
local uv = vim.uv

local function folders(base)
  local dir = base .. "/Folders"
  local here = projects.for_root(dir, base .. "/My app")
  assert(#journals.sources(dir, here) == 0 and not uv.fs_stat(dir))
  vim.fn.mkdir(here.dir, "p")
  local old = projects.for_root(dir, base .. "/old/manual-work")
  vim.fn.mkdir(old.dir, "p")
  local alias = journals.rename(dir, projects.for_root(dir, base .. "/v2/app"), "Beta")
  local named = journals.add(dir, "beta")
  local global = journals.add(dir, "Global")
  journals.archive(dir, projects.for_root(dir, base .. "/legacy/app"))
  journals.archive(dir, journals.add(dir, "Hidden"))

  local sources = journals.sources(dir, here)
  assert(#sources == 5)
  assert(sources[1].id == alias.id and sources[2].id == named.id)
  assert(sources[1].suffix and sources[2].suffix and sources[1].suffix ~= sources[2].suffix)
  assert(sources[3].id == global.id and sources[3].suffix)
  assert(sources[4].name == old.name and not sources[4].root and not sources[4].manual)
  assert(vim.deep_equal(sources[5], here))
  assert(journals.sources(dir)[5].name == "My-app")
  assert(vim.deep_equal(journals.list(dir), { named, global }))

  -- Revalidation must not rescan unrelated projects before a task edit.
  test.stub(uv, "fs_scandir", function()
    error("Unexpected scan")
  end)
  for _, record in ipairs(sources) do
    assert(vim.deep_equal(record, journals.source(dir, record)))
  end
  test.stub(uv, "fs_scandir")
  journals.rename(dir, alias, "Release")
  assert(not pcall(journals.source, dir, sources[1]))
  journals.archive(dir, here)
  assert(not pcall(journals.source, dir, here))
  assert(uv.fs_rmdir(old.dir))
  assert(not pcall(journals.source, dir, sources[4]))
end

local function repositories(base)
  local dir, repo = base .. "/Journal", base .. "/Repo"
  vim.fn.mkdir(repo, "p")
  local project = journals.add(dir, "One", repo)
  assert(vim.deep_equal(journals.sources(dir), { project }))
  assert(not uv.fs_stat(project.dir))
  local copy = journals.add(dir, "Two")
  vim.fn.writefile({ repo }, copy.store .. "/.repo")
  assert(#journals.sources(dir) == 1, "Read the same binding twice")
  assert(uv.fs_unlink(copy.store .. "/.repo"))
  assert(uv.fs_rename(repo, repo .. "-moved"))
  assert(vim.deep_equal(journals.sources(dir), { copy }))
  assert(not pcall(journals.source, dir, project))
  assert(uv.fs_rename(repo .. "-moved", repo))
  assert(uv.fs_symlink(dir, project.dir, { dir = true }))
  assert(vim.deep_equal(journals.sources(dir), { copy }))
  assert(not pcall(journals.source, dir, project))
  assert(uv.fs_unlink(project.dir))
  journals.bind(dir, project, nil)
  assert(not pcall(journals.source, dir, project))
end

local function invalid(base)
  local dir = base .. "/Invalid"
  local stores = dir .. "/projects/"
  for _, id in ipairs({
    "other",
    "fake-1234",
    "bad name-123456789abc",
    "manual-bad-0123456789abcdef",
  }) do
    vim.fn.mkdir(stores .. id, "p")
  end
  local linked = projects.for_root(dir, base .. "/linked")
  assert(uv.fs_symlink(base, linked.dir, { dir = true }))
  assert(not journals.for_folder(dir, linked, true))
  assert(not pcall(journals.for_folder, dir, linked))
  local alias = projects.for_root(dir, base .. "/alias")
  vim.fn.mkdir(alias.dir, "p")
  vim.fn.writefile({ "Alias" }, base .. "/name")
  assert(uv.fs_symlink(base .. "/name", alias.dir .. "/.name"))
  local malformed = journals.add(dir, "Invalid repo")
  vim.fn.writefile({ base, base }, malformed.store .. "/.repo")
  assert(#journals.sources(dir) == 0)
  local valid = journals.add(dir, "Valid")
  assert(uv.fs_rename(dir .. "/projects", base .. "/moved"))
  assert(uv.fs_symlink(base .. "/moved", dir .. "/projects", { dir = true }))
  assert(#journals.sources(dir) == 0 and not pcall(journals.source, dir, valid))
  assert(vim.deep_equal(journals.source(dir, valid, true), valid))
  assert(not pcall(journals.source, dir, linked, true))
end

test.run("Agenda sources", function()
  vim.fn.mkdir(test.dir, "p")
  local root = assert(uv.fs_realpath(test.dir))
  folders(root)
  repositories(root)
  invalid(root)
end)
