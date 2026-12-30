## Update

This is an update of jekylldown, from 0.3.4 to 0.3.5. It fixes the
deploy workflow of new sites: the 'al-folio' template pins a Ruby patch
release that is not available on GitHub's current `ubuntu-latest`
runners, so the first deploy of a new site failed. `new_site()` and
`migrate_hugo()` now ask for the Ruby series instead, and `check()`
points out existing sites with the problem. On Windows,
`install_ruby()` now downloads a fixed Ruby release, because Jekyll does
not install on the newest one. The details are in NEWS.md.

## Test environments

* local: Ubuntu 22.04.5 LTS, R version 4.4.1 (2024-06-14)
* GitHub Actions: ubuntu-latest (R release) and windows-latest (R release),
  R CMD check, plus a Windows end-to-end run that installs Ruby and
  builds two sites

## R CMD check results

0 errors | 0 warnings | 2 notes

Both notes come from the local machine:

* The suggested package 'archive' is not installed there.
* The check could not verify the current time.

## Reverse dependencies

There are no reverse dependencies.

## Notes for the reviewer

* The package drives Jekyll, a Ruby program, through its command line.
  Ruby, bundler and jekyll are listed in SystemRequirements and are
  not needed to install the package, run the tests or run the
  examples. Everything that needs them is wrapped in \dontrun{} and
  skips in the tests when the toolchain is absent.
* The other examples run in a site scaffolded under tempfile() with the
  locally generated minima theme, without network access, and remove
  the site afterwards. Nothing is written outside tempdir() at install,
  test or example time.
