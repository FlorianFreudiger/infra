# Intrusion prevention: detection + automatic response, does not need user intervention
# - CrowdSec: Block ssh brute-force attacks and port scans. Replaces fail2ban

{ self, ... }:
{
  flake.nixosModules.intrusion-prevention =
    { config, lib, ... }:
    {
      # Log refused connections to detect port scans
      networking.firewall.logRefusedConnections = true;

      services.crowdsec = {
        enable = true;
        autoUpdateService = true;

        hub = {
          collections = [
            "crowdsecurity/linux" # SSHD detection + log enrichment
            "crowdsecurity/iptables" # Port scan detection
          ];
        };

        settings = {
          acquisitions = [
            {
              source = "journalctl";
              journalctl_filter = [ "_SYSTEMD_UNIT=sshd.service" ];
              labels.type = "syslog";
            }
            {
              # Kernel logs for refused connections, to detect port scans
              source = "journalctl";
              journalctl_filter = [ "_TRANSPORT=kernel" ];
              labels.type = "syslog";
            }
          ];

          # If enabled, never ban Tailscale addresses
          parsers.s02Enrich = lib.mkIf config.services.tailscale.enable [
            {
              name = "local/tailscale-whitelist";
              whitelist = {
                reason = "Tailscale";
                cidr = [
                  "100.64.0.0/10"
                  "fd7a:115c:a1e0::/48"
                ];
              };
            }
          ];

          profiles = [
            {
              # Only short bans for port scans, as they can be spoofed
              name = "scan_remediation";
              filters = [
                "Alert.Remediation == true && Alert.GetScope() == 'Ip' && Alert.GetScenario() == 'crowdsecurity/iptables-scan-multi_ports'"
              ];
              decisions = [
                {
                  type = "ban";
                  duration = "15m";
                }
              ];
              on_success = "break";
            }

            # Defaults, but with increasingly longer bans: 4h, 8h, 12h, ...
            {
              name = "default_ip_remediation";
              filters = [ "Alert.Remediation == true && Alert.GetScope() == 'Ip'" ];
              decisions = [
                {
                  type = "ban";
                  duration = "4h";
                }
              ];
              duration_expr = "Sprintf('%dh', (GetDecisionsCount(Alert.GetValue()) + 1) * 4)";
              on_success = "break";
            }
            {
              name = "default_range_remediation";
              filters = [ "Alert.Remediation == true && Alert.GetScope() == 'Range'" ];
              decisions = [
                {
                  type = "ban";
                  duration = "4h";
                }
              ];
              duration_expr = "Sprintf('%dh', (GetDecisionsCount(Alert.GetValue()) + 1) * 4)";
              on_success = "break";
            }
          ];

          # Share alerts and get community blocklist
          config.api.server.online_client.credentials_path =
            "/var/lib/crowdsec/data/online_api_credentials.yaml";

          console.enrollKeyFile = config.age.secrets.crowdsec-enroll-key.path;
        };
      };
      age.secrets.crowdsec-enroll-key.rekeyFile = self + "/secrets/master/crowdsec-enroll-key.age";

      services.crowdsec-firewall-bouncer.enable = true;

      ## Firewalls: Add/adjust chains to catch packets before reaching Docker
      # nftables
      networking.nftables.tables = lib.mkIf config.networking.nftables.enable {
        crowdsec.content = lib.mkAfter ''
          chain crowdsec-prerouting {
            type filter hook prerouting priority raw; policy accept;
            ip saddr @crowdsec-blacklists drop
          }
        '';
        crowdsec6.content = lib.mkAfter ''
          chain crowdsec6-prerouting {
            type filter hook prerouting priority raw; policy accept;
            ip6 saddr @crowdsec6-blacklists drop
          }
        '';
      };

      # iptables
      services.crowdsec-firewall-bouncer.settings.iptables_chains =
        lib.mkIf (!config.networking.nftables.enable && config.virtualisation.docker.enable)
          [
            "INPUT"
            "DOCKER-USER"
          ];
      systemd.services.crowdsec-firewall-bouncer =
        lib.mkIf (!config.networking.nftables.enable && config.virtualisation.docker.enable)
          {
            after = [ "docker.service" ]; # Start after docker.service to ensure DOCKER-USER chain exists
            wants = [ "docker.service" ];
          };
      ## --

      # CrowdSec replaces fail2ban
      services.fail2ban.enable = lib.mkForce false;
    };
}
