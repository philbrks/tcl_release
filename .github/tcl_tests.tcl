# tcl_package_checks.tcl -- Run inside tclsh by the installer test suite.
# Exit 0 on success, 1 on any failure.

set failed 0

# List of packages to verify.  Add new entries here as packages are added
# to the installer.
set packages {
    sqlite3
    thread
    tcl::zlib
    tdbc
    tdbc::odbc
    tdbc::sqlite3
    Img
    tdom
    itcl
    tls
    dde
    udp
    Tktable
    twapi
    math
    scrollutil
    tablelist
    treectrl
}

# Packages from tcllib.  One line (or wrapped group) per module.
# An entry of the form {name version} asks for that major version, for the
# packages that are shipped in more than one.
#
# Left out on purpose:
#   sha256c          Part of tcllibc.  Loading it directly compiles C code.
#   S3, xsxp         Need TclXML, which is not in the installer.
#   pt::rde::nx      Needs nx (NSF), which is not in the installer.
#   struct 1         Needs struct::matrix 1.2.1, which tcllib no longer ships.
#   term::ansi::ctrl::unix               Needs the Unix programs stty and tput.
#   doctools::{idx,toc}::{export,import}::<format>, page::<plugin>,
#   pt::peg::{export,import}::<format>   Plugins.  Only their plugin managers
#                                        can load them.
set tcllib_packages {
    tcllib
    aes
    asn
    base32 base32::core base32::hex
    ascii85 base64 uuencode yencode
    bee
    bench bench::in bench::out::csv bench::out::text
    bibtex
    blowfish
    cache::async
    clay
    clock::iso8601 clock::rfc2822
    cmdline
    comm
    control
    coroutine coroutine::auto
    counter
    cksum crc16 crc32 sum
    cron
    csv
    debug debug::caller debug::heartbeat debug::timestamp
    defer
    des tclDES tclDESjr
    dicttool
    dns ip resolv spf
    docstrip docstrip::util
    doctools doctools::changelog doctools::cvs
    doctools::html doctools::html::cssdefaults doctools::msgcat
        doctools::nroff::man_macros doctools::tcl::parse doctools::text
    {doctools::idx 1} {doctools::idx 2} doctools::idx::export
        doctools::idx::import doctools::idx::parse doctools::idx::structure
        doctools::msgcat::idx::c doctools::msgcat::idx::de
        doctools::msgcat::idx::en doctools::msgcat::idx::fr
    doctools::msgcat::toc::c doctools::msgcat::toc::de
        doctools::msgcat::toc::en doctools::msgcat::toc::fr {doctools::toc 1}
        {doctools::toc 2} doctools::toc::export doctools::toc::import
        doctools::toc::parse doctools::toc::structure
    dtplite
    fileutil fileutil::decode fileutil::multi fileutil::multi::op
        fileutil::paths fileutil::traverse
    ftp ftp::geturl
    ftpd
    fileutil::magic::cfront fileutil::magic::cgen fileutil::magic::filetype
        fileutil::magic::rt
    generator
    gpx
    grammar::aycock grammar::aycock::debug grammar::aycock::runtime
    grammar::fa grammar::fa::dacceptor grammar::fa::dexec grammar::fa::op
    grammar::me::cpu grammar::me::cpu::core grammar::me::cpu::gasm
        grammar::me::tcl grammar::me::util
    grammar::peg grammar::peg::interp
    hook
    html
    htmlparse
    autoproxy
    httpd
    http::wget
    ident
    imap4
    inifile
    interp interp::delegate::method interp::delegate::proc
    irc picoirc
    javascript
    jpeg
    json json::write
    lambda
    lazyset
    ldap ldapx
    log logger logger::appender logger::utils
    map::geocode::nominatim map::slippy map::slippy::cache
        map::slippy::fetcher
    mapproj
    Markdown
    math math::bigfloat math::bignum math::calculus math::calculus::symdiff
        math::changepoint math::combinatorics math::complexnumbers
        math::constants math::decimal math::exact math::figurate math::filters
        math::fourier math::fuzzy math::geometry math::interpolate
        math::linearalgebra math::machineparameters math::numtheory
        math::optimize math::PCA math::polynomials math::probopt
        math::quasirandom math::rationalfunctions math::roman math::special
        math::statistics math::trig
    md4
    {md5 1} {md5 2}
    md5crypt
    mime smtp
    mkdoc
    multiplexer
    namespacex
    ncgi
    nettool nettool::available_ports
    nmea
    nameserv nameserv::auto nameserv::common nameserv::server
    nntp
    time
    oauth
    oo::dialect
    oo::meta oo::option
    oo::util
    otp
    page::config::peg page::gen::peg::canon page::gen::peg::cpkg
        page::gen::peg::hb page::gen::peg::ser page::gen::tree::text
        page::parse::lemon page::parse::peg page::parse::peghb
        page::parse::pegser page::pluginmgr page::reader::hb page::reader::ser
        page::reader::treeser page::util::flow page::util::peg
        page::util::quote page::writer::hb page::writer::identity
        page::writer::null page::writer::peg page::writer::ser
        page::writer::tpc page::writer::tree
    pki
    pluginmgr
    png
    pop3
    pop3d pop3d::dbox pop3d::udb
    practcl
    odie::processman processman
    profiler
    char pt::ast pt::cparam::configuration::critcl
        pt::cparam::configuration::tea pt::parse::peg pt::pe pt::pe::op
        pt::peg pt::peg::container pt::peg::container::peg pt::peg::export
        pt::peg::from::json pt::peg::from::peg pt::peg::import pt::peg::interp
        pt::peg::op pt::peg::to::container pt::peg::to::cparam
        pt::peg::to::json pt::peg::to::param pt::peg::to::peg
        pt::peg::to::tclparam pt::pgen pt::rde pt::rde::oo
        pt::tclparam::configuration::nx pt::tclparam::configuration::snit
        pt::tclparam::configuration::tcloo pt::util text::write
    rc4
    rcs
    report
    rest
    ripemd128 ripemd160
    SASL SASL::NTLM SASL::SCRAM SASL::XGoogleToken
    {sha1 1} {sha1 2} sha256
    simulation::annealing simulation::montecarlo simulation::random
    smtpd
    {snit 1} {snit 2}
    soundex
    stooop switched
    string::token string::token::shell
    stringprep stringprep::data unicode unicode::data
    {struct 2} struct::disjointset {struct::graph 1} {struct::graph 2}
        struct::graph::op struct::list struct::list::test struct::map
        struct::matrix struct::pool struct::prioqueue struct::queue
        struct::record struct::set struct::skiplist struct::stack
        {struct::tree 1} {struct::tree 2}
    tar
    tcllibc
    tepam tepam::doc_gen
    term term::ansi::code term::ansi::code::attr term::ansi::code::ctrl
        term::ansi::code::macros term::ansi::send term::interact::menu
        term::interact::pager term::receive term::receive::bind term::send
    textutil textutil::adjust textutil::expander textutil::patch
        textutil::repeat textutil::split textutil::string textutil::tabify
        textutil::trim textutil::wcswidth
    tie tie::std::array tie::std::dsource tie::std::file tie::std::growfile
        tie::std::log tie::std::rarray
    tiff
    tool
    transfer::connect transfer::copy transfer::copy::queue
        transfer::data::destination transfer::data::source transfer::receiver
        transfer::transmitter
    treeql
    throw try
    nameserv::cluster udpcluster
    uevent uevent::onidle
    units
    uri uri::urn
    uuid
    valtype::common valtype::creditcard::amex valtype::creditcard::discover
        valtype::creditcard::mastercard valtype::creditcard::visa
        valtype::gs1::ean13 valtype::iban valtype::imei valtype::isbn
        valtype::luhn valtype::luhn5 valtype::usnpi valtype::verhoeff
    tcl::chan::cat tcl::chan::facade tcl::chan::fifo tcl::chan::fifo2
        tcl::chan::halfpipe tcl::chan::memchan tcl::chan::null
        tcl::chan::nullzero tcl::chan::random tcl::chan::std tcl::chan::string
        tcl::chan::textwindow tcl::chan::variable tcl::chan::zero
        tcl::randomseed
    tcl::chan::core tcl::chan::events tcl::transform::core
    tcl::transform::adler32 tcl::transform::base64 tcl::transform::counter
        tcl::transform::crc32 tcl::transform::hex tcl::transform::identity
        tcl::transform::limitsize tcl::transform::observe tcl::transform::otp
        tcl::transform::rot tcl::transform::spacer tcl::transform::zlib
    websocket
    {wip 1} {wip 2}
    huddle huddle::json yaml
    zipfile::decode zipfile::encode zipfile::mkzip
}

# Packages from tklib.
#
# Left out on purpose:
#   canvas::pdf      Needs pdf4tcl, which is not in the installer.
set tklib_packages {
    autoscroll
    canvas::drag canvas::edit::circle canvas::edit::points
        canvas::edit::polyline canvas::edit::quadrilateral
        canvas::edit::rectangle canvas::gradient canvas::highlight canvas::mvg
        canvas::snap canvas::sqmap canvas::tag canvas::track::lines
        canvas::zoom
    chatwidget
    bindDown controlwidget led meter radioMatrix rdial tachometer voltmeter
    crosshair
    ctext
    cursor
    datefield
    diagram diagram::application diagram::attribute diagram::basic
        diagram::core diagram::direction diagram::element diagram::navigation
        diagram::point
    getstring
    history
    {ico 0} {ico 1}
    ipentry
    khim
    map::area::display map::area::file map::area::map-display
        map::area::store::fs map::area::store::memory map::area::table-display
        map::box::display map::box::entry map::box::file map::box::map-display
        map::box::store::fs map::box::store::memory map::box::table-display
        map::display map::mark map::point::file map::point::map-display
        map::point::store::fs map::point::store::memory
        map::point::table-display map::provider::osm map::track::display
        map::track::entry map::track::file map::track::map-display
        map::track::store::fs map::track::store::memory
        map::track::table-display
    Mentry mentry mentry::common Mentry_tile mentry_tile
    menubar menubar::debug menubar::node menubar::tree
    notifywindow
    ntext
    persistentSelection
    plotanim Plotchart xyplot
    Scrollutil scrollutil scrollutil::common Scrollutil_tile scrollutil_tile
    shtmlview::doctools shtmlview::mkdoc shtmlview::shtmlview
    style style::as style::lobster
    swaplist
    Tablelist tablelist tablelist::common Tablelist_tile tablelist_tile
    dgw::txmixins
    tkpiechart
    tipstack tooltip
    dgw::tvmixins
    Wcb wcb
    widget widget::arrowbutton widget::calendar widget::dateentry
        widget::dialog widget::menuentry widget::panelframe widget::ruler
        widget::screenruler widget::scrolledtext widget::scrolledwindow
        widget::statusbar widget::superframe widget::toolbar
    widget::listentry widget::listsimple
    widgetPlus
    widget::validator
}

# Packages which use Tk without loading it themselves.
set needs_tk {diagram diagram::core}

# Packages which cannot load because of a bug in the library itself.  They are
# reported, but do not fail the test.  Remove an entry when its bug is fixed.
set known_failures {
    ftpd             "uses tcl_platform without :: in a namespace (Tcl 9)"
    shtmlview::mkdoc "requires mkdoc::mkdoc, but tcllib calls it mkdoc"
    tkpiechart       "provides both version 6.6 and 6.6.1"
}

# Find all installed packages once, to avoid a search for every package.
catch {package require no-such-package}
set index {}
foreach name [package names] {
    foreach version [package versions $name] {
        set script [package ifneeded $name $version]
        append index [list package ifneeded $name $version $script] \n
    }
}

# Load a package in an interpreter of its own, so that the result does not
# depend on the packages loaded before it.
proc load_package {name args} {
    set ip [interp create]
    try {
        foreach var {auto_path argv0 argv argc} {
            $ip eval [list set ::$var [set ::$var]]
        }
        $ip eval $::index
        if {$name in $::needs_tk} {
            $ip eval {package require Tk}
        }
        return [$ip eval [list package require $name {*}$args]]
    } finally {
        catch {interp delete $ip}
    }
}

set passed 0
set known 0
set failures {}

foreach pkg [concat $packages $tcllib_packages $tklib_packages] {
    set name [lindex $pkg 0]
    if {![catch {load_package {*}$pkg} ver]} {
        puts "PASS: package require $pkg -> $ver"
        incr passed
        if {[dict exists $known_failures $name]} {
            puts "NOTE: $name now loads.  Remove it from known_failures."
        }
    } elseif {[dict exists $known_failures $name]
              && [package versions $name] ne ""} {
        puts "KNOWN: package require $pkg -> $ver"
        puts "       [dict get $known_failures $name]"
        incr known
    } else {
        puts "FAIL: package require $pkg -> $ver"
        lappend failures $pkg
        set failed 1
    }
}

puts "$passed passed, [llength $failures] failed, $known known failures"
if {$failed} {
    puts "Failed packages: $failures"
}
puts "Exit status = $failed"
exit $failed
