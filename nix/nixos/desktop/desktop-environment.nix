{ ... }:
{
  flake.nixosModules.desktop-environment =
    { pkgs, ... }:
    {
      services.desktopManager.plasma6.enable = true;
      services.displayManager.sddm = {
        enable = true;
        wayland.enable = true; # Can cause hangs (sddm/sddm#2129)
      };
      programs.xwayland.enable = true;

      ## User defaults
      # Input and locale settings
      i18n.extraLocaleSettings.LC_TIME = "de_DE.UTF-8";
      environment.etc."xdg/kcminputrc".text = ''
        [Libinput][Defaults][Touchpad]
        NaturalScroll=true
      '';
      environment.etc."xdg/kxkbrc".text = ''
        [Layout]
        LayoutList=de
        Use=true
      '';

      # Other
      environment.etc."xdg/PlasmaUserFeedback".text = ''
        [Global]
        FeedbackLevel=0
      '';

      # Add RealtimeKit to allow PipeWire to acquire realtime scheduling priority
      security.rtkit.enable = true;

      # Desktop applications that are nice to have and not user-specific
      environment.systemPackages = with pkgs; [
        # System Utilities
        kdePackages.discover # Software center for Flatpaks/firmware updates
        kdePackages.ksystemlog # System log viewer
        kdePackages.isoimagewriter # Write hybrid ISOs to USB
        kdePackages.partitionmanager # Disk and partition management
        hardinfo2 # System benchmarks and hardware info
        wayland-utils # Wayland diagnostic tools
        wl-clipboard # Wayland copy/paste support

        # General Applications
        kdePackages.kamoso # Webcam application
        kdePackages.kcalc # Calculator
        kdePackages.kcharselect # Character map
        kdePackages.kclock # Clock app
        kdePackages.kcolorchooser # Color picker
        kdePackages.kolourpaint # Simple paint program
        kdePackages.qrca # QR code scanner and generator
        kdePackages.spectacle # Screenshot tool
        kdiff3 # File/directory comparison tool
        keepassxc # Password manager, keep as system package as it ships polkit action
        vlc # Media player

        # Other tools
        age-plugin-yubikey # Age plugin for YubiKey support

        # Open Windows .url shortcuts in the default browser
        (makeDesktopItem {
          name = "open-url-file";
          desktopName = "Internet Shortcut";
          exec = "${writeShellScript "open-url-file" ''
            xdg-open "$(grep -m1 -oP '^URL=\Khttps?://[^\r]+' "$1")"
          ''} %f";
          mimeTypes = [ "application/x-mswinurl" ];
          noDisplay = true;
        })
      ];

      # Connect to phone and other devices, will open ports in firewall
      programs.kdeconnect.enable = true;

      # Enable daemon for smart card access, required by age-plugin-yubikey
      services.pcscd.enable = true;

      # Recording and streaming software
      programs.droidcam.enable = true;
      programs.obs-studio = {
        enable = true;
        enableVirtualCamera = true;
      };
    };
}
