{ config, pkgs, ... }:

# Vesktop outside the Proton VPN tunnel (gaming only).
#
# Why: Discord's edge answers browser-style API requests from Proton's exit
#      IPs with 403 / code 40333, so no messages load while the VPN is up
#      (checked on two exits, US-VA#190 and US-NY#672; the same requests from
#      the home IP return 200). Everything else stays on the VPN.
# How:  1. `vesktop` is wrapped to start through `novpn-run`, a tiny setuid
#          launcher that only members of `novpn` can execute (setuid, group x). It
#          adds the supplementary group `vpnbypass` to the caller, drops back
#          to the caller's own uid/gid and execs the command.
#       2. Packets from sockets owned by a process carrying `vpnbypass` (owner
#          match with --suppl-groups) get fwmark 0x2000 (mangle OUTPUT), which
#          an `ip rule` sends through the main table — i.e. out the LAN instead
#          of proton0 — and are masqueraded to the LAN address, because the
#          socket already picked proton0's source IP at connect().
#       3. Replies come back on enp4s0 while the reverse route points at
#          proton0, so a strict rpfilter (checkReversePath, pinned in
#          modules/security.nix) drops them; a PREROUTING exemption for
#          connections carrying the mark lets them through without
#          loosening the filter for the whole host. Built and tested while
#          26.11's "loose" default was already in force, so the exemption
#          was not load-bearing then; it is now that strict is back. Its mark
#          bit (0x2000) is also set in Proton's WireGuard fwmark 0xea13b2c,
#          so it happens to cover that flow too; modules/proton-vpn.nix has
#          its own connmark rules and does not rely on the overlap.
#       4. IPv6 from the group is rejected so Chromium falls straight back
#          to IPv4 (Proton's v6 exit is blocked too, and there is no v6
#          route out the LAN while the VPN kill switch is up).
# Why a group and not a cgroup: Electron 43 moves its own process into a
#      fresh app-vesktop-<pid>.scope under app.slice (StartTransientUnit)
#      right after launch, which left app-novpn.slice empty and sent Vesktop
#      back through Proton (2026-10-29). The group is inherited by every
#      child and survives that move. It also drops the boot-time cgroup race
#      (`xt_cgroup: invalid path` took firewall.service down on 2026-10-23),
#      so the rules no longer wait for the user manager.
# Why SUPPLEMENTARY and not primary (`sg novpn`, 2026-10-29 .. 2026-12-01):
#      xdg-desktop-portal must open /proc/<pid>/root of the calling app, and
#      the kernel only allows that when the target's real, effective and saved
#      gids all equal the caller's fsgid — supplementary groups do not count.
#      A Vesktop with primary gid novpn therefore got AccessDenied on every
#      ScreenCast.CreateSession: "Share your screen" silently did nothing.
# DANGER: `vpnbypass` must never be a login group (no members, not in any
#      user's extraGroups): with --suppl-groups the rules would then match
#      every process of that user and route the whole session around the VPN.
#      `novpn` is only the launch gate and is harmless to hold permanently.
# Limits: new connections only — restart Vesktop after a rebuild. Discord
#         sees the home IP. Anything Vesktop spawns (a browser opened from a
#         link, if none is running) inherits the group and bypasses too. Only
#         bosko is a `novpn` member; other users get a plain, tunnelled
#         Vesktop.
let
  # Launch gate: only members may run novpn-run. Not matched by any rule.
  group = "novpn";
  # The tag the firewall matches. Pinned so the setuid launcher can bake it in;
  # nobody is a permanent member (see DANGER above).
  tag = "vpnbypass";
  tagGid = 5280;
  mark = "0x2000/0x2000";
  # After Tailscale's 5210–5270 rules so tailnet routes still win.
  rulePref = "5280";
  ip = "${pkgs.iproute2}/bin/ip";
  ipt = "${config.networking.firewall.package}/bin/iptables";
  ip6t = "${config.networking.firewall.package}/bin/ip6tables";

  # setuid-root helper, wrapped by security.wrappers below. Adds `tag` to the
  # caller's supplementary groups, drops every privilege again, then execs the
  # command — so the caller keeps its own primary gid (see "Why SUPPLEMENTARY").
  novpnRun = pkgs.pkgsStatic.writeCBin "novpn-run" ''
    #define _GNU_SOURCE
    #include <grp.h>
    #include <stdio.h>
    #include <stdlib.h>
    #include <unistd.h>

    #define TAG_GID ${toString tagGid}

    static void die(const char *what) {
      perror(what);
      _exit(126);
    }

    int main(int argc, char **argv) {
      if (argc < 2) {
        fprintf(stderr, "usage: novpn-run COMMAND [ARGS...]\n");
        return 2;
      }
      uid_t uid = getuid();
      gid_t gid = getgid();

      int n = getgroups(0, NULL);
      if (n < 0) die("getgroups");
      gid_t *groups = calloc((size_t)n + 1, sizeof *groups);
      if (!groups) die("calloc");
      n = getgroups(n, groups);
      if (n < 0) die("getgroups");
      int have = 0;
      for (int i = 0; i < n; i++)
        if (groups[i] == TAG_GID) have = 1;
      if (!have) groups[n++] = TAG_GID;

      if (setgroups((size_t)n, groups) != 0) die("setgroups");
      if (setresgid(gid, gid, gid) != 0) die("setresgid");
      if (setresuid(uid, uid, uid) != 0) die("setresuid");
      /* Refuse to exec anything unless root is really gone. */
      if (uid != 0 && (setuid(0) == 0 || geteuid() != uid || getegid() != gid)) {
        fprintf(stderr, "novpn-run: could not drop privileges\n");
        _exit(126);
      }

      execvp(argv[1], argv + 1);
      perror(argv[1]);
      return 127;
    }
  '';

  # Removal tolerates absent rules, so `up` can start by clearing leftovers
  # (a reload, or rules from an older generation) and never stacks duplicates.
  down = pkgs.writeShellScript "vesktop-direct-down" ''
    ${ipt} -t mangle -D OUTPUT -m owner --gid-owner ${toString tagGid} --suppl-groups -j MARK --set-xmark ${mark} 2>/dev/null || true
    ${ipt} -t mangle -D OUTPUT -m mark --mark ${mark} -j CONNMARK --save-mark --nfmask 0x2000 --ctmask 0x2000 2>/dev/null || true
    ${ipt} -t mangle -D PREROUTING -m connmark --mark ${mark} -j ACCEPT 2>/dev/null || true
    ${ipt} -t nat -D POSTROUTING -m mark --mark ${mark} ! -o lo -j MASQUERADE 2>/dev/null || true
    ${ip} rule del fwmark ${mark} lookup main pref ${rulePref} 2>/dev/null || true
    ${ip6t} -t filter -D OUTPUT -m owner --gid-owner ${toString tagGid} --suppl-groups ! -o lo -j REJECT --reject-with icmp6-adm-prohibited 2>/dev/null || true
  '';

  up = pkgs.writeShellScript "vesktop-direct-up" ''
    set -eu
    ${down}

    # IPv4: mark the group's packets, remember it on the connection.
    ${ipt} -t mangle -A OUTPUT -m owner --gid-owner ${toString tagGid} --suppl-groups -j MARK --set-xmark ${mark}
    ${ipt} -t mangle -A OUTPUT -m mark --mark ${mark} -j CONNMARK --save-mark --nfmask 0x2000 --ctmask 0x2000
    # Replies skip the strict rpfilter (must sit above the nixos-fw-rpfilter jump).
    ${ipt} -t mangle -I PREROUTING 1 -m connmark --mark ${mark} -j ACCEPT
    ${ipt} -t nat -A POSTROUTING -m mark --mark ${mark} ! -o lo -j MASQUERADE
    ${ip} rule add fwmark ${mark} lookup main pref ${rulePref}

    # IPv6: refuse so the app retries over IPv4.
    ${ip6t} -t filter -I OUTPUT 1 -m owner --gid-owner ${toString tagGid} --suppl-groups ! -o lo -j REJECT --reject-with icmp6-adm-prohibited
  '';
in
{
  users.groups.${group} = { };
  users.groups.${tag}.gid = tagGid;
  users.users.bosko.extraGroups = [ group ];

  # Setuid root:${group}, group-execute only: gate-group members only.
  security.wrappers.novpn-run = {
    source = "${novpnRun}/bin/novpn-run";
    owner = "root";
    inherit group;
    setuid = true;
    permissions = "u+rx,g+x";
  };

  nixpkgs.overlays = [
    (final: prev: {
      vesktop =
        let
          launcher = prev.writeShellScript "vesktop-direct" ''
            # Probe first: novpn-run fails for non-members (no x bit) and when
            # setuid is ignored (no_new_privs, nosuid). Then run Vesktop as-is
            # rather than not at all.
            if /run/wrappers/bin/novpn-run ${prev.coreutils}/bin/true 2>/dev/null; then
              exec /run/wrappers/bin/novpn-run ${prev.vesktop}/bin/vesktop "$@"
            fi
            exec ${prev.vesktop}/bin/vesktop "$@"
          '';
        in
        prev.symlinkJoin {
          name = "vesktop-direct-${prev.vesktop.version}";
          paths = [ prev.vesktop ];
          postBuild = ''
            rm $out/bin/vesktop
            ln -s ${launcher} $out/bin/vesktop
          '';
          meta = prev.vesktop.meta;
        };
    })
  ];

  systemd.services.vesktop-direct = {
    description = "Route group ${tag} outside the Proton VPN tunnel";
    wantedBy = [ "multi-user.target" ];
    after = [ "firewall.service" ];
    # Re-apply when the firewall restarts or reloads, since both can drop or
    # reorder rules.
    partOf = [ "firewall.service" ];
    unitConfig.ReloadPropagatedFrom = "firewall.service";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = up;
      ExecReload = up;
      ExecStop = down;
    };
  };
}
