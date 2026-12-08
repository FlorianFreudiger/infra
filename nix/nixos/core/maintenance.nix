{ ... }:
{
  flake.nixosModules.maintenance =
    {
      config,
      lib,
      options,
      ...
    }:
    {
      # Automatic updates
      system.autoUpgrade = {
        enable = true;
        # Keep /etc/nixos flake ref. Using path:/... fails when /etc/nixos is a symlink.
        flake = "/etc/nixos#${config.networking.hostName}";
        flags = [
          "--update-input"
          "nixpkgs"
          "--update-input"
          "nixpkgs-unstable"
          "--update-input"
          "nixpkgs-unstable-small"
        ]
        ++ lib.optionals (options ? home-manager) [
          "--update-input"
          "home-manager"
          "--update-input"
          "zen-browser"
        ];
        dates = "03:00";
        randomizedDelaySec = "15min";
        allowReboot = false;

        # Run nix-gc after successful upgrade
        # Aborted upgrades keep the built outputs for the next upgrade attempt
        runGarbageCollection = true;
      };

      # Garbage collection of old generations and store paths
      nix.gc = {
        # Do not schedule by itself if successful auto-upgrades trigger it
        automatic = !(config.system.autoUpgrade.enable && config.system.autoUpgrade.runGarbageCollection);
        dates = "daily";

        options = "--delete-older-than 30d";
      };
      nix.buildLogRetention = "30d";

      systemd.services.nixos-upgrade.serviceConfig = {
        # Lower priorities
        # Note this does not affect builds as they run in nix-daemon
        Nice = 19;
        IOSchedulingClass = "idle";
        IOWeight = 20; # default is 100, lower is less priority
      };
    };
}
