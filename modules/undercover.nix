# undercover — a one-key muted "look" you can flip on and off, so your screen
# doesn't advertise what it is at a glance (no custom wallpaper, no dark rice,
# no privacy/home-server glyphs in the status bar).
#
# OFF by default (no mods/undercover marker): `mod on undercover`.
#
# It's a disguise, not a different desktop — bare dwm can't mimic a Windows
# shell. `undercover on`/`off`, or menu → Look, or the toggle shows its state.
{ pkgs, ... }:
{
  my.packages = [ pkgs.undercover ];

  # The plain wallpaper undercover switches to (real image, so the compositor
  # shows it; a flat colour on the X root does not survive picom).
  environment.etc."undercover/wallpaper.png".source = "${pkgs.undercover-wallpaper}/wallpaper.png";

  my.menu."System/Look" = [
    { label = "Undercover (plain, boring look)";
      state = "undercover is-on";
      run = "undercover on";
      off = "undercover off"; }
  ];
}
