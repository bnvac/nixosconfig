# appfirewall — OpenSnitch: a per-app firewall for what LEAVES this machine.
# The first time a program tries to connect somewhere, a pop-up asks you to
# allow or deny it (once, for this session, or always). Catches software that
# phones home, and malware calling out, which a normal firewall (which only
# guards what comes IN) never sees.
#
# OFF by default (no mods/appfirewall marker): `mod on appfirewall`. Expect a
# burst of questions in the first hour while it learns your apps; after that
# it's quiet. Unanswered questions are allowed after 30 s, so nothing breaks
# while you're away. Rules live in /var/lib/opensnitch/rules.
{ pkgs, ... }:
{
  services.opensnitch = {
    enable = true;
    settings = {
      DefaultAction = "allow";      # unanswered pop-up: allow (don't break things while you're away)
      DefaultDuration = "until restart";
      InterceptUnknown = true;
      LogLevel = 2;
    };
  };
  my.packages = [ pkgs.opensnitch-ui ];
  # The pop-up window, in your desktop session.
  systemd.user.services.opensnitch-ui = {
    description = "OpenSnitch pop-ups";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.opensnitch-ui}/bin/opensnitch-ui --background";
      Restart = "on-failure";
      RestartSec = 10;
    };
  };
  my.menu."Security" = [
    { label = "App firewall: rules and connections (OpenSnitch)"; run = "opensnitch-ui"; }
  ];
}
