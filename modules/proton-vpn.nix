{ pkgs, ... }:

let
  # Keeps tailscaled's own packets (its relay, control-plane and direct-UDP
  # traffic, which it tags with fwmark 0x80000) off the VPN kill switch.
  # Rule 5210 sends those packets to the main table, where Proton's kill switch
  # puts a metric-98 default route on a dummy interface (pvpnksintrf0) that
  # beats the real LAN default (metric 600), so they were silently blackholed:
  # "UDP is blocked", no relay, no tailnet (seen 2026-12-18). This mirrors the
  # main table's defaults, minus VPN, kill-switch and tunnel devices, into a
  # private table and adds a rule ahead of 5210 that consults it. Tailnet
  # traffic itself still goes through tailscale0 (rule 5270, table 52), and
  # everything else still goes through the VPN; only Tailscale's encrypted
  # transport bypasses it, the same trade-off Tailscale documents for
  # Mullvad. If no real default exists the lookup falls through to 5210.
  tailscaleUnderlay = pkgs.writeShellScript "tailscale-underlay-route" ''
    set -u
    set -f
    export PATH=${
      pkgs.lib.makeBinPath [
        pkgs.iproute2
        pkgs.gnugrep
      ]
    }
    mark=0x80000/0xff0000
    table=5290
    pref=5205
    for fam in -4 -6; do
      ip $fam rule show | grep -q "^$pref:" ||
        ip $fam rule add pref $pref fwmark $mark lookup $table || true
      ip $fam route flush table $table 2>/dev/null || true
      ip $fam route show default table main | while read -r line; do
        case " $line " in
          *" dev pvpn"* | *" dev proton"* | *" dev tailscale"* | *" dev wg"* | *" dev tun"* | *" dev ipv6leak"*) continue ;;
        esac
        ip $fam route replace $line table $table || true
      done
    done
  '';

  waitForTray = pkgs.writeShellScript "protonvpn-app-wait-tray" ''
    # Gives up after ~30 s and launches anyway (window shows, as before).
    for _ in $(${pkgs.coreutils}/bin/seq 150); do
      ${pkgs.systemd}/bin/busctl --user status org.kde.StatusNotifierWatcher >/dev/null 2>&1 && break
      ${pkgs.coreutils}/bin/sleep 0.2
    done
    exec ${pkgs.proton-vpn}/bin/protonvpn-app --start-minimized
  '';
in
{
  # Proton VPN GUI client for all desktop hosts. It drives NetworkManager;
  # first-time sign-in is manual per host inside the app (no declarative
  # credentials). It is a full-tunnel VPN, so it can interact with Tailscale
  # routes and with the pi-hole nameserver set in modules/desktop-networking.nix
  # (`networkmanager.dns = "none"`) — test both after connecting. Tailscale's
  # own transport is exempted from the tunnel by tailscaleUnderlay below.
  environment.systemPackages = [ pkgs.proton-vpn ];

  # Proton's OpenVPN protocols (and the app's "Smart" fallback) import their
  # config through NetworkManager's OpenVPN VPN plugin. Without it every
  # connect fails at once with "Support for given configuration is not
  # implemented" (seen 2026-12-18 with the protocol set to OpenVPN TCP).
  # WireGuard is built into NetworkManager and needs no plugin.
  networking.networkmanager.plugins = [ pkgs.networkmanager-openvpn ];

  # Re-sync the Tailscale underlay table on every NetworkManager event (link
  # up/down, DHCP change, VPN up/down), see tailscaleUnderlay above.
  networking.networkmanager.dispatcherScripts = [
    {
      source = tailscaleUnderlay;
      type = "basic";
    }
  ];

  # Upstream race in proton-vpn-api-core 5.2.5: for WireGuard it starts the
  # local agent only from NM's state-changed signal, attached after activation
  # is requested. WireGuard can reach ACTIVATED first, the signal is missed, and
  # the app sits at "Connecting" with a working tunnel (seen 2026-10-24). The
  # patch also starts the agent if the connection is already activated. Drop it
  # once a release fixes this (the patch fails to apply, loudly, on a bump).
  nixpkgs.overlays = [
    (final: prev: {
      pythonPackagesExtensions = prev.pythonPackagesExtensions ++ [
        (pyFinal: pyPrev: {
          proton-vpn-api-core = pyPrev.proton-vpn-api-core.overridePythonAttrs (old: {
            patches = (old.patches or [ ]) ++ [ ./proton-vpn-activation-race.patch ];
          });
        })
      ];
    })
  ];

  # Autostart at login, minimized to the tray, for every user on the host.
  # The app checks for org.kde.StatusNotifierWatcher once at startup and shows
  # its window if the tray isn't there yet; DMS registers it ~2 s after login,
  # so the wrapper waits for it first. Connecting to the fastest server on
  # launch is a per-user setting inside the app (Settings > General >
  # "Auto connect" = `Fastest`); Nix can't set it.
  environment.etc."xdg/autostart/protonvpn-app.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Proton VPN
    Exec=${waitForTray}
    Icon=proton-vpn-logo
    Terminal=false
  '';
}
