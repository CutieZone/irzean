{
  inputs = {
    crane.url = "github:ipetkov/crane";
    n2c = {
      url = "github:nlewo/nix2container/4f2437f6a1844b843b380d483087ae6d461240ee";
    };
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    rust-overlay = {
      inputs.nixpkgs.follows = "nixpkgs";
      url = "github:oxalica/rust-overlay";
    };
    utils.url = "github:numtide/flake-utils";
  };

  outputs = {
    crane,
    n2c,
    nixpkgs,
    rust-overlay,
    utils,
    ...
  }:
    utils.lib.eachDefaultSystem (system: let
      pkgs = import nixpkgs {
        inherit system;

        overlays = [
          (import rust-overlay)
          (_final: _prev: {
            inherit (n2c.packages.${system}) nix2container;
          })
        ];
      };

      rust = pkgs.pkgsBuildHost.rust-bin.beta.latest.default.override {
        extensions = ["rust-analyzer" "rust-src"];
      };

      cl = (crane.mkLib pkgs).overrideToolchain rust;

      templateFilter = path: _type: builtins.match ".*.jinja$" path != null;
      styleFilter = path: _type: builtins.match ".*.scss" path != null;

      mineOrCargo = path: type: (templateFilter path type) || (styleFilter path type) || (cl.filterCargoSources path type);

      src = pkgs.lib.cleanSourceWith {
        filter = mineOrCargo;
        name = "sources";
        src = ./.;
      };

      common = {
        inherit src;
        cargoExtraArgs = "--locked --no-default-features --features production";
        nativeBuildInputs = with pkgs; [
          rust
          mold
          clang
          perl
        ];
      };

      cargoArtifacts = cl.buildDepsOnly common;
      bin = cl.buildPackage {
        inherit (common) src nativeBuildInputs cargoExtraArgs;

        inherit cargoArtifacts;
      };
    in {
      devShells.default = pkgs.mkShell {
        IRZEAN_CLONE_PATH = "/tmp/irzean-writings";
        IRZEAN_PORT = "1339";
        nativeBuildInputs = with pkgs; [
          lldb
          just
          rust
          bacon
          mold
          cargo-watch
          cargo-audit
          jinja-lsp

          cmake
          clang
          pkg-config
        ];
      };

      packages = {
        default = bin;

        dockerImage = pkgs.nix2container.buildImage {
          config = {
            Cmd = ["${bin}/bin/irzean"];
            Entrypoint = ["${pkgs.dumb-init}/bin/dumb-init" "--"];
          };
          copyToRoot = pkgs.buildEnv {
            name = "root";

            paths = [bin pkgs.cacert pkgs.dumb-init];
            pathsToLink = ["/bin" "/etc"];
          };
          maxLayers = 20;
          name = "git.cutie.zone/lyssieth/irzean";
          tag = "latest";
        };
      };
    });
}
