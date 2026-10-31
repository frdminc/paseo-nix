# Evaluates the module the way vps-primary uses it (as an existing `djbclark` user, tailnet serve, a shared
# slice) and as a dedicated user, then checks the rendered units. No VM: CI has no KVM.
{
  nixpkgs,
  paseoModule,
  paseo-bin,
  runCommand,
}:
let
  eval =
    extra:
    (nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        paseoModule
        {
          boot.loader.grub.enable = false;
          fileSystems."/" = {
            device = "nodev";
            fsType = "tmpfs";
          };
          system.stateVersion = "26.05";
          services.tailscale.enable = true;
          services.paseo.package = paseo-bin;
        }
        extra
      ];
    }).config;
  shared = eval {
    users.users.djbclark = {
      isSystemUser = true;
      group = "djbclark";
      home = "/home/djbclark";
    };
    users.groups.djbclark = { };
    services.paseo = {
      enable = true;
      user = "djbclark";
      hostnames = [ "vps.example.ts.net" ];
      slice = "agents.slice";
      hostName = "vps";
      tailscaleServe.enable = true;
    };
  };
  dedicated = eval { services.paseo.enable = true; };
  unit = c: c.systemd.units."paseo.service".unit;
in
runCommand "paseo-module-eval" { } ''
  set -eu
  u=${unit shared}/paseo.service
  cat "$u"
  grep -q 'User=djbclark' "$u"
  grep -q 'PASEO_HOME=/home/djbclark/.paseo' "$u"
  grep -q 'PASEO_LISTEN=127.0.0.1:7263' "$u"
  grep -q 'PASEO_RELAY_ENABLED=false' "$u"
  grep -q 'PASEO_WEB_UI_ENABLED=true' "$u"
  grep -q 'PASEO_VOICE_MODE_ENABLED=false' "$u"
  grep -q 'PASEO_DICTATION_ENABLED=false' "$u"
  grep -q 'PASEO_HOSTNAMES=vps.example.ts.net' "$u"
  grep -q 'PATH=/home/djbclark/.local/bin:' "$u"
  grep -q 'Slice=agents.slice' "$u"
  grep -q 'ProtectHostname=private:vps' "$u"
  ! grep -q 'StateDirectory' "$u"
  grep -q 'tailscale serve --bg --https=7263 http://127.0.0.1:7263' ${
    shared.systemd.units."paseo-tailscale-serve-7263.service".unit
  }/paseo-tailscale-serve-7263.service
  d=${unit dedicated}/paseo.service
  grep -q 'User=paseo' "$d"
  grep -q 'StateDirectory=paseo' "$d"
  grep -q 'PASEO_HOME=/var/lib/paseo' "$d"
  ! grep -q 'ProtectHostname' "$d"
  echo ${toString (builtins.length shared.assertions)} assertions
  touch $out
''
