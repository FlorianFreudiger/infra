{ inputs, self, ... }:
{
  flake.nixosConfigurations.orange = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    modules = [
      # Import specific nixos profile
      self.nixosModules.server

      # Import extra modules
      self.nixosModules.intrusion-detection
      self.nixosModules.intrusion-prevention

      # Host specific configuration
      (
        { ... }:
        {
          system.stateVersion = "26.11";
          networking.hostName = "orange";

          infra.hostFacts.rootDrive = {
            isSSD = true;
            supportsTrim = true;
          };

          # Add Home Manager configuration for user
          home-manager.users.turtle = {
            home.stateVersion = "26.11";

            imports = [
              # Import specific home-manager profile
              self.homeModules.server
            ];

            home.username = "turtle";
            home.homeDirectory = "/home/turtle";
          };

          # Kopia credentials
          age.secrets.kopia-password-orange = {
            rekeyFile = self + "/secrets/master/kopia-password-orange.age";
          };

          # bootstrap sets no boot loader, and NixOS falls back to GRUB.
          # systemd-boot also registers the "Linux Boot Manager" firmware entry.
          boot.loader.systemd-boot.enable = true;
          boot.loader.efi.canTouchEfiVariables = true;
        }
      )

      # Include the results of the hardware scan.
      ./hardware-configuration.nix

      # Host specific additions to the generated hardware-configuration
      (
        { ... }:
        {
          # Additional mount options for the generated btrfs subvolumes
          fileSystems."/".options = [
            "compress=zstd"
            "noatime"
          ];
          fileSystems."/home".options = [
            "compress=zstd"
            "noatime"
          ];
          fileSystems."/nix".options = [
            "compress=zstd"
            "noatime"
          ];
        }
      )
    ];
  };
}
