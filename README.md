# perl-matrix

A reusable GitHub Actions workflow that tests a Perl distribution the way
CPAN smokers do. It builds the release tarball once, then every job runs
`cpanm --installdeps` and `cpanm --test-only` on that tarball.

It covers the environments that show up on CPAN Testers: Linux across old
and modern perls (5.10 through 5.44), Windows (Strawberry Perl), FreeBSD
and Solaris with their stock perls, and Cygwin. Failures show up here
before they show up as FAIL reports on CPAN Testers.

## Use

Create `.github/workflows/test.yml` in your repository:

```yaml
name: Test

on:
  push:
    branches: [ main ]
  pull_request:
    branches: [ main ]

jobs:
  environments:
    uses: nicomen/perl-matrix/.github/workflows/perl-matrix.yml@v1
```

The tarball is built with the tool the repository uses, found by which
file is there:

| File | Build |
|------|-------|
| `dist.ini` | `dzil build`, after installing its author deps |
| `minil.toml` | `minil dist` |
| `Build.PL` using Module::Build::Tiny | `mbtiny distdir`, then tar |
| `Build.PL` | `perl Build.PL && ./Build dist` |
| `Makefile.PL` | `perl Makefile.PL && make dist` (Module::Install too) |

Testing the tarball also catches files missing from it, which otherwise
only CPAN Testers sees. It is built once, on Linux, as on CPAN.

The build runs on a clean runner, without your home directory. A
Dist::Zilla setup that needs `~/.dzil/config.ini` (for example for
`[%User]` or an author from your global config), or a plugin bundle that
is not on CPAN, will not build. Put the author in `dist.ini` and use
bundles from CPAN.

`@v1` gets every release without breaking changes. Pin a release or a
commit if you want your CI frozen:

```yaml
    uses: nicomen/perl-matrix/.github/workflows/perl-matrix.yml@v1.0.0
```

The workflows fetch their scripts from the same commit, so a pinned
workflow keeps its scripts too. They are fetched outside your checkout,
so nothing from this repository ends up in your tarball.

## Inputs

All optional:

| Input | Default | Meaning |
|-------|---------|---------|
| `matrix` | none | Test matrix in GitHub's matrix syntax, as YAML text; replaces the next five inputs, see below |
| `perl-versions` | `5.10` … `5.44` | JSON array for the Linux matrix |
| `freebsd-releases` | `["14.3","15.0"]` | FreeBSD releases; `[]` disables the job |
| `windows-perl-versions` | `["5.38","5.40"]` | Strawberry perls for the Windows matrix; `[]` disables the job |
| `extra-modules` | none | Extra CPAN modules to install beyond declared deps |
| `cygwin` | `true` | Run the Cygwin job |
| `solaris` | `true` | Run the Solaris job |
| `build-perl-version` | `5.40` | Perl that builds the tarball |
| `artifact-name` | `perl-matrix-dist` | Artifact holding the tarball; change it when one workflow runs the matrix twice |

```yaml
jobs:
  environments:
    uses: nicomen/perl-matrix/.github/workflows/perl-matrix.yml@v1
    with:
      extra-modules: Moo
      solaris: false
```

### Choosing the environments yourself

The `matrix` input takes the same syntax as a job's `strategy.matrix`,
written as text under `|`, because GitHub only passes strings to a
reusable workflow:

```yaml
    with:
      matrix: |
        os:   [ubuntu-22.04, ubuntu-24.04]
        perl: ['5.10', '5.24', '5.36', '5.44']
        include:
          - { os: windows-2022, perl: '5.38' }
          - { os: freebsd-15.0, perl: system }
          - { os: cygwin }
        exclude:
          - { os: ubuntu-22.04, perl: '5.44' }
```

`os` is one of:

- a GitHub runner label (`ubuntu-24.04`, `windows-2022`, `macos-latest`);
  Windows gets Strawberry Perl
- `freebsd-<release>` or `solaris-<release>`, a VM from vmactions
- `cygwin`, Cygwin on a Windows runner

`perl` is a version, or `system` (the default) for the perl a FreeBSD,
Solaris or Cygwin image comes with. Quote versions: YAML reads `5.10` as
`5.1`.

The perls you can choose, as of December 2026:

| `os` | `perl` |
|------|--------|
| GitHub runners | any version [actions-setup-perl](https://github.com/shogo82148/actions-setup-perl) has: 5.8 to 5.44 on Linux and macOS, Strawberry 5.14 to 5.42 on Windows |
| `freebsd-*` | `5.40`, `5.42` (`system`), `5.44`, from FreeBSD packages |
| `solaris-*` | `5.38` (`system`) |
| `cygwin` | `system` |

## What it handles for you

The smoker environments need a few things that are easy to get wrong:

- Old perls get ExtUtils::MakeMaker upgraded before `cpanm --installdeps .`;
  the EUMM they bundle writes no MYMETA, which breaks dependency resolution
  silently.
- Cygwin bootstraps cpanm from cpanmin.us and installs the compiler
  packages XS builds need. When a job fails, the cpanm build logs are
  dumped into the job output.
- Solaris puts GNU tar first on `PATH`; the system tar rejects the pax
  headers in many CPAN tarballs.
- `AUTOMATED_TESTING=1` is set in every job, like a smoker. Interactive
  prompts must not block the build.

## Common pitfalls the matrix will catch

Bugs in dists and their test suites that each environment tends to expose:

### Windows (Strawberry)

- Backticks and `system` strings go through cmd.exe, which does not treat
  single quotes as quoting ("The filename, directory name, or volume label
  syntax is incorrect"). Quote with `"` on MSWin32, `'` elsewhere.
- `PATH`-like variables (`PERL5LIB`) are joined with `;`, not `:` — and
  `C:\` paths contain `:`, so a hardcoded `join(':', ...)` makes garbage.
  Use `$Config{path_sep}`.
- File::Find flattens `\` to `/` in the directories it is handed, so
  prefix-matching its names against an unnormalized path never matches.
  Forward slashes are safe in perl file operations on Windows; normalize
  toward `/`.
- `-x` tests extensions, not a permission bit; `chmod` is mostly a no-op.

### Cygwin

- `Cwd::abs_path` on a nonexistent path returns undef; create the path
  first.
- Tests run as an administrator, who can read `chmod 0000` files; probe
  instead of assuming permission checks work.

### FreeBSD / Solaris VMs

- Tests run as root, so permission-denial fixtures need the same probing.
- `/usr/bin/perl` may not exist; use `$^X` or `/usr/bin/env perl`.

### Old perls (5.10–5.16)

- `subtest` needs Test::More 0.96; declare it in TEST_REQUIRES, the core
  Test::More is older.
- Dual-life core modules miss newer APIs (e.g. `Module::CoreList::is_core`
  arrived in 3.07); declare the version you call.
- `s///r`, `say`, postfix deref and friends need newer perls than 5.10;
  the Linux 5.10 job catches them at compile time.

## Releasing to CPAN

`cpan-release.yml` uploads a tarball to PAUSE. Call it as a job that needs
your test jobs, so a release only goes out when every one of them passes,
and pass it their `artifact` output: it then uploads the exact tarball
they tested.

```yaml
name: Test

on:
  push:
    branches: [ main ]
    tags: [ 'v*' ]
  pull_request:
    branches: [ main ]

jobs:
  environments:
    uses: nicomen/perl-matrix/.github/workflows/perl-matrix.yml@v1

  release:
    needs: environments
    if: startsWith(github.ref, 'refs/tags/v')
    uses: nicomen/perl-matrix/.github/workflows/cpan-release.yml@v1
    with:
      artifact: ${{ needs.environments.outputs.artifact }}
    secrets: inherit
```

Push a tag to release: `git tag v1.23 && git push origin v1.23`. The tag
has to match the distribution's version, or nothing is uploaded.

The workflow only uploads the tarball. Your tool's release steps don't
run: Dist::Zilla's `[Git::Tag]`, `[NextRelease]` and other release
plugins, `minil release`, and `mbtiny`'s check for a Changes entry. Do
those before you push the tag.

Add your PAUSE login as repository secrets. With the GitHub CLI, put it in
environment variables first (`read -s` keeps the password off the screen
and out of your shell history), then set the secrets in the repository:

```sh
read -p "PAUSE username: " PAUSE_USERNAME
read -s -p "PAUSE password: " PAUSE_PASSWORD; echo
gh secret set PAUSE_USERNAME --body "$PAUSE_USERNAME"
gh secret set PAUSE_PASSWORD --body "$PAUSE_PASSWORD"
```

Add `--repo owner/name` to set them from elsewhere, so one login can go
into several repositories. Or set them under
Settings → Secrets and variables → Actions.

Without `artifact`, it builds and tests the tarball itself, on Linux with
perl 5.40 only (`perl-version` picks another perl), so it also works on
its own in a workflow that only runs on tags:

```yaml
on:
  push:
    tags: [ 'v*' ]

jobs:
  release:
    uses: nicomen/perl-matrix/.github/workflows/cpan-release.yml@v1
    secrets: inherit
```

## Dependency graph

GitHub's dependency graph does not parse CPAN manifests. The
`cpan-dependency-submission.yml` workflow fills the gap through the
[dependency submission API](https://docs.github.com/en/rest/dependency-graph/dependency-submission):
it builds the tarball, reads its META.json, maps each requirement to its CPAN distribution
via MetaCPAN, and submits them as `pkg:cpan/...` packages. They then show
up under Insights → Dependency graph and in SBOM exports.

```yaml
name: Dependency graph

on:
  push:
    branches: [ main ]

permissions:
  contents: write

jobs:
  cpan:
    uses: nicomen/perl-matrix/.github/workflows/cpan-dependency-submission.yml@v1
```

Dependabot alerts do not cover CPAN packages. For those, use the security
advisories workflow below.

## Security advisories

`cpan-audit.yml` checks your dependencies against the
[CPAN Security Advisory database](https://github.com/briandfoy/cpan-security-advisory),
using [CPAN::Audit](https://metacpan.org/pod/CPAN::Audit) with the latest
advisories on every run. It does what Dependabot does for other languages:

- Each advisory shows up as an alert under Security → Code scanning,
  pointing at the prerequisite in `Makefile.PL`. The alert closes once the
  advisory no longer applies.
- When raising a minimum version avoids an advisory, it opens a pull
  request that does it, like `'Plack' => 0` becoming `'Plack' => '1.0056'`.
  Later runs update the same pull request.

A prerequisite is reported when the versions it allows include one that an
advisory affects. `'Plack' => 0` allows every Plack ever released, so it is
reported until the minimum is past the last fixed advisory. The whole
dependency tree, as `cpanm --installdeps` installs it, is checked too.
Advisories with no fixed release are reported, but no pull request can fix
them.

Prerequisites come from the release tarball's META.json, so they are the
ones users get, whatever tool builds the dist. Pull requests change the
line where a prerequisite is declared, in `Makefile.PL`, `Build.PL`,
`cpanfile` or `dist.ini`. A module that Dist::Zilla's `[AutoPrereqs]`
found is added to the `[Prereqs]` section of `dist.ini`.

```yaml
name: CPAN audit

on:
  push:
    branches: [ main ]
  schedule:
    - cron: '17 5 * * *'
  workflow_dispatch:

jobs:
  audit:
    uses: nicomen/perl-matrix/.github/workflows/cpan-audit.yml@v1
    permissions:
      contents: write
      pull-requests: write
      security-events: write
```

The schedule matters: new advisories come out after you push.

| Input | Default | Meaning |
|-------|---------|---------|
| `installed` | `true` | Also check the whole dependency tree |
| `include-core` | `false` | Also check declared modules that ship with perl |
| `exclude` | none | Advisory ids or CVEs to ignore, separated by spaces |
| `sarif` | `true` | Upload the advisories as code scanning alerts |
| `pull-request` | `true` | Open a pull request that raises minimums |
| `fail` | `false` | Fail the job when there are advisories |
| `artifact-name` | `cpan-audit` | Artifact holding the report; change it when one workflow runs the audit twice |
| `perl-version` | `5.40` | Perl used to configure the dist |

Code scanning is free on public repositories. Private repositories need
GitHub Advanced Security; without it, set `sarif: false` and `fail: true`,
and read the report in the job summary.

Pull requests made with the default `GITHUB_TOKEN` don't start other
workflows, so your tests won't run on them until you push to the branch.
Pass a personal access token or app token as the `token` secret to avoid
that:

```yaml
    uses: nicomen/perl-matrix/.github/workflows/cpan-audit.yml@v1
    secrets:
      token: ${{ secrets.CPAN_AUDIT_TOKEN }}
```

The scripts run locally too. From your dist, with CPAN::Audit installed
and perl-matrix checked out next to it:

```sh
perl ../perl-matrix/script/build-dist --out /tmp/dist
cpanm -L local --installdeps /tmp/dist/*.tar.gz
perl ../perl-matrix/script/cpan-audit-report --meta /tmp/dist/META.json \
  --installed local --bumps bumps.json
perl ../perl-matrix/script/bump-prereqs bumps.json
```

Dependabot itself still works for the actions in your workflows. Add
`.github/dependabot.yml`:

```yaml
version: 2
updates:
  - package-ecosystem: github-actions
    directory: /
    schedule:
      interval: weekly
```

## Notes

- FreeBSD and Solaris run in VMs via the vmactions actions; tests run as
  root there, so tests that rely on permission checks (e.g. `chmod 0000`)
  should probe instead of assuming.
- Windows jobs run Strawberry Perl natively (PowerShell, `gmake`); the
  Cygwin job tests the POSIX-on-Windows side separately.
