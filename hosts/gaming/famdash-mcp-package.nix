# The FamDash MCP server for Hermes: mcp/ in the private FamDash repo, a Node
# stdio server (ESM, one dependency, the MCP SDK). `src` is the mcp/ directory,
# passed in by the caller (from the `famdash` flake input) because the repo is
# private and cannot be fetched here.
#
# Same shape as ../famdash/famdash-package.nix: no npm scripts layer, only what
# runs is installed (server.mjs, lib/, package.json, production node_modules; the
# list is the "Runtime files" section of mcp/HANDOFF.md, so a runtime file added
# there must be added to the cp below), and a node wrapper starts it.
#
# The npmDepsHash belongs to mcp/package-lock.json, not the Pi package's root
# lockfile: when mcp/'s dependencies change, recompute it with
# `nix run nixpkgs#prefetch-npm-deps -- mcp/package-lock.json` (or set it to
# lib.fakeHash and read the hash off the build error).
{
  lib,
  buildNpmPackage,
  makeWrapper,
  nodejs,
  src,
}:

let
  # The 21-tool contract of docs/mcp-server-brief.md (M1) in the famdash repo. The
  # install check below fails the build unless the packaged server lists exactly
  # these, which is what catches a runtime file missing from the install list.
  expectedTools = [
    "list_chores"
    "add_chore"
    "set_chore_done"
    "rename_chore"
    "delete_chore"
    "list_shopping"
    "list_meals"
    "list_notes"
    "list_recipes"
    "add_shopping"
    "add_note"
    "add_meal"
    "add_recipe"
    "edit_shopping"
    "edit_note"
    "edit_meal"
    "edit_recipe"
    "delete_shopping"
    "delete_meal"
    "delete_note"
    "delete_recipe"
  ];

  # Reading package.json out of `src` is not import-from-derivation as long as
  # `src` is already a store path, which the caller guarantees.
  packageJson = builtins.fromJSON (builtins.readFile "${src}/package.json");
in
buildNpmPackage {
  pname = "famdash-mcp";
  inherit (packageJson) version;
  inherit src;

  npmDepsHash = "sha256-5gzt1jlfJAV2WoYY70Fph0CCyE68GRsxwcfSzDb00yY=";

  # Plain JavaScript: nothing to compile.
  dontNpmBuild = true;

  nativeBuildInputs = [ makeWrapper ];

  # Not the default install hook: it would stage mcp/ whole (tests, HANDOFF.md)
  # under lib/node_modules. `npm prune` is what the hook does too, so dev
  # dependencies added later stay out of the closure.
  installPhase = ''
    runHook preInstall

    npm prune --omit=dev --no-save
    mkdir -p $out/lib/famdash-mcp
    cp -r server.mjs lib package.json node_modules $out/lib/famdash-mcp/

    makeWrapper ${lib.getExe nodejs} $out/bin/famdash-mcp \
      --add-flags $out/lib/famdash-mcp/server.mjs

    runHook postInstall
  '';

  # initialize + tools/list against the installed wrapper, as Hermes would start it.
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck

    ${lib.getExe nodejs} ${./famdash-mcp-check.mjs} $out/bin/famdash-mcp ${lib.escapeShellArgs expectedTools}

    runHook postInstallCheck
  '';

  meta = {
    description = "MCP server that lets the Hermes agent read and manage FamDash";
    mainProgram = "famdash-mcp";
    platforms = lib.platforms.linux;
  };
}
