# paseo-nix

NixOS module and CI-built package for [Paseo](https://github.com/getpaseo/paseo) (Apache-2.0), an open
source agentic development environment: a daemon that runs coding agents (Claude Code, Codex, Copilot,
OpenCode, Pi and more, each in its own git worktree), with desktop, web, iOS, Android and CLI clients.

Upstream ships its own flake, which builds Paseo from source on the host. This repo instead builds the
release once on Forgejo CI (SIPB Hyades) and lets hosts download it by hash, so a small VPS or a Hyades
microVM compiles nothing. In use on a Hetzner VPS. It also ran on `get`, a NixOS microVM on
[SIPB Hyades](https://hyades.mit.edu) ([djbclark/get](https://forgejo.mit.edu/djbclark/get)), which is parked at
the moment because I ran out of microVM slots; it may come back.

## Who it is for

SIPB members (or anyone) who want Paseo on a NixOS machine, especially a Hyades microVM or a small VPS
where building Paseo's npm tree from source is slow or impossible. If you just want Paseo on a laptop,
use upstream's desktop app instead.

## What is here

1. `.forgejo/workflows/build.yml`: `npm ci` of `@getpaseo/cli` (which brings the daemon and the bundled
   web UI) from the committed lock in `bundle/`, checks the pinned npm integrity, loads the native modules
   (node-pty and sherpa-onnx ship linux-x64 prebuilds, so nothing is compiled), prunes other platforms,
   starts the daemon and checks `/api/health`, the web UI and `paseo ls`, then publishes
   `paseo-<version>-linux-x64.tar.gz` as a Forgejo generic package and prints `PIN paseo <url> <hash>`.
   On Hyades the smoke test runs under [loopback-port-shim](https://forgejo.mit.edu/djbclark/loopback-port-shim):
   the daemon opens port-0 listeners, which libkrun's TSI cannot reach otherwise.
2. `pkgs/paseo-bin.nix` + `pkgs/pins.json`: the package (x86_64-linux), wrapping `nodejs_22`;
   `bin/paseo-server` is the daemon, `bin/paseo` the CLI.
3. `module.nix`: `services.paseo`, adapted from upstream's `nix/module.nix`. Differences: the default
   package is the CI tarball; relay off and web UI on by default; port 7263 on loopback with an optional
   `tailscaleServe` (tailnet HTTPS, never funnel); it can run as an existing account and reuse that
   account's agent logins (`user`); voice and dictation off by default (`speech.enable`, which would
   download ~200 MB of models); `extraPackages`, `environmentFile`, `slice`, `memoryHigh`/`memoryMax`, `hostName` (the name clients show,
   for a container or microVM whose hostname is an ID),
   and `preload` (an `LD_PRELOAD` library for the TSI shim on Hyades).
4. `checks/`: `module-eval` (renders the units for a shared-user and a dedicated-user setup) and `smoke`
   (starts the packaged daemon). CI has no KVM, so there is no VM test.

## Use

```nix
# flake.nix
inputs.paseo-nix = {
  url = "git+https://forgejo.mit.edu/djbclark/paseo-nix";
  inputs.nixpkgs.follows = "nixpkgs";
};
# a NixOS module
{ inputs, ... }: {
  imports = [ inputs.paseo-nix.nixosModules.default ];
  services.paseo = {
    enable = true;
    user = "alice";                               # agents use alice's logins
    hostnames = [ "myhost.example.ts.net" ];      # needed behind tailscale serve
    tailscaleServe.enable = true;                 # https://myhost.example.ts.net:7263
  };
}
```

**Paseo has no login unless you set a password**, and it runs commands for whoever reaches it. This
module binds loopback and publishes only on a tailnet; set `environmentFile` with `PASEO_PASSWORD`, or
keep the tailnet as the boundary, before exposing it anywhere else. Never put a secret in `settings`:
it lands in the world-readable Nix store.

## Bumping the version

1. Edit `pins.env` (version and both npm integrities: `npm view @getpaseo/cli@X dist.integrity`, same
   for `@getpaseo/server`) and `bundle/package.json`, then `cd bundle && npm install --package-lock-only
   --ignore-scripts`. Push: `build.yml` runs.
2. Copy the `PIN` line's URL and hash into `pkgs/pins.json`, push.
3. Build `checks.x86_64-linux.module-eval` and `checks.x86_64-linux.smoke` on a runner (we use the
   `nix-build` workflow in [djbclark/hyades-nix-build](https://forgejo.mit.edu/djbclark/hyades-nix-build)).

Licence: Apache-2.0 (`LICENSE`), as upstream.
