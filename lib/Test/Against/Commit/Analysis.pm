package Test::Against::Commit::Analysis;
use strict;
use 5.14.0;
our $VERSION = '0.17';
# core modules
use Archive::Tar;
use Carp;
use Cwd;
#use File::Path ( qw| make_path | );
use File::Spec;
#use File::Temp ( qw| tempfile | );
# non-core modules
#use CPAN::cpanminus::reporter::RetainReports;
use Data::Dump ( qw| dd pp | );
use JSON;
use Path::Tiny;
use Text::CSV_XS;

=head1 NAME

Test::Against::Commit::Analysis - Salvage incomplete results from Test::Against::Commit

=head1 SYNOPSIS

TK

=head1 DESCRIPTION

=head2 The Problem Addressed by This Library

TK

=head1 METHODS

=head2 C<new()>

TK

=head2 C<analyze_json_logs()>

=over 4

=item * Purpose

Create a character-delimited-values file summarizing the results of a given
run.  The delimiter defaults to a pipe (C<|>), thereby creating a
pipe-separated values file (C<.psv>), but you may select a comma (C<,>),
generating a comma-separated-values file (C<.csv>) as well.

=item * Arguments

    my $fcdvfile = $self->analyze_json_logs( { verbose => 1, sep_char => '|' } );

Hash reference with these elements:

=over 4

=item * C<verbose>

Extra information provided on STDOUT.  Optional; defaults to being off;
provide a Perl-true value to turn it on.  Scope is limited to this method.

=item * C<sep_char>

Delimiter character.  Optional; defaults to pipe (C<|>), but comma (C<,>) may
also be chosen.

=back

=item * Return Value

String holding absolute path to the C<.psv> or C<.csv> file created.

=item * Comment

As a precaution, the function creates a tarball to archive the F<.log.json>
files for a given run.

=back

=cut

=pod

We need to learn:

Current state of $self

Contents of $args:  At first glance, only 'verbose' and 'sep_char'

Modules we need:
    Carp; Data::Dump; File::Spec; Path::Tiny; JSON; Text::CSV_XS; Archive::Tar; Cwd; 

Modules we (probably) don't need:
    File::Path ( qw| make_path | ); File::Temp ( qw| tempfile | ); CPAN::cpanminus::reporter::RetainReports;

Modules we (probably) won't need further in lib/Test/Against/Commit.pm:
    Path::Tiny; JSON; Text::CSV_XS; Archive::Tar; Cwd

TAC methods we need to move over here:

* analyze_json_logs()

* _list_log_files()

* _archive_log_files()

* _create_csv_file()

=cut

sub analyze_json_logs {
    my ($self, $args) = @_;
    # TODO: If we don't have an $args supplied at all, that's okay provided we
    # can ensure that we will have a default sep_char set
    # Test this method with hash ref but lacking 'verbose'
    # Test this method with hash ref but lacking 'sep_char'
    # Test this method with hash ref but both KVPs
    # Test this method with no arg
    croak "analyze_json_logs: Must supply hash ref as argument"
        unless ( ( defined $args ) and ( ref($args) eq 'HASH' ) );
    my $verbose     = delete $args->{verbose}   || '';
    my $sep_char    = delete $args->{sep_char}  || '|';
    croak "analyze_json_logs: Currently only pipe ('|') and comma (',') are supported as delimiter characters"
        unless ($sep_char eq '|' or $sep_char eq ',');

    # Locate our log.json files
    my $json_log_files = $self->_list_log_files();
    # Test without verbose
    dd($json_log_files) if $verbose;

    # As a precaution, we archive those log.json files.
    $self->_archive_log_files( {
        json_log_files  => $json_log_files,
        # $verbose: ensure that it is initialized, if only to ''
        verbose         => $verbose,
    } );

    # Having archived our log.json files, we now proceed to read them and to
    # write a pipe- (or comma-) separated-values file summarizing the run.
    my %data = ();
    for my $log (@{$json_log_files}) {
        my $flog = File::Spec->catfile($self->{results_dir}, $log);
        my %this = ();
        my $f = Path::Tiny::path($flog);
        my $decoded;
        {
            local $@;
            eval { $decoded = decode_json($f->slurp_utf8); };
            if ($@) {
                warn "JSON decoding problem in $flog: <$@>";
                eval { $decoded = JSON->new->decode($f->slurp_utf8); };
            }
        }
        map { $this{$_} = $decoded->{$_} } ( qw| author distname grade | );
        $data{$decoded->{dist}} = \%this;
    }

    # Now we create a CSV file (really ... a PSV)
    my $fcdvfile = $self->_create_csv_file( {
        # $verbose: ensure that it is initialized, if only to ''
        sep_char        => $sep_char,
        data            => \%data,
        # $verbose: ensure that it is initialized, if only to ''
        verbose         => $verbose,
    } );

    return $fcdvfile;
}

sub _list_log_files {
    my $self = shift;
    my $analysis_dir = $self->{analysis_dir};
    opendir my $DIRH, $analysis_dir or croak "Unable to open $analysis_dir for reading";
    my @json_log_files = sort map { File::Spec->catfile('analysis', $_) }
        grep { m/\.log\.json$/ } readdir $DIRH;
    closedir $DIRH or croak "Unable to close $analysis_dir after reading";
    return \@json_log_files;
}

sub _archive_log_files {
    my ($self, $args) = @_;
    # TODO: Is this file name self-documenting enough?  Need datestamp?
    my $output = join('.' => (
        $self->{title},
        $self->{install},
        'log',
        'json',
        'tar',
        'gz'
    ) );
    my $foutput = File::Spec->catfile($self->{storage_dir}, $output);
    # Test this without $args->{verbose}
    say "Output will be: $foutput" if $args->{verbose};
    my $versioned_results_dir = $self->{results_dir};
    my $previous_cwd = cwd();
    chdir $self->{results_dir} or croak "Unable to chdir to $self->{results_dir}";
    # Test this without $args->{verbose}
    say "Now in $self->{results_dir}" if $args->{verbose};
    my $tar = Archive::Tar->new;
    $tar->add_files(@{$args->{json_log_files}});
    $tar->write($foutput, COMPRESS_GZIP);
    croak "$foutput not created" unless (-f $foutput);
    # Test this without $args->{verbose}
    say "Created archive $foutput" if $args->{verbose};
    chdir $previous_cwd or croak "Unable to change back to $previous_cwd";
    return 1;
}

sub _create_csv_file {
    my ($self, $args) = @_;

    my $cdvfile = join('.' => (
        $self->{title},
        $self->{install},
        (($args->{sep_char} eq ',') ? 'csv' : 'psv'),
    ) );
    my $fcdvfile = File::Spec->catfile($self->{storage_dir}, $cdvfile);
    # Test this without $args->{verbose}
    say "Output will be: $fcdvfile" if $args->{verbose};

    my @fields = ( qw| author distname grade | );
    my $install = $self->{install};
    my $columns = [
        'dist',
        @fields,
    ];
    my $psv = Text::CSV_XS->new({
        binary => 1,
        auto_diag => 1,
        sep_char => $args->{sep_char},
        eol => $/,
    });
    open my $OUT, ">:encoding(utf8)", $fcdvfile
        or croak "Unable to open $fcdvfile for writing";
    $psv->print($OUT, $columns), "\n" or $psv->error_diag;
    for my $dist (sort keys %{$args->{data}}) {
        $psv->print($OUT, [
           $dist,
           @{$args->{data}->{$dist}}{@fields},
        ]) or $psv->error_diag;
    }
    close $OUT or croak "Unable to close $fcdvfile after writing";
    croak "$fcdvfile not created" unless (-f $fcdvfile);
    # Test this without $args->{verbose}
    say "Examine ",
        (($args->{sep_char} eq ',') ? 'comma' : 'pipe'),
        "-separated values in $fcdvfile"
            if $args->{verbose};
    return $fcdvfile;
}

1;
