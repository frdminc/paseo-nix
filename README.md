# paseo-nix

NixOS module and CI-built package for [Paseo](https://github.com/getpaseo/paseo) (Apache-2.0), an open
source agentic development environment: a daemon that runs coding agents (Claude Code, Codex, Copilot,
OpenCode, Pi and more, each in its own git worktree), with desktop, web, iOS, Android and CLI clients.

Upstream ships its own flake, which builds Paseo from source on the host. This repo builds the
release once on GitHub Actions and lets hosts download it by hash, so a small VPS or a microVM compiles
nothing.

## Who it is for

Anyone who wants Paseo on a NixOS machine, especially a small VPS or microVM where building Paseo's npm
tree from source is slow or impossible. If you just want Paseo on a laptop, use upstream's desktop app
instead.

## What is here

1. `.github/workflows/build.yml`: checks out the pinned Paseo git commit in `pins.env`, builds and packs
   the `@getpaseo/*` workspace packages (including the daemon, bundled web UI, built-in plugins and CLI),
   installs them for `linux-x64` glibc using upstream `node-pty` and `sherpa-onnx` prebuilds, loads the
   native modules, prunes other platforms, starts the daemon and checks `/api/health`, the web UI and
   `paseo ls`, then publishes `paseo-<version>-linux-x64.tar.gz` and `SHA256SUMS` as a GitHub Release
   asset and prints `PIN paseo <url> <hash>`.
2. `.github/workflows/flake-check.yml`: installs Nix on `ubuntu-latest` and runs `nix flake check`
   (`checks.x86_64-linux.module-eval` and `checks.x86_64-linux.smoke`).
3. `pkgs/paseo-bin.nix` + `pkgs/pins.json`: the package (x86_64-linux), wrapping `nodejs_22`;
   `bin/paseo-server` is the daemon, `bin/paseo` the CLI.
4. `module.nix`: `services.paseo`, adapted from upstream's `nix/module.nix`. Differences: the default
   package is the CI tarball; relay off and web UI on by default; port 7263 on loopback with an optional
   `tailscaleServe` (tailnet HTTPS, never funnel); it can run as an existing account and reuse that
   account's agent logins (`user`); voice and dictation off by default (`speech.enable`, which would
   download ~200 MB of models); `extraPackages`, `environmentFile`, `slice`, `memoryHigh`/`memoryMax`,
   `hostName` (the name clients show, for a container or microVM whose hostname is an ID), and `preload`
   (an `LD_PRELOAD` library for microVM environments that need one).
5. `checks/`: `module-eval` (renders the units for a shared-user and a dedicated-user setup) and `smoke`
   (starts the packaged daemon). CI has no KVM, so there is no VM test.

## Use

```nix
# flake.nix
inputs.paseo-nix = {
  url = "github:frdminc/paseo-nix";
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

1. Edit `pins.env` (`PASEO_VERSION`, `PASEO_PACKAGE_VERSION`, `PASEO_FORK_BUILD`, `PASEO_SOURCE_REPO`,
   and `PASEO_SOURCE_REV`). Push to `main`: `.github/workflows/build.yml` runs and publishes a release.
2. Copy the `PIN` line's URL and hash into `pkgs/pins.json`, push to `main`:
   `.github/workflows/flake-check.yml` builds `checks.x86_64-linux.module-eval` and
   `checks.x86_64-linux.smoke`.

Licence: Apache-2.0 (`LICENSE`), as upstream.
