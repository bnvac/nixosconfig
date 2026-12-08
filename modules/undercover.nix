# undercover — make the screen look like an ordinary office PC at a glance:
# bright wallpaper, light theme (rice "office"), and a normal taskbar along
# the bottom (start button, pinned apps, open windows, tray, clock) instead of
# dwm's top bar. Appearance only.
#
# OFF by default (no mods/undercover marker): `mod on undercover`.
# `undercover` toggles it; also menu → System → Look.
#
# The taskbar is tint2. dwm leaves windows of class Tint2 unmanaged (see the
# isbackground patch in pkgs/default.nix), so it sits at the bottom instead of
# being tiled; undercover widens dwm's top/bottom outer gap so windows stop
# above it. Its start button opens jgmenu: every app, with icons, type to search.
{ pkgs, ... }:
let
  etc = "/etc/undercover";
  font = "Sans";
  # A neutral start-button icon (blue tile, white app grid). Deliberately not
  # any vendor's logo.
  startIcon = pkgs.runCommand "undercover-start-icon" { nativeBuildInputs = [ pkgs.imagemagick ]; } ''
    mkdir -p "$out"
    magick -size 64x64 xc:none -fill '#0067c0' -draw 'roundrectangle 4,4 59,59 10,10' \
      -fill white -draw 'circle 20,20 24,20' -draw 'circle 32,20 36,20' -draw 'circle 44,20 48,20' \
                  -draw 'circle 20,32 24,32' -draw 'circle 32,32 36,32' -draw 'circle 44,32 48,32' \
                  -draw 'circle 20,44 24,44' -draw 'circle 32,44 36,44' -draw 'circle 44,44 48,44' \
      "$out/start.png"
  '';
  icon = name: "${pkgs.papirus-icon-theme}/share/icons/Papirus/48x48/apps/${name}.svg";
  desktop = name: exec: icon: pkgs.writeText "${name}.desktop" ''
    [Desktop Entry]
    Type=Application
    Name=${name}
    Exec=${exec}
    Icon=${icon}
  '';
in
{
  my.packages = [ pkgs.undercover ];

  # The plain wallpaper undercover switches to (real image, so the compositor
  # shows it; a flat colour on the X root does not survive picom).
  environment.etc."undercover/wallpaper.png".source = "${pkgs.undercover-wallpaper}/wallpaper.png";

  # Pinned to the taskbar: start, browser, files, terminal.
  environment.etc."undercover/start.desktop".source =
    desktop "Start" "${pkgs.jgmenu}/bin/jgmenu --config-file=${etc}/jgmenurc" "${startIcon}/start.png";
  # (Icons by absolute path: tint2 doesn't resolve theme names reliably.)
  environment.etc."undercover/browser.desktop".source = desktop "Web browser" "brave" (icon "brave-browser");
  environment.etc."undercover/files.desktop".source = desktop "File Explorer" "thunar" (icon "org.xfce.thunar");
  environment.etc."undercover/terminal.desktop".source = desktop "Terminal" "st" (icon "utilities-terminal");

  # The start menu: anchored bottom-left above the taskbar, light, all apps.
  environment.etc."undercover/jgmenurc".text = ''
    csv_cmd = apps
    position_mode = fixed
    menu_halign = left
    menu_valign = bottom
    menu_margin_x = 4
    menu_margin_y = 46
    menu_width = 340
    menu_padding_top = 8
    menu_padding_bottom = 8
    menu_radius = 8
    menu_border = 1
    item_height = 34
    item_padding_x = 10
    item_radius = 4
    icon_size = 22
    icon_theme = Papirus
    font = ${font} 10
    color_menu_bg = #f9f9f9 100
    color_menu_border = #d0d0d0 100
    color_norm_bg = #f9f9f9 0
    color_norm_fg = #1f1f1f 100
    color_sel_bg = #e5f1fb 100
    color_sel_fg = #1f1f1f 100
    color_sep_fg = #d0d0d0 100
    color_title_fg = #5c5c5c 100
  '';

  # The taskbar itself.
  environment.etc."undercover/tint2rc".text = ''
    # 1: the bar
    rounded = 0
    border_width = 1
    border_sides = T
    background_color = #f3f3f3 96
    border_color = #d6d6d6 100
    # 2: a window button
    rounded = 4
    border_width = 0
    background_color = #ffffff 0
    border_color = #ffffff 0
    background_color_hover = #e5e5e5 100
    border_color_hover = #e5e5e5 0
    background_color_pressed = #d6d6d6 100
    border_color_pressed = #d6d6d6 0
    # 3: the window you're in (blue line under it)
    rounded = 4
    border_width = 2
    border_sides = B
    background_color = #ffffff 100
    border_color = #0067c0 100
    background_color_hover = #f0f0f0 100
    border_color_hover = #0067c0 100

    panel_items = LTSC
    panel_size = 100% 40
    panel_margin = 0 0
    panel_padding = 4 0 4
    panel_background_id = 1
    panel_position = bottom center horizontal
    panel_layer = bottom
    panel_monitor = all
    panel_shrink = 0
    wm_menu = 0
    panel_dock = 0
    strut_policy = follows_size
    autohide = 0
    disable_transparency = 0
    mouse_effects = 1

    launcher_padding = 4 4 6
    launcher_background_id = 0
    launcher_icon_size = 26
    launcher_icon_theme = Papirus
    launcher_icon_theme_override = 1
    launcher_tooltip = 1
    launcher_item_app = ${etc}/start.desktop
    launcher_item_app = ${etc}/browser.desktop
    launcher_item_app = ${etc}/files.desktop
    launcher_item_app = ${etc}/terminal.desktop

    taskbar_mode = single_desktop
    taskbar_padding = 4 0 4
    taskbar_background_id = 0
    taskbar_name = 0
    taskbar_hide_inactive_tasks = 0
    taskbar_distribute_size = 0

    task_text = 1
    task_icon = 1
    task_centered = 0
    task_tooltip = 1
    task_maximum_size = 210 34
    task_padding = 8 4 8
    task_font = ${font} 9
    task_font_color = #1f1f1f 100
    task_active_font_color = #1f1f1f 100
    task_background_id = 2
    task_active_background_id = 3
    task_urgent_background_id = 2
    task_iconified_background_id = 2
    mouse_left = toggle_iconify
    mouse_middle = close
    mouse_right = none

    systray_padding = 6 4 6
    systray_background_id = 0
    systray_icon_size = 18
    systray_sort = ascending

    time1_format = %-I:%M %p
    time1_font = ${font} 9
    time2_format = %-m/%-d/%Y
    time2_font = ${font} 9
    clock_font_color = #1f1f1f 100
    clock_padding = 10 0
    clock_background_id = 0
    clock_tooltip = %A, %B %-d, %Y

    tooltip_show_timeout = 0.5
    tooltip_hide_timeout = 0.1
    tooltip_padding = 6 4
    tooltip_background_id = 1
    tooltip_font_color = #1f1f1f 100
    tooltip_font = ${font} 9
  '';

  my.menu."System/Look" = [
    { label = "Undercover (plain, ordinary look)";
      state = "undercover is-on";
      run = "undercover on";
      off = "undercover off"; }
  ];
}
