test_that("slugify produces clean slugs", {
  expect_equal(jekylldown:::slugify("Hello, jekylldown!"), "hello-jekylldown")
  expect_equal(jekylldown:::slugify("  A/B testing & R  "), "a-b-testing-r")
})

test_that("new_site expands ~ so external tools never see it", {
  # on Windows R resolves ~ from R_USER, fixed at startup -- the HOME
  # override below cannot redirect it, so the fixture cannot work there
  skip_on_os("windows")
  fake_home <- withr::local_tempdir()
  withr::local_envvar(c(HOME = fake_home))
  old_wd <- withr::local_tempdir()
  withr::local_dir(old_wd)

  new_site("~/tilde-site", theme = "minima", sample = FALSE)
  expect_true(file.exists(file.path(fake_home, "tilde-site", "_config.yml")))
  # the bug: a literal "~" directory appearing under the working directory
  expect_false(dir.exists(file.path(old_wd, "~")))
})

test_that("new_site + new_post + knit pipeline work end to end (no Ruby)", {
  site <- file.path(withr::local_tempdir(), "site")
  expect_invisible(new_site(site, theme = "minima", sample = FALSE))
  expect_true(file.exists(file.path(site, "_config.yml")))
  expect_true(dir.exists(file.path(site, "_source")))
  cfg <- readLines(file.path(site, "_config.yml"))
  expect_true(any(grepl("- _source", cfg)))

  post <- new_post("My first post", date = "2026-08-03", tags = "r",
                   dir = site, open = FALSE)
  expect_true(file.exists(post))
  expect_match(basename(post), "^2026-08-03-my-first-post[.]Rmd$")

  writeLines(c(
    readLines(post),
    "```{r test-fig}", "plot(1:3)", "```",
    "", "Two plus two is `r 2 + 2`."
  ), post)

  knitted <- build_site(site, local_jekyll = FALSE)
  out <- file.path(site, "_posts", "2026-08-03-my-first-post.md")
  # normalized: Windows mixes separators and 8.3 short names otherwise
  expect_equal(normalizePath(knitted), normalizePath(out))
  md <- readLines(out)
  expect_equal(md[1], "---")           # front matter preserved
  expect_true(any(grepl("Two plus two is 4", md)))
  expect_true(any(grepl("\\{\\{ site.baseurl \\}\\}/assets/img/posts/", md)))
  figs <- list.files(file.path(site, "assets", "img", "posts",
                               "2026-08-03-my-first-post"), "[.]png$")
  expect_gt(length(figs), 0)

  # up to date on second run
  expect_length(build_site(site, local_jekyll = FALSE), 0)
})

test_that("scrub_al_folio_demo drops dev files and the jupyter plugin", {
  dir <- withr::local_tempdir()
  fs::dir_create(file.path(dir, "_pages"))

  # upstream repo tooling: dot-directories, theme docs, .github beyond the
  # Pages deploy workflow
  fs::dir_create(file.path(dir, c(".toolcfg", "docs",
                                  ".github/workflows", ".github/other")))
  xfun::write_utf8("x", file.path(dir, ".toolcfg", "settings.json"))
  xfun::write_utf8("x", file.path(dir, ".linkcheckignore"))
  xfun::write_utf8("_site", file.path(dir, ".gitignore"))
  xfun::write_utf8("x", file.path(dir, "docs", "guide.md"))
  xfun::write_utf8("x", file.path(dir, ".github", "workflows", "deploy.yml"))
  xfun::write_utf8("x", file.path(dir, ".github", "workflows", "ci.yml"))
  xfun::write_utf8("x", file.path(dir, ".github", "template.md"))

  xfun::write_utf8(c("readme"), file.path(dir, "README.md"))
  xfun::write_utf8(c("install"), file.path(dir, "INSTALL.md"))
  xfun::write_utf8(c("faq"), file.path(dir, "FAQ.md"))
  xfun::write_utf8(c(
    "source 'https://rubygems.org'",
    "group :jekyll_plugins do",
    "  gem 'jekyll-scholar'",
    "  gem 'jekyll-jupyter-notebook'",
    "end"
  ), file.path(dir, "Gemfile"))
  xfun::write_utf8(c(
    "title: demo",
    "plugins:",
    "  - jekyll-scholar",
    "  - jekyll-jupyter-notebook",
    "exclude:",
    "  - README.md"
  ), file.path(dir, "_config.yml"))

  jekylldown:::scrub_al_folio_demo(dir)

  # dev docs deleted, their stale exclude entries dropped
  expect_false(any(file.exists(file.path(dir, c("README.md", "INSTALL.md",
                                                "FAQ.md")))))
  config <- xfun::read_utf8(file.path(dir, "_config.yml"))
  expect_false(any(grepl("README|INSTALL|FAQ", config)))
  expect_true(all(c("  - test/", "  - requirements.txt") %in% config))
  expect_false(any(grepl("jekyll-jupyter-notebook", config)))
  expect_true("  - jekyll-scholar" %in% config)

  gemfile <- xfun::read_utf8(file.path(dir, "Gemfile"))
  expect_false(any(grepl("jekyll-jupyter-notebook", gemfile)))
  expect_true(any(grepl("jekyll-scholar", gemfile)))

  # repo tooling pruned; only the Pages deploy workflow survives
  expect_false(dir.exists(file.path(dir, ".toolcfg")))
  expect_false(file.exists(file.path(dir, ".linkcheckignore")))
  expect_true(file.exists(file.path(dir, ".gitignore")))
  expect_false(dir.exists(file.path(dir, "docs")))
  expect_true(file.exists(file.path(dir, ".github/workflows/deploy.yml")))
  expect_false(file.exists(file.path(dir, ".github/workflows/ci.yml")))
  expect_false(file.exists(file.path(dir, ".github/template.md")))
  expect_false(dir.exists(file.path(dir, ".github/other")))
})

test_that("tag_tables tags pipe tables but not code or existing IALs", {
  out <- jekylldown:::tag_tables(c(
    "| a | b |",
    "|---|---|",
    "| 1 | 2 |",
    "",
    "{% highlight text %}",
    "| not | a | table |",
    "|-----|---|-------|",
    "{% endhighlight %}",
    "",
    "```",
    "| also | not |",
    "|------|-----|",
    "```",
    "",
    "| c | d |",
    "|---|---|",
    "{: .table .table-sm}",
    "",
    "| just one pipe line, no separator"
  ))
  expect_equal(sum(out == "{: .table}"), 1)
  expect_equal(out[4], "{: .table}")             # after the first table only
  expect_equal(sum(grepl("^\\{:", out)), 2)      # existing IAL untouched
})

test_that("qmd posts are rendered via the quarto CLI and adapted", {
  skip_on_os("windows")
  site <- withr::local_tempdir()
  fs::dir_create(file.path(site, c("_source", "_posts")))
  xfun::write_utf8("name: test", file.path(site, "_config.yml"))

  # a fake quarto CLI: writes <stem>.md (with pandoc-style front matter,
  # a figure link and a table) plus the <stem>_files figure directory
  mock <- file.path(withr::local_tempdir(), "quarto")
  xfun::write_utf8(c(
    "#!/bin/sh",
    'stem=$(basename "$2" .qmd)',
    'cat > "${stem}.md" <<HERE',
    "---",
    "title: Rendered Title",
    "---",
    "",
    "# A Quarto post",
    "",
    "2026-08-05",
    "",
    "Body with a figure:",
    "",
    '![p](${stem}_files/figure-commonmark/plot-1.png)',
    "",
    "| a | b |",
    "|---|---|",
    "| 1 | 2 |",
    "HERE",
    'mkdir -p "${stem}_files/figure-commonmark"',
    'printf PNG > "${stem}_files/figure-commonmark/plot-1.png"'
  ), mock)
  Sys.chmod(mock, "0755")
  withr::local_options(jekylldown.quarto = mock)

  src <- file.path(site, "_source", "2026-08-05-quarto-post.qmd")
  xfun::write_utf8(c(
    "---",
    'title: "A Quarto post"',
    "date: 2026-08-05",
    "format: gfm",
    "execute:",
    "  echo: true",
    "---",
    "",
    "Hello."
  ), src)

  out <- file.path(site, "_posts", "2026-08-05-quarto-post.md")
  knit_post(src, out, root = site)

  md <- xfun::read_utf8(out)
  fm_end <- grep("^---$", md)[2]
  fm <- md[2:(fm_end - 1)]
  expect_true("layout: post" %in% fm)
  expect_true(any(grepl("A Quarto post", fm)))    # source front matter wins
  expect_false(any(grepl("format|execute|echo", fm)))
  expect_false(any(grepl("Rendered Title", md)))
  # pandoc's repeated title heading and date line are stripped from the body
  expect_false(any(grepl("^# A Quarto post", md)))
  expect_false(any(md == "2026-08-05"))
  expect_true(any(grepl("Body with a figure", md)))

  expect_true(any(grepl(
    "\\{\\{ site.baseurl \\}\\}/assets/img/posts/2026-08-05-quarto-post/figure-commonmark/plot-1.png",
    md)))
  expect_true(file.exists(file.path(
    site, "assets", "img", "posts", "2026-08-05-quarto-post",
    "figure-commonmark", "plot-1.png")))
  expect_true("{: .table}" %in% md)

  # no leftovers next to the source
  expect_equal(list.files(file.path(site, "_source")),
               "2026-08-05-quarto-post.qmd")
})

test_that("new_post writes qmd sources and knit_all picks them up", {
  site <- withr::local_tempdir()
  fs::dir_create(file.path(site, "_source"))
  xfun::write_utf8("name: test", file.path(site, "_config.yml"))
  post <- new_post("Quarto here", date = "2026-08-05", format = "qmd",
                   dir = site, open = FALSE)
  expect_match(basename(post), "^2026-08-05-quarto-here[.]qmd$")
  expect_true(startsWith(basename(dirname(post)), "_source"))
  # missing quarto CLI fails with guidance, not silently
  withr::local_options(jekylldown.quarto = "/nonexistent/quarto")
  expect_error(knit_post(post, file.path(site, "_posts", "x.md"),
                         root = site), "Quarto CLI")
})

test_that("knit_method: pandoc renders via rmarkdown with pandoc features", {
  skip_if_not_installed("rmarkdown")
  skip_if_not(rmarkdown::pandoc_available("2.0"))
  site <- withr::local_tempdir()
  fs::dir_create(file.path(site, c("_source", "_posts")))
  xfun::write_utf8("name: test", file.path(site, "_config.yml"))

  src <- file.path(site, "_source", "2026-08-05-pandoc-post.Rmd")
  xfun::write_utf8(c(
    "---",
    'title: "A pandoc post"',
    "date: 2026-08-05",
    "knit_method: pandoc",
    "---",
    "",
    "A footnote.^[Only pandoc renders these.]",
    "",
    "```{r pfig}",
    "plot(1:3)",
    "```",
    "",
    "```{r}",
    "knitr::kable(head(mtcars[, 1:2], 2))",
    "```"
  ), src)

  out <- file.path(site, "_posts", "2026-08-05-pandoc-post.md")
  knit_post(src, out, root = site)

  md <- xfun::read_utf8(out)
  expect_true("layout: post" %in% md)
  expect_false(any(grepl("knit_method", md)))
  # the inline footnote was processed by pandoc (its `^[...]` syntax is
  # gone, the note text survives; the exact output differs by pandoc
  # version)
  expect_false(any(grepl("\\^\\[", md)))
  expect_true(any(grepl("Only pandoc renders these", md)))
  expect_true(any(grepl(
    "\\{\\{ site.baseurl \\}\\}/assets/img/posts/2026-08-05-pandoc-post/", md)))
  figs <- list.files(file.path(site, "assets", "img", "posts",
                               "2026-08-05-pandoc-post"), recursive = TRUE)
  expect_true(any(grepl("pfig", figs)))
  expect_true("{: .table}" %in% md)
  # no leftovers next to the source
  expect_equal(list.files(file.path(site, "_source")),
               "2026-08-05-pandoc-post.Rmd")
})

test_that("serve_rebuild knits Rmd and qmd and runs the build command", {
  skip_on_os("windows")
  site <- withr::local_tempdir()
  fs::dir_create(file.path(site, c("_source", "_posts")))
  xfun::write_utf8("name: test", file.path(site, "_config.yml"))
  xfun::write_utf8(c("---", "title: R post", "---", "", "Hi `r 1 + 1`."),
                   file.path(site, "_source", "2026-08-05-r-post.Rmd"))

  ok <- list(cmd = "touch", args = "built.marker", env = character())
  serve_rebuild(site, ok)
  expect_true(file.exists(file.path(site, "_posts", "2026-08-05-r-post.md")))
  expect_true(file.exists(file.path(site, "built.marker")))

  # a failing command warns but does not error (the server must survive)
  bad <- list(cmd = "false", args = character(), env = character())
  expect_warning(serve_rebuild(site, bad), "failed")
})

test_that("jekyll_baseurl reads baseurl from _config.yml", {
  site <- withr::local_tempdir()
  expect_equal(jekylldown:::jekyll_baseurl(site), "")
  xfun::write_utf8(c("title: x", 'baseurl: "/proj"  # comment'),
                   file.path(site, "_config.yml"))
  expect_equal(jekylldown:::jekyll_baseurl(site), "/proj")
  xfun::write_utf8(c("baseurl: \"\""), file.path(site, "_config.yml"))
  expect_equal(jekylldown:::jekyll_baseurl(site), "")
})

test_that("use_pages_workflow writes the standard workflow once", {
  site <- file.path(withr::local_tempdir(), "site")
  new_site(site, theme = "minima", sample = FALSE)
  wf <- use_pages_workflow(site)
  expect_true(file.exists(file.path(site, ".github/workflows/jekyll.yml")))
  lines <- readLines(wf)
  expect_true(any(grepl("actions/deploy-pages", lines)))
  expect_true(any(grepl("bundler-cache: true", lines)))
  expect_true(any(grepl("jekyll build", lines)))

  # a theme that ships its own deploy workflow is left alone
  ship <- file.path(withr::local_tempdir(), "chirpy-like")
  fs::dir_create(file.path(ship, ".github", "workflows"))
  xfun::write_utf8("name: x", file.path(ship, "_config.yml"))
  xfun::write_utf8("name: deploy", file.path(ship, ".github", "workflows",
                                             "pages-deploy.yml"))
  out <- use_pages_workflow(ship)
  expect_equal(basename(out), "pages-deploy.yml")
  expect_false(file.exists(file.path(ship, ".github/workflows/jekyll.yml")))
})

test_that("Minimal Mistakes scaffold aliases the post layout to single", {
  dir <- file.path(withr::local_tempdir(), "mm")
  new_site(dir, theme = "minimal-mistakes", sample = FALSE)
  alias <- readLines(file.path(dir, "_layouts", "post.html"))
  expect_true("layout: single" %in% alias)
  expect_true("{{ content }}" %in% alias)
})

test_that("fix_link_attrs converts pandoc link attributes outside code", {
  out <- jekylldown:::fix_link_attrs(c(
    'See [here](u){target="_blank"}.',
    "```",
    '[x](u){target="_blank"}',
    "```",
    '![](i.png){width=50%}'))
  expect_equal(out[1], 'See [here](u){: target="_blank"}.')
  expect_equal(out[3], '[x](u){target="_blank"}')
  expect_equal(out[5], '![](i.png){: width="50%"}')
  expect_equal(jekylldown:::fix_link_attrs(out), out)
})

test_that("tag_tables normalizes tables without leading pipes", {
  out <- jekylldown:::tag_tables(c(
    "Topic|Length|",
    "-----|------|",
    "[Loops](https://x.org/a)|15",
    "[Apply](https://x.org/b)|34",
    "",
    "prose with a | pipe that is not a table",
    "",
    "```",
    "code|with|pipes",
    "----|----|----",
    "```"
  ))
  expect_equal(out[1], "|Topic|Length|")
  expect_equal(out[2], "|-----|------|")
  expect_equal(out[3], "|[Loops](https://x.org/a)|15")
  expect_true("{: .table}" %in% out)
  expect_equal(out[grep("prose", out)], "prose with a | pipe that is not a table")
  expect_equal(sum(grepl("^\\|", out[grep("code", out)])), 0)  # fenced untouched
})

test_that("tag_tables separates a table glued to the previous paragraph", {
  out <- jekylldown:::tag_tables(c(
    "Year: jan. 2018",
    "Topic|Length|",
    "-----|------|",
    "[Intro](https://x.org/1)|34"
  ))
  expect_equal(out[1], "Year: jan. 2018")
  expect_equal(out[2], "")                 # blank line inserted
  expect_equal(out[3], "|Topic|Length|")
  expect_true("{: .table}" %in% out)
})

test_that("scaffolds gitignore the serve artifacts", {
  dir <- file.path(withr::local_tempdir(), "site")
  new_site(dir, theme = "minima", sample = FALSE)
  expect_true(".jekylldown-serve.*" %in%
                readLines(file.path(dir, ".gitignore")))
})

test_that("ensure_serve_gitignore covers pre-existing sites, once", {
  site <- withr::local_tempdir()
  xfun::write_utf8("_site/", file.path(site, ".gitignore"))
  jekylldown:::ensure_serve_gitignore(site)
  jekylldown:::ensure_serve_gitignore(site)   # idempotent
  gi <- readLines(file.path(site, ".gitignore"))
  expect_equal(sum(gi == ".jekylldown-serve.*"), 1)
  expect_true("_site/" %in% gi)

  # and creates the file when the site has none
  bare <- withr::local_tempdir()
  jekylldown:::ensure_serve_gitignore(bare)
  expect_true(file.exists(file.path(bare, ".gitignore")))
})

test_that("wait_for_server detects a live port and a dead worker", {
  port <- servr::random_port()
  # nothing listening + no process -> times out quickly
  expect_false(jekylldown:::wait_for_server(port, timeout = 1))

  # a real listener flips it to TRUE
  px <- processx::process$new(
    file.path(R.home("bin"), "Rscript"),
    c("-e", sprintf("servr::httd(port = %d, daemon = FALSE, browser = FALSE)",
                    port)))
  on.exit(px$kill(), add = TRUE)
  expect_true(jekylldown:::wait_for_server(port, px, timeout = 30))

  # a dead worker returns FALSE immediately
  px$kill()
  Sys.sleep(0.3)
  expect_false(jekylldown:::wait_for_server(port, px, timeout = 5))
})

test_that("site_root() guides the user when called outside a site", {
  not_a_site <- withr::local_tempdir()
  expect_error(site_root(not_a_site), "pass its\\s+path explicitly")
  expect_error(site_root(file.path(not_a_site, "nope")),
               "does not exist")
})

test_that("serve_build_command adapts to the site's bundler state", {
  site <- withr::local_tempdir()
  writeLines("title: x", file.path(site, "_config.yml"))
  withr::local_options(jekylldown.jekyll = "/fake/jekyll")

  # no Gemfile: plain jekyll build, no extra environment
  cmd <- serve_build_command(site)
  expect_equal(cmd$cmd, "/fake/jekyll")
  expect_equal(cmd$args, "build")
  expect_length(cmd$env, 0)

  # Gemfile without lockfile: jekyll's bundler escape hatch, passed as
  # real environment (a "VAR=x cmd" prefix would break on Windows)
  writeLines("source 'https://rubygems.org'", file.path(site, "Gemfile"))
  cmd <- serve_build_command(site)
  expect_equal(cmd$env, c(JEKYLL_NO_BUNDLER_REQUIRE = "true"))
})

test_that("hidden upstream tooling is dropped from fetched templates", {
  dir <- withr::local_tempdir()
  fs::dir_create(file.path(dir, c(".devcontainer/tools", ".vscode", ".github")))
  xfun::write_utf8("x", file.path(dir, ".gitignore"))
  xfun::write_utf8("x", file.path(dir, ".github", "deploy.yml"))
  xfun::write_utf8("x", file.path(dir, "index.md"))

  drop_hidden_tooling(dir)
  left <- basename(fs::dir_ls(dir, all = TRUE))
  expect_setequal(left, c(".github", ".gitignore", "index.md"))
})

test_that("gemfile_needs_git spots git-sourced gems", {
  site <- withr::local_tempdir()
  expect_false(gemfile_needs_git(site))

  writeLines('gem "jekyll"', file.path(site, "Gemfile"))
  expect_false(gemfile_needs_git(site))

  writeLines(c('gem "jekyll"',
               'gem "jekyll-terser", git: "https://example.com/x.git"'),
             file.path(site, "Gemfile"))
  expect_true(gemfile_needs_git(site))
})

test_that("rebuild_args goes incremental only for content-only edits", {
  cmd <- list(cmd = "jekyll", args = "build", env = character())
  # first round and unknown changes: full build
  expect_equal(rebuild_args(cmd, first = TRUE), "build")
  expect_equal(rebuild_args(cmd, first = FALSE, files = NULL), "build")
  # posts/pages only: incremental
  expect_equal(
    rebuild_args(cmd, first = FALSE,
                 files = c("_source/a.Rmd", "about.md", "b.qmd")),
    c("build", "--incremental"))
  # anything with site-wide effects: full build
  expect_equal(
    rebuild_args(cmd, first = FALSE,
                 files = c("_source/a.Rmd", "_sass/_x.scss")),
    "build")
  expect_equal(
    rebuild_args(cmd, first = FALSE, files = "_config.yml"),
    "build")
})

test_that("the al-folio media scrub keeps only what is referenced", {
  dir <- withr::local_tempdir()
  fs::dir_create(file.path(dir, c("_pages", "assets/img/book_covers",
                                  "assets/video", "assets/pdf")))
  for (f in c("assets/img/1.jpg", "assets/img/2.jpg",
              "assets/img/rhino.png", "assets/img/prof_pic.jpg",
              "assets/img/book_covers/a.jpg",
              "assets/video/demo.mp4", "assets/pdf/example_pdf.pdf")) {
    xfun::write_utf8("x", file.path(dir, f))
  }
  xfun::write_utf8(c("title: x", "# image: assets/img/2.jpg"),
                   file.path(dir, "_config.yml"))
  # a real reference protects; a commented one does not
  xfun::write_utf8("![](/assets/img/1.jpg)",
                   file.path(dir, "_pages", "about.md"))
  # bibliography references previews by bare file name
  fs::dir_create(file.path(dir, c("_bibliography",
                                  "assets/img/publication_preview")))
  xfun::write_utf8("x", file.path(dir, "assets/img/publication_preview",
                                  "MINE.png"))
  xfun::write_utf8("x", file.path(dir, "assets/img/publication_preview",
                                  "einstein.gif"))
  xfun::write_utf8("@article{me, preview={MINE.png}, title={t} }",
                   file.path(dir, "_bibliography", "papers.bib"))

  scrub_al_folio_media(dir)
  expect_true(file.exists(file.path(dir, "assets/img/1.jpg")))
  expect_false(file.exists(file.path(dir, "assets/img/2.jpg")))
  expect_false(file.exists(file.path(dir, "assets/img/rhino.png")))
  expect_false(dir.exists(file.path(dir, "assets/img/book_covers")))
  # referenced preview stays, demo preview goes
  expect_true(file.exists(
    file.path(dir, "assets/img/publication_preview/MINE.png")))
  expect_false(file.exists(
    file.path(dir, "assets/img/publication_preview/einstein.gif")))
  expect_false(dir.exists(file.path(dir, "assets/video")))
  expect_false(file.exists(file.path(dir, "assets/pdf/example_pdf.pdf")))
  # the placeholder portrait is not the media scrub's business
  expect_true(file.exists(file.path(dir, "assets/img/prof_pic.jpg")))
})

test_that("the placeholder portrait goes once the profile is the user's", {
  dir <- withr::local_tempdir()
  fs::dir_create(file.path(dir, "assets", "img"))
  xfun::write_utf8("x", file.path(dir, "assets/img/prof_pic.jpg"))

  xfun::write_utf8(c("profile:", "  image: prof_pic.jpg"),
                   file.path(dir, "_config.yml"))
  drop_placeholder_profile(dir)
  expect_true(file.exists(file.path(dir, "assets/img/prof_pic.jpg")))

  xfun::write_utf8(c("profile:", "  image: avatar_user.jpg"),
                   file.path(dir, "_config.yml"))
  drop_placeholder_profile(dir)
  expect_false(file.exists(file.path(dir, "assets/img/prof_pic.jpg")))
})

test_that("a post that fails to knit is skipped, not fatal", {
  site <- withr::local_tempdir()
  fs::dir_create(file.path(site, c("_source", "_posts")))
  xfun::write_utf8("title: x", file.path(site, "_config.yml"))
  xfun::write_utf8(c("---", "title: Good", "---", "", "Fine `r 1 + 1`."),
                   file.path(site, "_source", "2026-01-01-good.Rmd"))
  # error=FALSE makes knitr abort, like posts whose setup chunk fails
  xfun::write_utf8(c("---", "title: Bad", "---", "",
                     "```{r, error=FALSE}", "stop('missing package')",
                     "```"),
                   file.path(site, "_source", "2026-01-02-bad.Rmd"))

  w <- testthat::capture_warnings(knitted <- knit_all(site))
  expect_true(any(grepl("could not be knitted", w)))
  expect_length(knitted, 1)
  expect_true(file.exists(file.path(site, "_posts", "2026-01-01-good.md")))
  expect_false(file.exists(file.path(site, "_posts", "2026-01-02-bad.md")))
})

test_that("drop_gem_from_lock removes every section of the gem", {
  dir <- withr::local_tempdir()
  xfun::write_utf8(c(
    "GEM",
    "  remote: https://rubygems.org/",
    "  specs:",
    "    jekyll (4.4.1)",
    "      addressable (~> 2.4)",
    "    jekyll-jupyter-notebook (0.0.6)",
    "      jekyll",
    "    kramdown (2.5.1)",
    "",
    "DEPENDENCIES",
    "  jekyll",
    "  jekyll-jupyter-notebook",
    "  kramdown",
    "",
    "CHECKSUMS",
    "  jekyll (4.4.1) sha256=aaa",
    "  jekyll-jupyter-notebook (0.0.6) sha256=bbb",
    "  kramdown (2.5.1) sha256=ccc"
  ), file.path(dir, "Gemfile.lock"))

  expect_true(drop_gem_from_lock(dir, "jekyll-jupyter-notebook"))
  lock <- readLines(file.path(dir, "Gemfile.lock"))
  expect_false(any(grepl("jupyter", lock)))
  # neighbours intact, including jekyll's own dependency line
  expect_true("    jekyll (4.4.1)" %in% lock)
  expect_true("      addressable (~> 2.4)" %in% lock)
  expect_true("  kramdown" %in% lock)
  expect_true("  jekyll (4.4.1) sha256=aaa" %in% lock)
})

test_that("Ruby patch pins in workflows are relaxed to the series", {
  dir <- withr::local_tempdir()
  wf <- file.path(dir, ".github", "workflows")
  expect_no_error(relax_ruby_pins(dir))
  expect_length(pinned_ruby_workflows(dir), 0)

  fs::dir_create(wf)
  deploy <- c("    runs-on: ubuntu-latest",
              "        with:",
              '          ruby-version: "3.3.5"',
              "          bundler-cache: true",
              '          node-version: "20.1.2"')
  xfun::write_utf8(deploy, file.path(wf, "deploy.yml"))
  xfun::write_utf8(c("    runs-on: ubuntu-latest",
                     "          ruby-version: 3.10.2 # why"),
                   file.path(wf, "other.yaml"))
  kept <- c("    runs-on: ubuntu-latest",
            '          ruby-version: "3.3"',
            "          ruby-version: .ruby-version",
            "          ruby-version: ${{ matrix.ruby }}")
  xfun::write_utf8(kept, file.path(wf, "series.yml"))
  expect_setequal(pinned_ruby_workflows(dir), c("deploy.yml", "other.yaml"))

  relax_ruby_pins(dir)
  expect_equal(xfun::read_utf8(file.path(wf, "deploy.yml")),
               replace(deploy, 3, '          ruby-version: "3.3"'))
  expect_equal(xfun::read_utf8(file.path(wf, "other.yaml"))[2],
               '          ruby-version: "3.10" # why')
  expect_equal(xfun::read_utf8(file.path(wf, "series.yml")), kept)
  expect_length(pinned_ruby_workflows(dir), 0)
})

test_that("unreadable workflow files are skipped", {
  dir <- withr::local_tempdir()
  wf <- file.path(dir, ".github", "workflows")
  fs::dir_create(file.path(wf, "folder.yml"))
  latin1 <- c(charToRaw('ruby-version: "3.3.5" # '), as.raw(0xe9), as.raw(0x0a))
  writeBin(latin1, file.path(wf, "latin1.yml"))
  expect_no_error(relax_ruby_pins(dir))
  expect_length(pinned_ruby_workflows(dir), 0)
  expect_equal(readBin(file.path(wf, "latin1.yml"), "raw", 100), latin1)
})

test_that("check() reports a pinned Ruby only on a moving runner image", {
  site <- withr::local_tempdir()
  xfun::write_utf8("title: x", file.path(site, "_config.yml"))
  wf <- file.path(site, ".github", "workflows")
  fs::dir_create(wf)
  pin <- '          ruby-version: "3.3.5"'

  xfun::write_utf8(c("    runs-on: ubuntu-latest", pin),
                   file.path(wf, "deploy.yml"))
  suppressMessages(info <- check(site))
  expect_equal(info$pinned_workflows, "deploy.yml")
  expect_message(check(site), "pinned")

  xfun::write_utf8(c("    runs-on: ubuntu-24.04", pin),
                   file.path(wf, "deploy.yml"))
  suppressMessages(info <- check(site))
  expect_length(info$pinned_workflows, 0)
})
