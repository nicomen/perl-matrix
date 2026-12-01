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
    uses: nicomen/perl-matrix/.github/workflows/perl-matrix.yml@main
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

`@main` follows this repository. Pin a commit if you want your CI frozen:

```yaml
    uses: nicomen/perl-matrix/.github/workflows/perl-matrix.yml@<sha>
```

The workflows fetch their scripts from the same commit, so a pinned
workflow keeps its scripts too. They are fetched outside your checkout,
so nothing from this repository ends up in your tarball.

## Inputs

All optional:

| Input | Default | Meaning |
|-------|---------|---------|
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
    uses: nicomen/perl-matrix/.github/workflows/perl-matrix.yml@main
    with:
      extra-modules: Moo
      solaris: false
```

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
    uses: nicomen/perl-matrix/.github/workflows/perl-matrix.yml@main

  release:
    needs: environments
    if: startsWith(github.ref, 'refs/tags/v')
    uses: nicomen/perl-matrix/.github/workflows/cpan-release.yml@main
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
    uses: nicomen/perl-matrix/.github/workflows/cpan-release.yml@main
    secrets: inherit
```

## Dependency graph

GitHub's dependency graph does not parse CPAN manifests. The
`cpan-dependency-submission.yml` workflow fills the gap through the
[dependency submission API](https://docs.github.com/en/rest/dependency-graph/dependency-submission):
it reads the dist's MYMETA, maps each requirement to its CPAN distribution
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
    uses: nicomen/perl-matrix/.github/workflows/cpan-dependency-submission.yml@main
```

Dependabot alerts do not cover CPAN packages; for known-vulnerability
checks, run [CPAN::Audit](https://metacpan.org/pod/CPAN::Audit) as well.

## Notes

- FreeBSD and Solaris run in VMs via the vmactions actions; tests run as
  root there, so tests that rely on permission checks (e.g. `chmod 0000`)
  should probe instead of assuming.
- Windows jobs run Strawberry Perl natively (PowerShell, `gmake`); the
  Cygwin job tests the POSIX-on-Windows side separately.
