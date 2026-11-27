# perl-matrix

A reusable GitHub Actions workflow that tests a Perl distribution the way
CPAN smokers do: `cpanm --installdeps .`, then
`perl Makefile.PL && make && make test`.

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

The distribution needs a `Makefile.PL` (ExtUtils::MakeMaker).

`@main` follows this repository. Pin a commit if you want your CI frozen:

```yaml
    uses: nicomen/perl-matrix/.github/workflows/perl-matrix.yml@<sha>
```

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

## Notes

- FreeBSD and Solaris run in VMs via the vmactions actions; tests run as
  root there, so tests that rely on permission checks (e.g. `chmod 0000`)
  should probe instead of assuming.
- Windows jobs run Strawberry Perl natively (PowerShell, `gmake`); the
  Cygwin job tests the POSIX-on-Windows side separately.
