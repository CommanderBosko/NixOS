{ lib, ... }:

{
  security = {
    apparmor = {
      enable = true;
      # false: processes without an AppArmor profile are not killed — most
      # desktop applications on NixOS lack profiles, so killing them would
      # disrupt normal desktop use. MAC enforcement still applies to profiled
      # applications (e.g. dbus, cups).
      killUnconfinedConfinables = false;
    };

    # Required for AppArmor profile loading at boot.
    auditd.enable = true;

    # Require wheel group membership at the PAM level for sudo
    pam.services.sudo.requireWheel = true;

    # Show a "*" for each character typed at the sudo password prompt so the
    # length of what you've entered is visible. (The CVE-2019-18634 pwfeedback
    # stack overflow was fixed in sudo 1.8.31; current sudo is unaffected.)
    sudo.extraConfig = "Defaults pwfeedback";
  };

  # audit-4.1.2-unstable rejects blank lines in audit.rules, but nixpkgs
  # hard-codes a blank line before -e 1 in the generated file. Disabling
  # the rules-loader service avoids the parse error; auditd still runs for
  # AppArmor logging.
  systemd.services.audit-rules-nixos.enable = lib.mkForce false;

  # nixpkgs bug workaround (apparmor-parser-5.0.0, found 2026-07-17): the
  # apparmor-utils "aa-remove-unknown" script (apparmor.service's
  # ExecReload) hardcodes a path to apparmor-parser's
  # lib/apparmor/rc.apparmor.functions, which this build of apparmor-parser
  # doesn't actually ship — every activation that needs to reload apparmor
  # policies (any rebuild that changes anything in the profile closure) was
  # failing outright with "Failed to reload apparmor.service", blocking
  # `nh os boot`'s test-activation entirely. AppArmor's actual policy
  # enforcement is unaffected (confirmed: the boot-time initial load
  # succeeds fine, only the incremental reload path is broken). Disabling
  # reloadIfChanged makes activation use a full restart (stop+start, i.e.
  # aa-teardown twice) instead of the broken ExecReload when the policy set
  # changes — same net effect, just via the working code path.
  systemd.services.apparmor.reloadIfChanged = lib.mkForce false;

  # NixOS 26.11 flipped networking.firewall.checkReversePath from strict to
  # "loose" (to match systemd); we keep strict. A flow that deliberately
  # leaves by the LAN while a VPN owns the default route has replies the strict
  # check would drop, so each one carries an explicit exemption: the connmark
  # rules in modules/proton-vpn.nix (Proton WireGuard, Tailscale) and the
  # PREROUTING ACCEPT in hosts/gaming/vesktop-direct.nix. A new policy-routed
  # bypass needs one too. Those were built and tested under the loose default;
  # strict is restored together with them.
  # A plain value, not mkDefault: services.tailscale sets "loose" for
  # useRoutingFeatures = client/both, and a plain "strict" turns that into an
  # evaluation error instead of a silent loosening.
  networking.firewall.checkReversePath = "strict";

  # Prevent replacing the running kernel (disables kexec)
  security.protectKernelImage = true;

  # Enforce full ASLR
  boot.kernel.sysctl."kernel.randomize_va_space" = 2;

  # Hide kernel pointers from /proc/kallsyms, /proc/modules etc. for everyone,
  # root included (kernel and systemd already set 1, which still shows root the
  # addresses). Only root-run profilers/tracers lose kernel symbol resolution.
  boot.kernel.sysctl."kernel.kptr_restrict" = 2;

  boot.kernelParams = [
    # Enable audit logging in the kernel
    "audit=1"
    # Keep each kernel object type in its own slab cache instead of merging
    # similar-sized ones, so a heap bug in one type can't corrupt another.
    # Costs a few dozen MB of RAM.
    "slab_nomerge"
  ];

  # Enable AppArmor mediation for D-Bus
  services.dbus.apparmor = "enabled";

  # Explicitly select dbus-broker as the D-Bus implementation. Without this,
  # nix-flatpak's unpinned nixpkgs input (which still defaults to "dbus") wins
  # in module merging and silently keeps the old dbus-daemon on all desktop hosts.
  services.dbus.implementation = "broker";
}
