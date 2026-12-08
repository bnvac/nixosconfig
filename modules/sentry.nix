# sentry — defensive basics that cost nothing day to day. ON by default.
#
#   - Kernel hardening on top of core.nix's: no swapping in a new kernel at
#     runtime (kexec), no BPF programs from ordinary users, safer /tmp
#     files and pipes, no auto-loaded TTY line disciplines (an old exploit
#     path), and no ICMP redirects / source routing (network tricks that
#     re-route your traffic).
#   - `sentry`: a background watcher that pops up a notification when
#     something changes a file that runs at login (autostart, user services,
#     shell/X startup files, app launchers) or your SSH authorized_keys, and
#     when a password is entered wrong (sudo, login, lock screen).
#   - `lynis`: a full security check-up with a score and concrete advice
#     (menu → Security → Security check-up).
#
# Turn off: `mod off sentry`.
{ pkgs, ... }:
{
  boot.kernel.sysctl = {
    "kernel.kexec_load_disabled" = 1;
    "kernel.unprivileged_bpf_disabled" = 1;
    "fs.protected_fifos" = 2;
    "fs.protected_regular" = 2;
    "dev.tty.ldisc_autoload" = 0;
    "net.ipv4.conf.all.send_redirects" = 0;
    "net.ipv4.conf.default.send_redirects" = 0;
    "net.ipv4.conf.all.secure_redirects" = 0;
    "net.ipv4.conf.default.accept_redirects" = 0;
    "net.ipv6.conf.default.accept_redirects" = 0;
    "net.ipv4.conf.all.accept_source_route" = 0;
    "net.ipv6.conf.all.accept_source_route" = 0;
    "net.ipv4.tcp_syncookies" = 1;
    "net.ipv4.tcp_rfc1337" = 1;
  };

  systemd.user.services.sentry = {
    description = "Watch login/startup files and failed passwords";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.sentry}/bin/sentry run";
      Restart = "on-failure";
      RestartSec = 10;
      Nice = 10;
    };
  };

  my.packages = [ pkgs.sentry pkgs.lynis ];

  my.menu."Security" = [
    { label = "Security check-up (lynis: score + advice)";
      run = "sudo lynis audit system --quick --no-colors | less -R"; mode = "term"; }
    { label = "Sentry: what's being watched"; run = "sentry status"; mode = "term"; }
  ];
}
