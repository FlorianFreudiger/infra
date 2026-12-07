{ ... }:
{
  flake.nixosModules.performance =
    { lib, config, ... }:
    {
      config =
        let
          memMiB = config.infra.hostFacts.memoryMiB;
          lowMem = builtins.isInt memMiB && memMiB <= 4096; # Consider low memory if 4 GiB or less
        in
        lib.mkMerge [
          {
            # Enable zram, note it is only available in WSL via custom kernel
            zramSwap = {
              enable = true;
              algorithm = "zstd";
            };
          }
          (lib.mkIf lowMem {
            # Increase memory percent for hosts with low memory
            zramSwap.memoryPercent = 200; # max memory that can be stored in zram

            # Limit number of jobs and concurrent tasks for low-memory hosts to avoid OOM
            nix.settings = {
              max-jobs = 1;
              cores = 1;
            };

            # Make Go programs (kopia, docker, tailscale) free memory earlier
            systemd.globalEnvironment.GOMEMLIMIT = lib.mkIf (memMiB > 0) "${toString (memMiB / 4)}MiB"; # 0 means unknown, e.g. on bootstrap images

            # Do not generate costly completions
            programs.fish.generateCompletions = lib.mkDefault false;

            # Disable NixOS manual as it costs ~50 MiB of evaluation memory
            documentation.nixos.enable = lib.mkDefault false;

            # Limit max memory for nixos-upgrade service if used
            systemd.services.nixos-upgrade = lib.mkIf config.system.autoUpgrade.enable {
              serviceConfig = {
                MemoryHigh = "${toString (builtins.floor (memMiB / 2))}M";
                MemoryMax = "${toString (builtins.floor (memMiB * 3 / 4))}M";
              };
            };
          })
          (lib.mkIf lowMem {
            # Run memory-heavy jobs one at a time: while one runs, the others are skipped (not failed)
            systemd.services =
              lib.genAttrs
                (
                  [ "nix-gc" ] # Always defined by NixOS, only its trigger is optional
                  ++ lib.optional config.system.autoUpgrade.enable "nixos-upgrade" # Only defined if enabled
                  ++ lib.concatLists (
                    lib.mapAttrsToList (
                      backup: cfg: lib.mapAttrsToList (snapshot: _: "kopia-snapshot-${backup}-${snapshot}") cfg.snapshots
                    ) (config.services.kopia.backups or { })
                  )
                )
                (_: {
                  unitConfig.ConditionPathExists = "!/run/heavy-job-running";
                  serviceConfig = {
                    RuntimeDirectory = "heavy-job-running";
                    TimeoutStartSec = "4h"; # Stop runaway jobs
                  };
                });
          })
        ];
    };
}
