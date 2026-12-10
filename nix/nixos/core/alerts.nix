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

      # notify [channel] [message]: posts to Discord webhook
      notify = pkgs.writeShellApplication {
        name = "notify";
        runtimeInputs = [
          pkgs.curl
          pkgs.gnused
        ];
        text = ''
          url=$(sed -n "s/^$1=//p" ${config.age.secrets.discord-webhooks.path})
          message=''${2:-$(cat)}
          curl -fsS --retry 5 --retry-all-errors --form-string username=${host} --form-string "content=''${message:0:2000}" "$url"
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
              {
                echo "### ❌ $1 failed"
                echo '```'
                journalctl -u "$1" -n 10 -o cat | tail -c 1800
                echo '```'
              } | ${lib.getExe notify} health
            '';
          };
        };
    };
}
