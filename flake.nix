{
  description = "Write Erlang NIFs in Blood and call them from Gleam, Elixir and Erlang";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    treefmt-nix.url = "github:numtide/treefmt-nix";
    treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    { nixpkgs, treefmt-nix, ... }:
    let
      # The systems Blood has a release for.
      systems = [
        "aarch64-darwin"
        "x86_64-linux"
        "aarch64-linux"
      ];
      each = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      format =
        pkgs:
        (treefmt-nix.lib.evalModule pkgs {
          projectRootFile = "flake.nix";
          programs.gleam.enable = true;
          programs.mix-format.enable = true;
          programs.nixfmt.enable = true;
          programs.prettier.enable = true;
        }).config.build;
    in
    {
      packages = each (pkgs: rec {
        blood = pkgs.callPackage ./nix/blood.nix { };
        default = blood;
      });

      devShells = each (pkgs: {
        # Blood compiles through Clang.
        default = pkgs.mkShell.override { stdenv = pkgs.clangStdenv; } {
          packages = [
            (pkgs.callPackage ./nix/blood.nix { })
            pkgs.beam28Packages.erlang
            pkgs.beam28Packages.rebar3
            pkgs.beam28Packages.elixir
            pkgs.gleam
            pkgs.lefthook
          ];
          # Blood's objects target macOS 15, its oldest supported version.
          buildInputs = pkgs.lib.optional pkgs.stdenv.hostPlatform.isDarwin (
            pkgs.darwinMinVersionHook "15.0"
          );
        };
      });

      formatter = each (pkgs: (format pkgs).wrapper);
      checks = each (pkgs: {
        formatting = (format pkgs).check ./.;
      });
    };
}
