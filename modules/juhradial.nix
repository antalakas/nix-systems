# JuhRadial MX — Logitech MX Master 3/3S/4 support under niri: the gesture
# button, button remapping, SmartShift/DPI, battery, the radial "Actions Ring"
# at the pointer, and haptics on the MX 4. Upstream is
# github:JuhLabs/juhradial-mx (flake input `juhradial-mx`).
#
# Imported by both graphical hosts, `nixos` and `scribe`. It lives in its own
# file rather than modules/desktop.nix because hosts/nixos does not import
# desktop.nix yet (see the note at the top of that file), and a separate file
# is one import line in each host instead of a hand-mirrored copy.
#
# What the upstream module covers: the package, its udev rules (hidraw +
# evdev access for Logitech devices), /dev/uinput, and the daemon's systemd
# user unit. What it leaves out, filled in below:
#
#   * The radial-menu overlay. Upstream starts it from ~/.config/autostart,
#     which niri never reads, and the packaged `juhradial-mx` launcher kills
#     and respawns the daemon itself, so it cannot sit beside the daemon unit.
#     The overlay gets its own user unit here instead.
#   * ydotoold. On Wayland the daemon types keyboard-shortcut actions by
#     shelling out to `ydotool`, which needs the ydotoold socket.
#   * Group membership. The module creates `input` but adds nobody to it.
#
# Do not also enable Solaar or logiops: all three talk HID++ to the same
# receiver and fight over diverted buttons.
#
# Settings (button map, ring actions, profiles) live in ~/.config/juhradial
# and are edited with `juhradial-settings`; they are not declared here.
#
# Known limit on niri: per-app profiles only see XWayland windows, because
# niri does not publish the focused native window to other programs.

{ config, lib, pkgs, inputs, ... }:

let
  pkg = config.services.juhradial-mx.package;

  # Same interpreter set the upstream launcher wraps the overlay in. The input
  # follows our nixpkgs, so these are the same store paths as the package's.
  python = pkgs.python3.withPackages (ps: with ps; [ pyqt6 pygobject3 pycairo ]);

  # Mirrors the upstream package's postFixup for bin/juhradial-mx: GTK4 and
  # gtk4-layer-shell for the native niri layer-shell menu, Qt plugins for the
  # renderer.
  gtkRuntimeLibs = with pkgs; [
    glib
    gtk4
    libadwaita
    gtk4-layer-shell
    (lib.getLib pango)
    gdk-pixbuf
    graphene
    gobject-introspection
    harfbuzz
  ];
in
{
  imports = [ inputs.juhradial-mx.nixosModules.default ];

  services.juhradial-mx.enable = true;

  # Upstream also wants the daemon at default.target, for sessions that never
  # reach graphical-session.target. niri-session does reach it, and only after
  # niri has imported WAYLAND_DISPLAY and NIRI_SOCKET into the user manager.
  # Starting earlier would give the daemon a session with neither.
  systemd.user.services.juhradialmx-daemon = {
    wantedBy = lib.mkForce [ "graphical-session.target" ];
    environment.YDOTOOL_SOCKET = config.environment.variables.YDOTOOL_SOCKET;
  };

  systemd.user.services.juhradial-overlay = {
    description = "JuhRadial MX radial menu overlay";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" "juhradialmx-daemon.service" ];
    wants = [ "juhradialmx-daemon.service" ];
    environment = {
      LD_LIBRARY_PATH = lib.makeLibraryPath [ pkgs.gtk4-layer-shell ];
      GI_TYPELIB_PATH = lib.makeSearchPath "lib/girepository-1.0" gtkRuntimeLibs;
      QT_PLUGIN_PATH = lib.makeSearchPath "lib/qt-6/plugins"
        [ pkgs.qt6.qtbase pkgs.qt6.qtsvg pkgs.qt6.qtwayland ];
      PYTHONPATH = "${pkg}/share/juhradial";
      YDOTOOL_SOCKET = config.environment.variables.YDOTOOL_SOCKET;
    };
    serviceConfig = {
      ExecStart = "${python}/bin/python3 ${pkg}/share/juhradial/juhradial-overlay.py";
      Restart = "on-failure";
      RestartSec = "3s";
    };
  };

  # System ydotoold on /run/ydotoold/socket, readable by the `ydotool` group.
  programs.ydotool.enable = true;

  # input: hidraw/evdev for the mice (the uaccess rules cover the active seat,
  # this covers reconnects and macro recording). ydotool: the socket above.
  users.users.andreas.extraGroups = [ "input" config.programs.ydotool.group ];
}
