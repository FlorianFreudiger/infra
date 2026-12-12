# Intrusion detection: alerts on suspicious behaviour, needs a human to look into them
# Requires alert module
# - Falco watches processes on the host and in containers

{ ... }:
{
  flake.nixosModules.intrusion-detection =
    { pkgs, ... }:
    {
      services.falco = {
        enable = true;

        settings = {
          # Add container metadata to alerts
          append_output = [ { suggested_output = true; } ];

          # Send alerts to Discord #security, through notify from the alerts module
          program_output = {
            enabled = true;
            keep_alive = false;

            program = toString (
              pkgs.writeShellScript "falco-notify" ''
                read -r _ priority output
                case $priority in
                  Emergency | Alert | Critical) severity=critical ;;
                  Error) severity=error ;;
                  Warning) severity=warning ;;
                  Notice) severity=notice ;;
                  *) severity=info ;;
                esac

                # Rule outputs are "<description> | <fields>"
                echo "''${output#* | }" | /run/current-system/sw/bin/notify -s "$severity" -c Falco security "''${output%% | *}" &
              ''
            );
          };
        };

        rules."60-nixos" = [
          # Ignore nixos activation scripts touching sensitive files like /etc/shadow
          {
            macro = "user_known_read_sensitive_files_activities";
            condition = ''(proc.name = perl and proc.pname = activate and proc.cmdline contains "update-users-groups.pl")'';
            override.condition = "replace";
          }
        ];
      };
    };
}
