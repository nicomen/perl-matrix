package PerlMatrix::Prereqs;
# Read a distribution's declared prerequisites and find or change where a
# module's minimum version is written. Shared by the scripts in script/.
# Uses core modules only.
use strict;
use warnings;
use Exporter 'import';
use CPAN::Meta ();

our @EXPORT_OK = qw(read_requires locate_prereq set_minimum MANIFESTS);

# Files a prerequisite can be declared in, in the order they are searched.
use constant MANIFESTS => qw(Makefile.PL Build.PL cpanfile dist.ini);

# Returns a list of { module, phase, requirement } for every 'requires'
# entry, skipping 'perl'. Reads $meta_file, or else MYMETA.json, META.json,
# MYMETA.yml or META.yml: what Makefile.PL and Build.PL write, or the
# META.json that script/build-dist takes from the release tarball.
sub read_requires {
    my ($meta_file, @phases) = @_;
    @phases = qw(configure build test runtime) unless @phases;
    ($meta_file) = grep { -f } qw(MYMETA.json META.json MYMETA.yml META.yml)
        unless defined $meta_file;
    die "no META.json; run script/build-dist, or 'perl Makefile.PL' first\n"
        unless $meta_file && -f $meta_file;
    my $prereqs = CPAN::Meta->load_file($meta_file)->prereqs;
    my @requires;
    for my $phase (@phases) {
        my $req = $prereqs->{$phase}{requires} or next;
        push @requires, map { { module => $_, phase => $phase, requirement => $req->{$_} } }
                        grep { $_ ne 'perl' } sort keys %$req;
    }
    return @requires;
}

# The module name as a word: not part of a longer package name.
sub _name_re { my ($m) = @_; qr/(?<![\w:])\Q$m\E(?![\w:])/ }

# Returns (file, line number) of the first line declaring $module, or the
# first manifest that exists and line 1 when no line names it.
sub locate_prereq {
    my ($module) = @_;
    my $re = _name_re($module);
    my $fallback;
    for my $file (grep { -f } MANIFESTS) {
        $fallback //= $file;
        open my $fh, '<', $file or next;
        while (my $line = <$fh>) {
            return ($file, $.) if $line =~ $re;
        }
    }
    return ($fallback // 'Makefile.PL', 1);
}

# Raises the minimum version of $module to $version where it is declared:
#   'Foo::Bar' => '1.2',    Foo::Bar => 0,    requires 'Foo::Bar', '1.2';
#   requires 'Foo::Bar';    (cpanfile, no version yet)
#   Foo::Bar = 1.2          (dist.ini, in a [Prereqs] section)
# A module dist.ini doesn't list ([AutoPrereqs] found it) is added to its
# [Prereqs] section; Dist::Zilla keeps the higher of the two minimums.
# Returns the file changed, or undef when no line could be rewritten.
sub set_minimum {
    my ($module, $version) = @_;
    my $name = _name_re($module);
    for my $file (grep { -f } MANIFESTS) {
        my @lines = _lines($file);
        my ($changed, $prereqs);
        for (@lines) {
            if ($file eq 'dist.ini') {
                $prereqs = /^\s*\[\s*Prereqs\s*(?:\/|\])/ ? 1 : 0 if /^\s*\[/;
                $changed = s/^(\s*\Q$module\E\s*=[ \t]*)v?[\d._]*/$1$version/ if $prereqs;
            }
            elsif (/$name/) {
                $changed = s/((['"]?)\Q$module\E\2\s*(?:=>|,)\s*)(['"]?)v?[\d._]+\3/$1'$version'/
                        || s/(\brequires\s+(['"])\Q$module\E\2)\s*;/$1, '$version';/;
            }
            last if $changed;
        }
        return _write($file, @lines) if $changed;
    }
    return _add_to_dist_ini($module, $version) if -f 'dist.ini';
    return;
}

sub _add_to_dist_ini {
    my ($module, $version) = @_;
    my @lines = _lines('dist.ini');
    my ($at) = grep { $lines[$_] =~ /^\s*\[\s*Prereqs\s*\]/ } 0 .. $#lines;
    if (defined $at) {
        splice @lines, $at + 1, 0, "$module = $version\n";
    }
    else {
        push @lines, "\n" if @lines && $lines[-1] !~ /^\s*$/;
        push @lines, "[Prereqs]\n", "$module = $version\n";
    }
    return _write('dist.ini', @lines);
}

sub _lines {
    my ($file) = @_;
    open my $in, '<', $file or die "cannot read $file: $!\n";
    return <$in>;
}

sub _write {
    my ($file, @lines) = @_;
    open my $out, '>', $file or die "cannot write $file: $!\n";
    print {$out} @lines;
    close $out or die "cannot write $file: $!\n";
    return $file;
}

1;
