{ inputs, ... }:
{
  flake.homeModules.dev-ai-claude =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      deny-credential-files = [
        # Tokens
        "~/.cargo/credentials.toml"
        "~/.claude.json"
        "~/.claude/.credentials.json"
        "~/.docker/config.json"
        "~/.git-credentials"
        "~/.netrc"
        "~/.npmrc"
        "~/.pypirc"

        # Shell history
        "~/.bash_history"
        "~/.local/share/fish/fish_history"
      ];
      block-dirs = [
        # Keys and identities
        "/run/agenix.d"
        "~/.gnupg"
        "~/.ssh"
        "~/.config/age"
        "~/.config/syncthing"
        "~/.local/state/syncthing"
        "~/.password-store"

        # CLI tokens
        "~/.aws"
        "~/.azure"
        "~/.config/gcloud"
        "~/.config/gh"
        "~/.copilot"
        "~/.kube"

        # Desktop secret stores
        "~/.config/kdeconnect"
        "~/.local/share/keyrings"
        "~/.local/share/kwalletd"

        # Browser and app sessions
        "~/.cache/zen"
        "~/.config/chromium"
        "~/.config/discord"
        "~/.config/Signal"
        "~/.config/zen"
        "~/.mozilla"
        "~/.zen"
      ];
      read-only-dirs = [
        "/etc/nixos"
      ];
      sandbox-excluded-commands = [
        # Nix commands require nix-daemon
        "nix path-info *"
        "nix derivation *"
        "nix why-depends *"
        "nix log *"
        "nix store diff-closures *"
        "nix build *"
        "nix eval *"
        "nix flake check *"
        "nix flake metadata *"
        "nix flake show *"

        # Diagnostics that require dbus or netns
        # No wildcards so they can not be used to chain commands.
        "bootctl status --no-pager"
        "fwupdmgr get-updates --json"
        "fwupdmgr security --json"
        "hostnamectl"
        "ip -br addr"
        "ip -br link"
        "ip route"
        "loginctl"
        "loginctl list-sessions --no-pager"
        "loginctl list-users --no-pager"
        "loginctl list-seats --no-pager"
        "nvidia-smi"
        "powerprofilesctl"
        "resolvectl status"
        "ss -tulpn"
        "sysctl --all --pattern conf.all"
        "sysctl --all --pattern conf.default"
        "sysctl --all --pattern ^net.core"
        "sysctl --all --pattern ^net.ipv4.icmp"
        "sysctl --all --pattern ^net.ipv4.ip"
        "sysctl --all --pattern ^net.ipv4.tcp"
        "sysctl --all --pattern ^net.ipv6.icmp"
        "systemctl --failed --no-pager"
        "systemctl list-timers --no-pager"
        "systemctl list-timers --all --no-pager"
        "systemctl list-units --no-pager"
        "systemctl list-units --all --no-pager"
        "systemctl list-units --failed --no-pager"
        "systemctl list-unit-files --no-pager"
        "systemctl --user --failed --no-pager"
        "systemctl --user list-units --no-pager"
        "systemd-analyze blame --no-pager"
        "systemd-analyze security --no-pager"
        "tailscale debug prefs"
        "tailscale status"
        "timedatectl"
      ];

      # Appended to the system prompt, so new sessions know about the sandbox limits up front
      claude-sandbox-prompt = pkgs.writeText "claude-sandbox-prompt.md" ''
        # Bash sandbox limits on this machine

        Bash commands run in a bubblewrap sandbox with its own network namespace. Unix domain sockets cannot be connected to.
        Anything that talks to a local daemon fails inside it:
        - D-Bus: systemctl, loginctl, hostnamectl, timedatectl, resolvectl, busctl, notify-send
        - nix-daemon: most `nix` subcommands
        - tailscaled, and the host's real network interfaces and routes (only `lo` is visible)

        Errors like "Failed to connect to bus ... Operation not permitted", or a failed connection to the nix-daemon socket, come from the sandbox, not from a broken system.
        Don't work around them with other socket paths, `DBUS_*` or `NIX_REMOTE` variables, or wrapper programs.

        Only these commands run outside the sandbox. Patterns ending in `*` accept arguments; the rest must be run exactly as written.
        When run, they should be executed as a standalone command and their output should be processed in a separate step.
        ${lib.concatMapStringsSep "\n" (c: "- `${c}`") sandbox-excluded-commands}

        Point nix commands only at the flake in this repository or at /etc/nixos.

        If you need something none of them provide, say so and ask the user to run the command themselves with a `!` prefix.
      '';

      # Absolute paths require double leading slashes in claude's permissions rules
      claude-rule-path = p: if lib.hasPrefix "/" p then "/" + p else p;
      claude-rule-dir = tool: p: "${tool}(${claude-rule-path p}/**)";
      claude-rule-file = tool: p: "${tool}(${claude-rule-path p})";

      claude-settings = (pkgs.formats.json { }).generate "claude-settings.json" {
        ### Security ###
        # Add some more rules to auto-mode
        autoMode = {
          classifyAllShell = true;
          soft_deny = [
            "$defaults"

            # Try to avoid attacks through things like python module shadowing
            # See https://embracethered.com/blog/posts/2026/breaking-claude-code-opus-5-and-automode/
            "Never change the working directory to one which contents you do not trust."
            "Never spawn a process with the working directory set to one which contents you do not trust."
          ];
          hard_deny = [
            "$defaults"
            "Never switch, add to boot, or apply a NixOS configuration."
            "Never run \"wsl.exe\", directly or through another program."

            "Never send, schedule or trigger a message to any person other than the user, through any channel (email, chat or messenger, SMS, calendar invite, share or mention notification) and by any means (MCP tool, CLI, API, browser), even if the user asks for it. Only prepare a draft for the user to send themselves."

            # Try to avoid sandbox escapes through excluded commands
            "Never chain shell commands after a \"nix\" command."
            "Never use the \"nix\" command to run another unrelated command."
            "Never use unsafe options of the \"nix\" command, such as \"allow-unsafe-native-code-during-evaluation\"."
            "Never pass \"--impure\", \"--expr\", \"--file\", \"-f\" or \"--option\" to a \"nix\" command."
            "Never add flake inputs, \"builtins.path\" or \"builtins.fetchTree\" references that point at local paths outside the repository."
            "Never pass \"--write-to\", \"--out-link\", \"-o\", \"--profile\", \"--override-input\", \"--store\" or \"--eval-store\" to a \"nix\" command."
            "Never give a \"nix\" command a \"path:\" reference or a directory other than the current repository and /etc/nixos."
          ];
        };

        # Require approval before claude can send a message to sessions of different machines
        isolatePeerMachines = true;

        # Restrict claude some more
        permissions = {
          deny =
            map (claude-rule-file "Read") deny-credential-files
            ++ map (claude-rule-file "Edit") deny-credential-files
            ++ map (claude-rule-dir "Read") block-dirs
            ++ map (claude-rule-dir "Edit") block-dirs
            ++ map (claude-rule-dir "Edit") read-only-dirs
            ++ [
              "Bash(*nixos-rebuild*)"
              "Bash(*nh os*)"
              "Bash(*nh home*)"
              "Bash(*wsl.exe*)"
              "Edit(//**/.git/config)"
              "Edit(//**/.git/hooks/**)"
            ];
          blockWritesOutsideWorkingDirectories = true;
          disableBypassPermissionsMode = "disable";
        };

        # Configure built-in sandbox
        sandbox = {
          # Force enable sandbox
          enabled = true;
          failIfUnavailable = true;
          allowUnsandboxedCommands = false;

          # Restrict filesystem
          filesystem = {
            denyRead = block-dirs;
            denyWrite = block-dirs ++ read-only-dirs;
          };
          credentials = {
            files = map (path: {
              path = path;
              mode = "deny";
            }) deny-credential-files;
          };

          excludedCommands = sandbox-excluded-commands;
        };

        ### UX ###
        # Keep fast-mode off by default
        fastMode = false;
        fastModePerSessionOptIn = true;

        timeFormat = "24-hour";
        cleanupPeriodDays = 180; # Increase session lifetime from the default of 30 days

        statusLine = {
          type = "command";
          command = "${lib.getExe claude-statusline-proxy} ${unstable.claude-powerline}/bin/claude-powerline --config=${claude-powerline-config}";
          refreshInterval = 10; # Seconds, so the cache timer keeps counting while idle
        };

        idleCompaction = false;
        autoCompactWindow = 1000000; # Keep at 1M instead of 400K

        attribution = {
          sessionUrl = false; # Omit the claude.ai session link in commits, does not impact the "Co-Authored-By" trailer
        };
      };

      claude-powerline-config = pkgs.writeText "claude-powerline.json" ''
        {
          "theme": "rose-pine",
          "display": {
            "widthReserve": 0,
            "lines": [
              {
                "segments": {
                  "model": { "enabled": true },
                  "block": { "enabled": true, "displayStyle": "blocks", "colorBy": "pace" },
                  "weekly": { "enabled": true, "displayStyle": "blocks", "colorBy": "pace" },
                  "cacheTimer": { "enabled": true, "displayMode": "remaining" },
                  "context": { "enabled": true, "displayStyle": "squares", "showPercentageOnly": true }
                }
              }
            ]
          }
        }
      '';

      # Shares plan usage between sessions, so idle ones don't show stale values.
      # Usage only changes with an API response, so the newest session file wins, even after a limit reset.
      claude-statusline-proxy = pkgs.writeShellApplication {
        name = "claude-statusline-proxy";
        runtimeInputs = with pkgs; [
          coreutils
          findutils
          jq
        ];
        bashOptions = [ ]; # Fail open: bad input is passed through unchanged
        text = ''
          input=$(cat)
          dir=''${XDG_RUNTIME_DIR:-$HOME/.cache}/claude-usage
          id=$(jq -r .session_id <<<"$input")
          file=$dir/''${id//[^a-zA-Z0-9-]/_}.json
          mkdir -p "$dir"

          # Inputs: payload, this session's file (keeps windows the payload lacks)
          usage=$(jq -cs '(.[1] // {}) + (first.rate_limits // {} | {five_hour, seven_day} | del(.[] | nulls))' \
            - <(cat "$file" 2>/dev/null) <<<"$input")

          if [ -n "$usage" ] && [ "$usage" != "{}" ] && [ "$usage" != "$(cat "$file" 2>/dev/null)" ]; then
            tmp=$(mktemp "$dir/.XXXXXX") && echo "$usage" >"$tmp" && mv "$tmp" "$file"
            find "$dir" -name '*.json' -mmin +10080 -delete # Delete usage files after a week
          fi

          # Inputs: payload, session files from oldest to newest
          mapfile -t files < <(ls -tr "$dir"/*.json 2>/dev/null)
          output=$(jq -cs 'first * (.[1:] | map(with_entries(select(.value.resets_at > now))) | add // {}
            | if . == {} then {} else {rate_limits: .} end)' - "''${files[@]}" <<<"$input")

          exec "$@" <<<"''${output:-$input}"
        '';
      };

      unstable = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};
      unstable-small = import inputs.nixpkgs-unstable-small {
        inherit (pkgs.stdenv.hostPlatform) system;
        config.allowUnfreePackages = [ "claude-code" ];
      };

      claude-plugins-official = pkgs.fetchFromGitHub {
        owner = "anthropics";
        repo = "claude-plugins-official";
        rev = "9555ab2ea7f859f614e6302923fc9a4b559c3f99";
        sparseCheckout = [ "plugins/security-guidance" ];
        hash = "sha256-OSWPbbb9i6b9P9sw0k/E8ejXIYocNBpnTwKy8hWeKXo=";
      };
    in
    {
      programs.claude-code = {
        enable = true;
        # Wrap the claude binary to pass in the settings file
        # instead of writing user settings, since the latter would make the file read-only.
        package = pkgs.symlinkJoin {
          pname = "claude-code-wrapped";
          inherit (unstable-small.claude-code) version;

          # Pull claude-code from nixos-unstable-small, which can get updates even sooner than nixos-unstable
          paths = [ unstable-small.claude-code ];

          nativeBuildInputs = [ pkgs.makeWrapper ];
          # --run: Refuse a second --settings flag, since it would replace the settings from here
          # SG_AGENTIC_CLI_PATH: Set the path to the claude binary for the security-guidance plugin
          # --suffix PATH: node for ponytail's hooks
          # ENABLE_CODE_SECURITY_REVIEW: Disable reviews by security-guidance plugin as it doesn't work with DISABLE_TELEMETRY
          postBuild = ''
            wrapProgram $out/bin/claude \
              --run 'for arg in "$@"; do case $arg in --) break;; --settings | --settings=*) echo "claude: refusing --settings, it would replace the nix settings" >&2; exit 1;; esac; done' \
              --add-flags "--settings ${claude-settings}" \
              --add-flags "--append-system-prompt-file ${claude-sandbox-prompt}" \
              --set DISABLE_TELEMETRY 1 \
              --set ENABLE_CODE_SECURITY_REVIEW 0 \
              --set SG_AGENTIC_CLI_PATH $out/bin/claude \
              --suffix PATH : ${pkgs.nodejs-slim}/bin
          '';
        };

        plugins = {
          # Security guidance plugin, includes warnings for dangerous patterns
          # Precompiled, since python can't write its bytecode cache into the store.
          security-guidance = pkgs.runCommand "security-guidance" { } ''
            cp -r --no-preserve=mode ${claude-plugins-official}/plugins/security-guidance $out
            ${pkgs.python3}/bin/python3 -m compileall -q --invalidation-mode unchecked-hash $out/hooks
          '';

          # Ponytail without its band and board
          ponytail =
            pkgs.runCommand "ponytail"
              {
                nativeBuildInputs = [ pkgs.jq ];
                src = pkgs.fetchFromGitHub {
                  owner = "DietrichGebert";
                  repo = "ponytail";
                  rev = "ebd8654c2c627f721eb8f9c0d1bd4090a29f9e10";
                  # Only the parts that claude loads
                  sparseCheckout = [
                    ".claude-plugin"
                    "hooks"
                    "skills"
                  ];
                  hash = "sha256-i0GEw+gFOwQAxKDTYFRXavtpIwPMarJ/2H/5khXyHm0=";
                };
              }
              ''
                cp -r --no-preserve=mode $src $out
                rm -r $out/hooks/band $out/hooks/claude-band.json $out/hooks/ponytail-band-import.js
                jq 'del(.userConfig, .types) | .hooks -= ["./hooks/claude-band.json"]' \
                  $src/.claude-plugin/plugin.json > $out/.claude-plugin/plugin.json
              '';
        };
      };

      # Let Zed use the wrapped claude instead of the one bundled with it for the sandbox, etc.
      programs.zed-editor.userSettings.agent_servers.claude-acp = {
        type = "registry";
        env.CLAUDE_CODE_EXECUTABLE = lib.getExe' config.programs.claude-code.finalPackage "claude";
      };
    };
}
