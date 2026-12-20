{
  config,
  lib,
  pkgs,
  ...
}:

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

  # Strict reverse-path filtering vs. traffic routed round the tunnel on
  # purpose. nixos-fw-rpfilter (strict, pinned in security.nix) looks up the
  # route back to each packet's source using the packet's fwmark, and replies
  # arrive unmarked. For a flow that left by the LAN, the unmarked lookup
  # follows the VPN's catch-all route into proton0 rather than the LAN
  # interface the reply came in on, so strict drops it. These rules remember
  # such a flow's mark on its connection as it leaves (POSTROUTING) and put it
  # back on the replies (PREROUTING, inserted above the nixos-fw-rpfilter jump),
  # so the check sees the route the flow really took: wg-quick's CONNMARK trick.
  # Only connections this host opened with that mark carry the connmark, so
  # unmarked, unsolicited or spoofed packets still get the strict check.
  #  - Proton's WireGuard transport. NetworkManager marks it with the app's
  #    fixed fwmark (FWMARK_VALUE = 245447468 = 0xea13b2c in proton-vpn-api-core,
  #    proton/vpn/connection/__init__.py), the same on every host. Without this
  #    the handshake replies are dropped and the tunnel never comes up.
  #  - Tailscale's own transport, the 0x80000 bypass mark that tailscaleUnderlay
  #    routes round the VPN. Without this its DERP, control-plane and direct
  #    replies are dropped while the VPN is up.
  # Proton's OpenVPN protocols need no rule of their own: the server gets a host
  # route out the LAN, so its replies already pass the strict check.
  # IPv4 and IPv6 both (ip46tables): Tailscale reaches DERP and peers over IPv6
  # too, and rule 5205 above is installed for both families.
  # Rules are added in the firewall's start script, which creates the rpfilter
  # jump before it runs extraCommands, so -I ... 1 lands above that jump. They
  # are deleted first on every start and again in the stop commands, so a
  # restart or reload never stacks duplicates.
  bypassFlows = [
    {
      match = "0xea13b2c";
      masks = "";
    }
    {
      match = "0x80000/0xff0000";
      masks = " --nfmask 0xff0000 --ctmask 0xff0000";
    }
  ];
  connmarkRules = lib.concatMap (f: [
    {
      chain = "POSTROUTING";
      place = "-A POSTROUTING";
      spec = "-m mark --mark ${f.match} -j CONNMARK --save-mark${f.masks}";
    }
    {
      chain = "PREROUTING";
      place = "-I PREROUTING 1";
      spec = "-m connmark --mark ${f.match} -j CONNMARK --restore-mark${f.masks}";
    }
  ]) bypassFlows;
  deleteConnmarkRules = lib.concatMapStrings (r: ''
    ip46tables -t mangle -D ${r.chain} ${r.spec} 2>/dev/null || true
  '') connmarkRules;
  # A failed insert must not abort the start script (set -e would leave the
  # firewall half-built), so it only logs: the VPN breaks visibly, not the host.
  addConnmarkRules = lib.concatMapStrings (r: ''
    ip46tables -t mangle ${r.place} ${r.spec} || echo "firewall: could not add connmark rule: ${r.spec}" >&2
  '') connmarkRules;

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
  # wireguard-tools: `wg show` for debugging the tunnel NetworkManager brings up
  # (the app drives WireGuard through NM, so nothing else installs the wg CLI).
  environment.systemPackages = [
    pkgs.proton-vpn
    pkgs.wireguard-tools
  ];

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

  # Keep the strict reverse-path filter working with the tunnel and with
  # Tailscale's bypass, see connmarkRules above.
  networking.firewall.extraCommands = deleteConnmarkRules + addConnmarkRules;
  networking.firewall.extraStopCommands = deleteConnmarkRules;
  assertions = [
    {
      assertion = config.networking.firewall.backend == "iptables";
      message = "modules/proton-vpn.nix: the connmark rules that keep strict reverse-path filtering working with the VPN live in networking.firewall.extraCommands, which only the iptables backend runs.";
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
