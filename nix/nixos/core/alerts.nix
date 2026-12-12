{ self, ... }:
{
  flake.nixosModules.alerts =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      host = config.networking.hostName;
      webhooks = self + "/secrets/master/discord-webhooks-${host}.age";
      enabled = builtins.pathExists webhooks;

      # notify [-s critical|error|warning|notice|info] [-c category] [-q] channel [message]
      # Piped input becomes a code block, -q sends silently
      notify = pkgs.writeShellApplication {
        name = "notify";
        runtimeInputs = [
          pkgs.curl
          pkgs.gnused
          pkgs.jq
        ];
        text = ''
          severity=info category="" flags=0
          while getopts "s:c:q" opt; do
            case $opt in
              s) severity=$OPTARG ;;
              c) category=$OPTARG ;;
              q) flags=4096 ;; # Discord's SUPPRESS_NOTIFICATIONS
              *) exit 2 ;;
            esac
          done
          shift $((OPTIND - 1))
          message=''${2:-}

          case $severity in
            critical) icon=🚨 color=$((0x992D22)) ;;
            error) icon=🔴 color=$((0xE74C3C)) ;;
            warning) icon=🟠 color=$((0xE67E22)) ;;
            notice) icon=🔵 color=$((0x3498DB)) ;;
            info) icon=⚪ color=$((0x95A5A6)) ;;
            *)
              echo "notify: unknown severity '$severity'" >&2
              exit 2
              ;;
          esac

          # Keep the end of long input, where the latest lines are
          code=""
          [ -t 0 ] || code=$(cat)
          if [ "''${#code}" -gt 3500 ]; then code="…''${code: -3499}"; fi

          url=$(sed -n "s/^$1=//p" ${config.age.secrets.discord-webhooks.path})
          jq --null-input \
            --arg username ${host} \
            --arg title "$icon ''${category:+$category · }''${severity^}" \
            --arg message "''${message:0:500}" \
            --arg code "$code" \
            --argjson color "$color" \
            --argjson flags "$flags" \
            '{
              username: $username,
              flags: $flags,
              embeds: [{
                title: $title,
                color: $color,
                description: ([$message, if $code != "" then "```\n\($code)\n```" else empty end] | map(select(. != "")) | join("\n"))
              }]
            }' |
            curl -fsS --retry 5 --retry-all-errors --json @- "$url"
        '';
      };
    in
    lib.mkIf (lib.warnIfNot enabled "No Discord webhooks for ${host}, alerts are off" enabled) {
      age.secrets.discord-webhooks.rekeyFile = webhooks;
      environment.systemPackages = [ notify ];

      # Report failed maintenance services and backups to #health
      systemd.services =
        lib.genAttrs
          (
            [
              "nixos-upgrade"
              "nix-gc"
            ]
            ++ map (snapshot: "kopia-snapshot-automatic-${snapshot}") (
              lib.attrNames (config.services.kopia.backups.automatic.snapshots or { })
            )
          )
          (_: {
            onFailure = [ "notify-failure@%n.service" ];
          })
        // {
          "notify-failure@" = {
            scriptArgs = "%i";
            script = ''
              journalctl -u "$1" -n 20 -o cat | ${lib.getExe notify} -s error -c "$1" health "Service failed"
            '';
          };
        };
    };
}
