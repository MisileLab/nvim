-- baekjoon.nvim: side panel for Baekjoon (BOJ) samples, limits and fuzzing.
--
-- It lives in a subfolder of the a1 repo. zpack/vim.pack can only clone whole
-- repos, so the checkout goes on the runtimepath directly instead of through
-- lua/plugins/. Update with `git -C ~/repos/a1 pull`.
local dir = vim.fn.expand("~/repos/a1/baekjoon-nvim")
if not vim.uv.fs_stat(dir) then
  return
end

vim.opt.rtp:append(dir)

-- C++ uses clang++. It has no <bits/stdc++.h>, so assets/cpp holds a stand-in.
-- GCC-only headers such as <ext/pb_ds/...> still need g++-16 (Homebrew).
local cpp_include = vim.fn.stdpath("config") .. "/assets/cpp"
require("baekjoon").setup({
  languages = {
    cpp = {
      name = "C++17 (Clang)",
      compile = {
        "clang++", "-std=gnu++17", "-O2", "-Wall", "-DONLINE_JUDGE", "-DBOJ",
        "-isystem", cpp_include, "{src}", "-o", "{exe}",
      },
    },
  },
})
