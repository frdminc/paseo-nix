# Notes for AI sessions in `paseo-nix`

`CLAUDE.md` is a symlink to this file. What the repo is and how to use it: `README.md`.

## Rules

1. **Nothing compiles on a host.** `.forgejo/workflows/build.yml` (Forgejo CI on SIPB Hyades, `runs-on:
   ubuntu`) builds the linux-x64 tarball, publishes it as the generic package `paseo`, and prints a `PIN`
   line; copy its URL and hash into `pkgs/pins.json`. Flake attributes are built on the runner with
   hyades-nix-build's `nix-build` workflow (`repo=https://forgejo.mit.edu/djbclark/paseo-nix.git`), never on
   vps-primary or get. Runner facts and the TSI shim: the `forgejo-ci` skill.
2. **One Node major.** CI runs `NODE_MAJOR` from `pins.env` and the package wraps `nodejs_22`; change
   both together. Native modules (node-pty, sherpa-onnx) are upstream linux-x64 prebuilds.
3. **No secrets in the repo or the Nix store** (both public). `services.paseo.settings` lands in the
   store: no passwords or tokens there; use `environmentFile`.
4. **Never `tailscale funnel`, never a public port.** The daemon binds loopback; `tailscaleServe` is the
   only publication. No daemon password and no relay, by djbclark's choice (2026-10-18): the tailnet is
   the boundary.
5. Push with `~/src/djbclark-ade/skills/forgejo/scripts/git-forgejo -C ~/src/paseo-nix push origin main`.
   Style: `nixfmt`, numbered lists in docs, GNU tools by their g-names in Mac scripts.
6. READMEs, runbooks and design docs describe the present state only: no dates of changes, no "removed/replaced/since", no history (djbclark, 2026-10-31); history lives in git.
