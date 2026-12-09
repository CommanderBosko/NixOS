{ config, ... }:

let
  # Directory the node exporter's textfile collector reads (*.prom only).
  textDir = "/var/lib/prometheus-node-exporter-text";
  rev = if config.system.configurationRevision == null then "unknown" else config.system.configurationRevision;
in
{
  # Host metrics for gaming's Prometheus (hosts/gaming/monitoring.nix). Shared
  # by every desktop so the laptops get scraped too, and by famdash and
  # pi-hole (the Pis, via modules/pi-sd-image.nix).
  services.prometheus.exporters.node = {
    enable = true;
    # `systemd` feeds the SystemdUnitFailed alert. Limited to .service units to
    # keep the series count down (every unit x 5 states otherwise).
    enabledCollectors = [ "systemd" ];
    extraFlags = [
      "--collector.systemd.unit-include=.+[.]service"
      "--collector.textfile.directory=${textDir}"
    ];
  };

  # nixos_generation_info{rev,generation} 1 — which flake revision and which
  # NixOS generation this host is running, so drift shows up in Prometheus
  # instead of needing an ssh. Written at every activation (switch, test and
  # boot), so a reboot into any generation, an older one included, republishes
  # the right values. The revision comes from system.configurationRevision (set
  # in flake.nix: the commit, "<commit>-dirty" for a dirty tree, "unknown" when
  # there is no git info). The generation is the system-N-link profile entry
  # that points at the toplevel being activated, so it follows what is actually
  # running rather than whatever the profile's newest generation is; 0 means no
  # generation link (e.g. nixos-rebuild test of a never-switched build). The
  # host label comes from the Prometheus scrape config, not from here.
  system.activationScripts.nixosGenerationMetric.text = ''
    install -d -m 0755 ${textDir}
    sys=$(readlink -f "$systemConfig")
    gen=0
    for link in /nix/var/nix/profiles/system-*-link; do
      n=''${link##*/system-}
      n=''${n%-link}
      case $n in "" | *[!0-9]*) continue ;; esac
      if [ "$(readlink -f "$link")" = "$sys" ] && [ "$n" -gt "$gen" ]; then
        gen=$n
      fi
    done
    tmp=$(mktemp ${textDir}/.nixos_generation.XXXXXX)
    cat > "$tmp" <<EOF
    # HELP nixos_generation_info Flake revision and NixOS generation this host is running.
    # TYPE nixos_generation_info gauge
    nixos_generation_info{rev="${rev}",generation="$gen"} 1
    EOF
    chmod 0644 "$tmp"
    mv -f "$tmp" ${textDir}/nixos_generation.prom
  '';

  # Reachable over Tailscale only, never the LAN or the internet. The exporter
  # itself listens on all interfaces; the per-interface firewall rule is the gate.
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 9100 ];
}
