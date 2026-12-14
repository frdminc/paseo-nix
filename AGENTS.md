# Notes for AI sessions in `paseo-nix`

`CLAUDE.md` is a symlink to this file. What the repo is and how to use it: `README.md`.

## Rules

1. **Nothing compiles on a host.** `.github/workflows/build.yml` (GitHub Actions, `runs-on: ubuntu-latest`)
   builds the linux-x64 tarball, publishes it as a GitHub Release asset on `frdminc/paseo-nix`, and prints
   a `PIN` line; copy its URL and hash into `pkgs/pins.json`. Flake checks (`checks.x86_64-linux.module-eval`
   and `checks.x86_64-linux.smoke`) run in `.github/workflows/flake-check.yml`, never on `vps-hub` or `get`.
2. **One Node major.** CI runs `NODE_MAJOR` from `pins.env` and the package wraps `nodejs_22`; change
   both together. Native modules (node-pty, sherpa-onnx) are upstream linux-x64 prebuilds.
3. **No secrets in the repo or the Nix store** (both public). `services.paseo.settings` lands in the
   store: no passwords or tokens there; use `environmentFile`.
4. **Never `tailscale funnel`, never a public port.** The daemon binds loopback; `tailscaleServe` is the
   only publication. No daemon password and no relay: the tailnet is the boundary.
5. Push to `origin` (`https://github.com/frdminc/paseo-nix.git`). Style: `nixfmt`, numbered lists in docs,
   GNU tools by their g-names in Mac scripts.
6. READMEs, runbooks and design docs describe the present state only: no dates of changes, no
   "removed/replaced/since", no history; history lives in git.
