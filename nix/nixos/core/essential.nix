{ ... }:
{
  flake.nixosModules.essential =
    { pkgs, ... }:
    {
      nix = {
        settings = {
          # Enable nix-command and flakes
          experimental-features = [
            "nix-command"
            "flakes"
          ];

          # De-duplicate files in store via hardlinks
          auto-optimise-store = true;
        };
      };

      time.timeZone = "Europe/Berlin";
      console.keyMap = "de";
      services.xserver.xkb.layout = "de";
      services.kmscon.useXkbConfig = true; # Only matters if kmscon is used

      # Packages:

      environment.systemPackages = with pkgs; [
        # For general use
        wget
        ncdu
        fastfetch
        jq
        _7zz
        (linkFarm "7zz-as-7z" { "bin/7z" = lib.getExe _7zz; }) # 7z -> 7zz
        unar

        # Administration
        gptfdisk
        kmod
        lsof
        parted
      ];

      programs.nix-ld.enable = true;
      programs.nh.enable = true;
      programs.git = {
        enable = true;
        lfs.enable = true;
      };
      programs.htop = {
        enable = true;
        settings = {
          hide_kernel_threads = true;
          hide_userland_threads = true;
          enable_mouse = true;
          tree_view = true;
          fields = [
            0
            48
            46
            47
            49
            1
          ];
          highlight_base_name = true;
          highlight_changes = true;
          highlight_changes_delay_secs = 1;
        };
      };
      programs.tmux = {
        enable = true;
        clock24 = true;
        historyLimit = 5000; # Up from default 2000
        extraConfig = "set -g mouse on";
      };
    };
}
