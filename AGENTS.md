# Agent and Contributor Notes

## Ebuild bump checklist

For every version bump, run all four steps from the repo root and fix errors
before committing:

```bash
ebuild <category>/<package>/<pkg>-<ver>.ebuild manifest
ebuild <category>/<package>/<pkg>-<ver>.ebuild clean install
pkgcheck scan <category>/<package>/
pkgcheck scan -C PentooCI --exit PentooCI --net --arches amd64
```

`ebuild install` only builds the package - it does **not** check that declared
dependencies exist in the tree at the required version. `pkgcheck scan` is the
step that catches `NonexistentDeps` / `NonsolvableDeps`. If you raise a dep
version constraint, pkgcheck will tell you immediately if that version needs to
be bumped first.

The last command is the whole-repo scan that CI runs. Don't skip it: some
checks, such as `MatchingChksums`, only run at repo scope and are silently left
out when you scan a single package.

`ebuild install` also doesn't merge the package, so it can't detect files that
another package owns. Look at what it installed under
`/var/tmp/portage/<category>/<pkg>-<ver>/image`. A Python package should add
only its own module and `.dist-info` to `site-packages`, not stray upstream
folders such as `docs` or `overrides`.

## Pull Request Requirements

All commits in a pull request must be GPG-signed. PRs with unsigned commits
will not be merged.

To sign commits by default:

```
git config --global commit.gpgsign true
```

## Versioning the metapackages

The metapackages in `pentoo/` (`pentoo`, `pentoo-core`, `pentoo-desktop`,
`pentoo-wireless`, `rfctf-client`, `zero-system` and the rest, but not
`pentoo-installer` or `pentoo-opencl`) are versioned `YEAR.QUARTER`. QUARTER
counts from 0:

| Months              | QUARTER |
|---------------------|---------|
| January - March     | 0       |
| April - June        | 1       |
| July - September    | 2       |
| October - December  | 3       |

- Each metapackage has one ebuild. The first change to it in a quarter
  renames that ebuild to the quarter's version with `git mv`, e.g.
  `pentoo-core-2026.2.ebuild` -> `pentoo-core-2026.3.ebuild`. Don't make a
  `-r1` of the previous quarter's version.
- Further changes in the same quarter are revision bumps of that version:
  `zero-system-2026.3` -> `zero-system-2026.3-r1` -> `zero-system-2026.3-r2`.
- `pentoo-core` writes `${PV}` into `/etc/pentoo-release`, so its version is
  the Pentoo release users see.
- Versions from 2025 and earlier number the quarters 1 to 4 (e.g.
  `pentoo-scanner-2025.2`). Leave them as they are; the next change moves them
  to the current quarter's version.

## Bumping Go-based ebuilds

Go packages in this overlay fetch a pre-vendored dependency tarball from
[pentoo/pentoo-golang-dist](https://github.com/pentoo/pentoo-golang-dist)
releases (named `<package>-<version>-deps.tar.xz`).

**The workflow must run and succeed before the Manifest can be regenerated.**

### Steps

1. **Trigger the golang-dist workflow** for the package:

   ```
   gh workflow run net-analyzer-nuclei.yml --repo pentoo/pentoo-golang-dist -f version=3.11.1
   ```

   The workflow filename follows the pattern `<category>-<package>.yml`
   (forward slash replaced by hyphen). List all available workflows with:

   ```
   gh workflow list --repo pentoo/pentoo-golang-dist
   ```

2. **Wait for the workflow to finish:**

   ```
   gh run watch <RUN_ID> --repo pentoo/pentoo-golang-dist
   ```

   The run URL is printed by the previous command.

3. **Copy the existing ebuild** to the new version:

   ```
   cp nuclei-3.11.0.ebuild nuclei-3.11.1.ebuild
   ```

   No content changes are needed if the ebuild uses `${PV}` throughout.

4. **Regenerate the Manifest:**

   ```
   ebuild nuclei-3.11.1.ebuild manifest
   ```

   This downloads the source tarball and the deps tarball from
   pentoo-golang-dist releases.

## Bumping nuclei-templates

`nuclei-templates` is not a Go package - it only ships YAML template files.
Copy the ebuild and regenerate the Manifest directly; no workflow is needed.

## github-archive.eclass

Use `github-archive.eclass` whenever an ebuild fetches a source archive
directly from GitHub. It eliminates the boilerplate of setting `SRC_URI`, `S`,
and `HOMEPAGE` by hand.

Set `GITHUB_REPOSITORY="owner/repo"` before inheriting. The eclass supports
four modes:

- **Auto tag from PV** (most common) - set nothing else; the tag is derived as
  `v${PV}` (underscores become hyphens, e.g. PV `1.2_beta1` -> tag
  `v1.2-beta1`):

  ```bash
  GITHUB_REPOSITORY="dirkjanm/adidnsdump"
  inherit github-archive
  ```

- **Explicit tag** - when the tag does not follow the `v${PV}` pattern:

  ```bash
  GITHUB_REPOSITORY="owner/repo"
  GITHUB_TAG="release-1.2.3"
  inherit github-archive
  ```

- **Commit snapshot** - pin to a specific commit SHA:

  ```bash
  GITHUB_REPOSITORY="owner/repo"
  GITHUB_COMMIT="12c119fa857ba62ad3d4c23e6a413a8100961a69"
  inherit github-archive
  ```

- **Release asset** - fetch a named asset from GitHub Releases instead of the
  auto-generated source tarball (useful when upstream ships a custom archive):

  ```bash
  GITHUB_REPOSITORY="rizinorg/cutter"
  GITHUB_RELEASE_ASSET="Cutter-v${PV}-src.tar.gz"
  inherit github-archive
  ```

Do NOT use `github-archive.eclass` for Go packages that need a deps tarball
from `pentoo-golang-dist` - those set their own `SRC_URI` explicitly.

## Python test failures

When bumping Python packages that enable tests with `distutils_enable_tests pytest`,
two classes of test failures are common in CI.

### Unpackaged test dependency

A test file imports a module that is not in the overlay or Gentoo tree. Use
`EPYTEST_IGNORE` (passes `--ignore` to pytest) to skip collection entirely.
Do **not** use `EPYTEST_DESELECT` here - `--deselect` runs after collection and
will still fail if the file raises an `ImportError` on import:

```bash
EPYTEST_IGNORE=(
	# requires foo which is not packaged
	tests/test_foo.py
)
distutils_enable_tests pytest
```

Identify unpackaged deps from the CI error: `ModuleNotFoundError: No module named 'foo'`.

If only a few files are affected, use `EPYTEST_IGNORE`. If the unpackaged dep
is spread across many files or directories, use `RESTRICT="test"` instead -
enumerating dozens of paths is not maintainable.

Use `EPYTEST_DESELECT` only for tests that collect successfully but should be
skipped for other reasons (e.g. need a live network connection or hardware).

### API change breaks a dependent package's tests

When bumping package A and package B's tests import from A, an API rename in A
can break B's `conftest.py` and fail all of B's tests. If the break is in
`conftest.py`, deselecting individual tests will not help - add `RESTRICT="test"`
to B and tighten B's dep to `>=A-newversion`:

```bash
# in package B's ebuild:
RDEPEND=">=dev-python/package-a-X.Y.Z[${PYTHON_USEDEP}]"
RESTRICT="test"
```

Check for this when bumping a library used by other packaged tools: look at
packages that RDEPEND on it and check if any run its test suite.

## Cryptodome vs pycryptodome

`dev-python/pycryptodomex` has been removed from this overlay - do not add it
back or depend on it. Use `dev-python/pycryptodome` instead (provides the
`Crypto` namespace).

When a package imports from `Cryptodome` (the `pycryptodomex` namespace),
patch it in `python_prepare_all` with a targeted sed:

```bash
python_prepare_all() {
	sed -i \
		-e 's#Cryptodome\.#Crypto.#g' \
		-e "s#'Cryptodome'#'Crypto'#g" \
		-e 's#"Cryptodome"#"Crypto"#g' \
		$(grep -rl --color=never 'Cryptodome' .) || die
	distutils-r1_python_prepare_all
}
```

Use the three-expression form above, not a simple `s#Cryptodome#Crypto#g`,
to avoid mangling identifiers like `pyCryptodomeX` that contain `Cryptodome`
as a substring.
