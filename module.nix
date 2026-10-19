# NixOS module for the Paseo daemon (github.com/getpaseo/paseo). Adapted from upstream's nix/module.nix
# (Apache-2.0, Copyright (c) 2025-present Mohamed Boudra) with these differences:
#
#   1. The default package is the CI-built tarball (pkgs/paseo-bin.nix), so a host compiles nothing.
#   2. The relay is off by default (upstream: on, through app.paseo.sh) and the bundled web UI is on.
#   3. Port 7263 (upstream 6767), always on loopback; `tailscaleServe` publishes it on the tailnet over
#      HTTPS, one unit per port, the way bb-nix does for BB. Never funnel.
#   4. `dataDir` and PATH follow the run-as user's real home (users.users.<name>.home), so Paseo can run
#      as an existing account such as BB's `bb` (home /var/lib/bb) and reuse its agent logins.
#   5. Voice mode and dictation are off by default (`speech.enable`): on, the daemon downloads ~200 MB
#      of speech models at startup.
#   6. `extraPackages`, `environmentFile`, `slice`, `memoryHigh`/`memoryMax` and `preload` (an
#      LD_PRELOAD library, for the libkrun TSI port shim on Hyades microVMs).
#
# Minimal use:
#   services.paseo = { enable = true; user = "bb"; tailscaleServe.enable = true;
#                      hostnames = [ "host.example.ts.net" ]; };
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (lib)
    mkEnableOption
    mkIf
    mkOption
    optionalAttrs
    types
    ;
  cfg = config.services.paseo;

  dedicatedUser = cfg.user == "paseo";
  userHome =
    if dedicatedUser then
      cfg.dataDir
    else
      config.users.users.${cfg.user}.home or "/home/${cfg.user}";
  # Only a dedicated user's data dir is a systemd StateDirectory; inside another account's home (BB's
  # /var/lib/bb/.paseo) tmpfiles makes it, so systemd never re-owns a directory BB also uses.
  underVarLib = dedicatedUser && lib.hasPrefix "/var/lib/" cfg.dataDir;

  # The run-as user's own tool directories first (native Claude Code, npm globals), then the packages.
  userBinDirs = lib.optionals cfg.inheritUserEnvironment [
    "${userHome}/.local/bin"
    "${userHome}/.nix-profile/bin"
    "${userHome}/.local/state/nix/profile/bin"
    "/etc/profiles/per-user/${cfg.user}/bin"
  ];
  pathPackages = cfg.extraPackages ++ [
    cfg.package
    pkgs.git
    pkgs.openssh
    pkgs.bash
    pkgs.coreutils
    pkgs.findutils
    pkgs.gnugrep
    pkgs.gnused
  ];
  unitPath = lib.concatStringsSep ":" (
    userBinDirs
    ++ [
      (lib.makeBinPath pathPackages)
      "/run/wrappers/bin"
      "/run/current-system/sw/bin"
    ]
  );

  settingsFile = (pkgs.formats.json { }).generate "paseo-config.json" cfg.settings;

  tailscale = config.services.tailscale.package;
  serveUnitName = port: "paseo-tailscale-serve-${toString port}";
  # `tailscale serve` edits are compare-and-swap on one config; retry so two units (or BB's) changing it
  # together during a rebuild cannot lose with "etag mismatch". `$$` is systemd's escape for a literal `$`.
  retry = cmd: "${pkgs.bash}/bin/sh -c 'for i in 1 2 3 4 5 6; do ${cmd} && exit 0; sleep $$i; done; exit 1'";
in
{
  options.services.paseo = {
    enable = mkEnableOption "Paseo, a self-hosted daemon for AI coding agents";

    package = mkOption {
      type = types.package;
      default = pkgs.callPackage ./pkgs/paseo-bin.nix { };
      defaultText = lib.literalMD "`paseo-bin`, the CI-built tarball (x86_64-linux)";
      description = "Package providing `bin/paseo-server` (the daemon) and `bin/paseo` (the CLI).";
    };

    user = mkOption {
      type = types.str;
      default = "paseo";
      description = ''
        Account the daemon and every agent it starts run as. The default creates a system user
        `paseo`; any other name must already exist (for example BB's `bb`, or a login user), and its
        agent logins in that home are what Paseo's agents use.
      '';
    };

    group = mkOption {
      type = types.str;
      default = if dedicatedUser then "paseo" else config.users.users.${cfg.user}.group;
      defaultText = lib.literalExpression ''if user == "paseo" then "paseo" else users.users.''${user}.group'';
      description = "Group of the daemon.";
    };

    dataDir = mkOption {
      type = types.str;
      default = if dedicatedUser then "/var/lib/paseo" else "${userHome}/.paseo";
      defaultText = lib.literalExpression ''if user == "paseo" then "/var/lib/paseo" else "<home>/.paseo"'';
      description = "PASEO_HOME: config.json, agent state, logs and the daemon keypair. Sensitive.";
    };

    port = mkOption {
      type = types.port;
      default = 7263;
      description = "Loopback port of the daemon (API, WebSocket, MCP and the web UI).";
    };

    listenAddress = mkOption {
      type = types.str;
      default = "127.0.0.1";
      description = ''
        Address the daemon binds. Keep loopback and publish with `tailscaleServe`: Paseo runs commands
        for anyone who can reach it.
      '';
    };

    hostnames = mkOption {
      type = types.either (types.enum [ true ]) (types.listOf types.str);
      default = [ ];
      example = [ "host.example.ts.net" ];
      description = ''
        Extra names accepted in the Host header (DNS rebinding protection; localhost and IP addresses
        are always accepted). A leading dot matches a domain and its subdomains. Needed for the
        tailnet name when `tailscaleServe` is on.
      '';
    };

    relay.enable = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Let the daemon dial out to Paseo's hosted end-to-end-encrypted relay (app.paseo.sh) for phone
        pairing. Off: clients connect directly (tailnet). Set through PASEO_RELAY_ENABLED, so clients
        cannot switch it on.
      '';
    };

    webUi.enable = mkOption {
      type = types.bool;
      default = true;
      description = "Serve the bundled web app at `/` on the daemon's port.";
    };

    speech.enable = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Voice mode and dictation. When on, the daemon downloads its local speech models (about
        200 MB of sherpa-onnx STT/TTS models into `dataDir/models`) at startup. Off on servers.
      '';
    };

    inheritUserEnvironment = mkOption {
      type = types.bool;
      default = !dedicatedUser;
      defaultText = lib.literalExpression ''user != "paseo"'';
      description = ''
        Put the run-as user's tool directories (`~/.local/bin`, Nix profiles) on the daemon's PATH, so
        agents installed in that home (native Claude Code, npm globals) are found.
      '';
    };

    extraPackages = mkOption {
      type = types.listOf types.package;
      default = [ ];
      example = lib.literalExpression "[ pkgs.git pkgs.gh pkgs.ripgrep ]";
      description = "Packages on the daemon's (and so the agents') PATH.";
    };

    environment = mkOption {
      type = types.attrsOf types.str;
      default = { };
      description = "Extra environment variables for the daemon.";
    };

    environmentFile = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "systemd EnvironmentFile, for values that must stay out of the Nix store.";
    };

    settings = mkOption {
      type = (pkgs.formats.json { }).type;
      default = { };
      description = ''
        Declarative `$PASEO_HOME/config.json`, installed on every start when non-empty. It then
        overwrites anything the apps or `paseo daemon config set` changed: pick one. Empty (the
        default) leaves the file to Paseo. Never put a secret here: the Nix store is world-readable.
      '';
    };

    preload = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "/run/current-system/sw/lib/portshim.so";
      description = ''
        LD_PRELOAD for the daemon and everything it starts. On a libkrun (TSI) microVM, point it at
        the loopback port shim: the daemon opens port-0 listeners (service proxy, OpenCode bridge,
        worktree port probe) that TSI cannot reach otherwise.
      '';
    };

    hostName = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "get";
      description = ''
        Hostname the daemon (and the agents it starts) see, in a private UTS namespace
        (`ProtectHostname=private:NAME`, systemd >= 258). Paseo names itself after the hostname on
        Linux, with no override; a container or microVM whose hostname is an ID shows that ID in every
        client. null keeps the system hostname.
      '';
    };

    slice = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "agents.slice";
      description = "systemd slice for the daemon, to share a memory cap with other agent services.";
    };

    memoryHigh = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "systemd MemoryHigh of the daemon and its agents.";
    };

    memoryMax = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "systemd MemoryMax of the daemon and its agents.";
    };

    tailscaleServe = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Publish the daemon on this node's tailnet name over HTTPS with `tailscale serve` (one unit
          per port). Needs `services.tailscale` and HTTPS certificates for the tailnet. Never funnel.
        '';
      };
      ports = mkOption {
        type = types.listOf types.port;
        default = [ cfg.port ];
        defaultText = lib.literalExpression "[ port ]";
        description = "Tailnet HTTPS ports that proxy to the daemon.";
      };
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = dedicatedUser || config.users.users ? ${cfg.user};
        message = "services.paseo.user = \"${cfg.user}\" must be declared in users.users.";
      }
      {
        assertion = cfg.tailscaleServe.enable -> config.services.tailscale.enable;
        message = "services.paseo.tailscaleServe needs services.tailscale.enable.";
      }
      {
        assertion =
          cfg.tailscaleServe.enable
          -> (cfg.tailscaleServe.ports != [ ] && lib.unique cfg.tailscaleServe.ports == cfg.tailscaleServe.ports);
        message = "services.paseo.tailscaleServe.ports must be a non-empty list without duplicates.";
      }
    ];

    users.users = mkIf dedicatedUser {
      paseo = {
        isSystemUser = true;
        group = cfg.group;
        home = cfg.dataDir;
      };
    };
    users.groups = mkIf (dedicatedUser && cfg.group == "paseo") { paseo = { }; };

    systemd.tmpfiles.rules = lib.optional (!underVarLib) "d ${cfg.dataDir} 0700 ${cfg.user} ${cfg.group} - -";

    environment.systemPackages = [ cfg.package ];

    systemd.services = {
      paseo = {
        description = "Paseo, a self-hosted daemon for AI coding agents";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];

        environment = {
          PASEO_HOME = cfg.dataDir;
          PASEO_LISTEN = "${cfg.listenAddress}:${toString cfg.port}";
          PASEO_RELAY_ENABLED = lib.boolToString cfg.relay.enable;
          PASEO_WEB_UI_ENABLED = lib.boolToString cfg.webUi.enable;
          PASEO_VOICE_MODE_ENABLED = lib.boolToString cfg.speech.enable;
          PASEO_DICTATION_ENABLED = lib.boolToString cfg.speech.enable;
          PASEO_CLI = "${cfg.package}/bin/paseo";
          PATH = lib.mkForce unitPath;
        }
        // optionalAttrs (cfg.hostnames == true) { PASEO_HOSTNAMES = "true"; }
        // optionalAttrs (lib.isList cfg.hostnames && cfg.hostnames != [ ]) {
          PASEO_HOSTNAMES = lib.concatStringsSep "," cfg.hostnames;
        }
        // optionalAttrs (cfg.preload != null) { LD_PRELOAD = cfg.preload; }
        // cfg.environment;

        serviceConfig =
          {
            Type = "simple";
            User = cfg.user;
            Group = cfg.group;
            WorkingDirectory = userHome;
            ExecStartPre = mkIf (cfg.settings != { }) "${pkgs.coreutils}/bin/install -m 0600 ${settingsFile} ${cfg.dataDir}/config.json";
            ExecStart = "${cfg.package}/bin/paseo-server";
            Restart = "on-failure";
            RestartSec = 5;
            # The supervisor stops its worker on SIGTERM within 10 s; agents are in the same cgroup.
            KillSignal = "SIGTERM";
            TimeoutStopSec = 20;
            # Light hardening on purpose: the agents are the product and need a normal home, git, ssh
            # and /tmp. The run-as account is the boundary, as for BB.
          }
          // optionalAttrs underVarLib {
            StateDirectory = lib.removePrefix "/var/lib/" cfg.dataDir;
            StateDirectoryMode = "0700";
          }
          // optionalAttrs (cfg.environmentFile != null) { EnvironmentFile = cfg.environmentFile; }
          // optionalAttrs (cfg.hostName != null) { ProtectHostname = "private:${cfg.hostName}"; }
          // optionalAttrs (cfg.slice != null) { Slice = cfg.slice; }
          // optionalAttrs (cfg.memoryHigh != null) { MemoryHigh = cfg.memoryHigh; }
          // optionalAttrs (cfg.memoryMax != null) { MemoryMax = cfg.memoryMax; };
      };
    }
    // lib.listToAttrs (
      map (
        port:
        lib.nameValuePair (serveUnitName port) {
          description = "Serve Paseo on the tailnet over HTTPS port ${toString port}";
          after = [
            "tailscaled.service"
            "paseo.service"
          ];
          wants = [ "paseo.service" ];
          bindsTo = [ "tailscaled.service" ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStartPre = "${pkgs.coreutils}/bin/timeout 120 ${pkgs.bash}/bin/sh -c 'until ${tailscale}/bin/tailscale status >/dev/null 2>&1; do sleep 1; done'";
            # `serve`, never `funnel`.
            ExecStart = retry "${tailscale}/bin/tailscale serve --bg --https=${toString port} http://127.0.0.1:${toString cfg.port}";
            ExecStop = retry "${tailscale}/bin/tailscale serve --https=${toString port} off";
          };
        }
      ) (lib.optionals cfg.tailscaleServe.enable cfg.tailscaleServe.ports)
    );
  };
}
