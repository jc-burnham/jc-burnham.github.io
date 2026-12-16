{
  description = "jcburnham.com — J.C. Burnham personal website (Verso/Lean 4)";

  nixConfig = {
    extra-substituters = [
      "https://argumentcomputer.cachix.org"
    ];
    extra-trusted-public-keys = [
      "argumentcomputer.cachix.org-1:ovhbTx1V56BYDerOWInQvXKXl68LlhNwEA+n7EWk1m4="
    ];
  };

  inputs = {
    self.submodules = true;

    nixpkgs.follows = "lean4-nix/nixpkgs";
    lean4-nix.url = "github:argumentcomputer/lean4-nix";
    flake-parts.url = "github:hercules-ci/flake-parts";

    # Locked Lake dependencies matching lake-manifest.json for pure `nix build`
    verso-src = {
      url = "github:leanprover/verso/cad4b633e75ea769b851f12f9ca3b4f0dfcc625f";
      flake = false;
    };
    cli-src = {
      url = "github:leanprover/lean4-cli/e92c9f15fdfacc8536f31cfb3b7ad26c3c8cd204";
      flake = false;
    };
    illuminate-src = {
      url = "github:leanprover/illuminate/a1a61c9678da010e958ed24cdfa6f635b85f172a";
      flake = false;
    };
    plausible-src = {
      url = "github:leanprover-community/plausible/118aa17ee84656b8bd727fef7c458ee8c833385c";
      flake = false;
    };
    md4lean-src = {
      url = "github:acmepjz/md4lean/31907cc18f48a95384f99cee5582c00fb39e0f67";
      flake = false;
    };
    subverso-src = {
      url = "github:leanprover/subverso/9b90b7f938d6169246325df002351014f49945ef";
      flake = false;
    };
  };

  outputs =
    inputs@{
      self,
      flake-parts,
      lean4-nix,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-darwin"
        "x86_64-linux"
      ];

      perSystem =
        {
          system,
          pkgs,
          lib,
          ...
        }:
        let
          lean = lean4-nix.lib.${system}.fromToolchainFile ./lean-toolchain;

          lakePkgSources = {
            verso = inputs.verso-src;
            Cli = inputs.cli-src;
            illuminate = inputs.illuminate-src;
            plausible = inputs.plausible-src;
            MD4Lean = inputs.md4lean-src;
            subverso = inputs.subverso-src;
          };

          manifest = lib.importJSON ./lake-manifest.json;
          overrideManifest = manifest // {
            packages = builtins.map (p: {
              inherit (p) name;
              inherited = p.inherited or false;
              type = "path";
              dir = ".lake/packages/${p.name}";
            }) manifest.packages;
          };
          packageOverridesJson = pkgs.writers.writeJSON "package-overrides.json" overrideManifest;

          populateLakePackages = lib.concatStringsSep "\n" (
            lib.mapAttrsToList (name: srcPath: ''
              cp -r --no-preserve=mode "${srcPath}" ".lake/packages/${name}"
            '') lakePkgSources
          );

          # Precompile Verso + MD4Lean dependencies once so edits to site content
          # or styles only recompile JcbSite modules.
          versoDeps = pkgs.stdenv.mkDerivation {
            pname = "jcb-site-verso-deps";
            version = "0.1.0";
            dontUnpack = true;
            nativeBuildInputs = [
              lean
              pkgs.stdenv.cc
            ];
            buildPhase = ''
              runHook preBuild
              export HOME="$TMPDIR"
              mkdir -p "$TMPDIR/work/.lake/packages"
              cd "$TMPDIR/work"
              cp ${./lean-toolchain} lean-toolchain
              cp ${./lakefile.toml} lakefile.toml
              cp ${./lake-manifest.json} lake-manifest.json
              mkdir -p JcbSite
              printf "import VersoBlog\nimport MD4Lean\n" > JcbSite.lean
              echo "def main : IO Unit := pure ()" > Main.lean
              echo "def main : IO Unit := pure ()" > Dev.lean
              ${populateLakePackages}
              cp ${packageOverridesJson} .lake/package-overrides.json
              lake build JcbSite
              runHook postBuild
            '';
            installPhase = ''
              runHook preInstall
              mkdir -p "$out"
              rm -rf .lake/build
              cp -rP .lake "$out/.lake"
              runHook postInstall
            '';
          };

          site = pkgs.stdenv.mkDerivation {
            pname = "jcburnham-site";
            version = "0.1.0";
            src = self;
            dontFixup = true;
            nativeBuildInputs = [
              lean
              pkgs.nodejs
              pkgs.stdenv.cc
            ];
            buildPhase = ''
              runHook preBuild
              export HOME="$TMPDIR"
              mkdir -p "$TMPDIR/work"
              cp -r --no-preserve=mode . "$TMPDIR/work/"
              cd "$TMPDIR/work"
              rm -rf .lake _site
              cp -rP --no-preserve=mode "${versoDeps}/.lake" .lake
              cp -f ${packageOverridesJson} .lake/package-overrides.json
              lake build generate-site
              .lake/build/bin/generate-site --output _site
              node scripts/check-site.mjs _site
              # Also verify draft posts (including elaborated Lean 4 blocks & sidenotes) render cleanly
              .lake/build/bin/generate-site --drafts --output _site_drafts
              node scripts/check-site.mjs _site_drafts
              runHook postBuild
            '';
            installPhase = ''
              runHook preInstall
              mkdir -p "$out"
              cp -r _site/. "$out/"
              runHook postInstall
            '';
          };

          devExecutable =
            pkgs.runCommand "jcb-site-dev-lean"
              {
                nativeBuildInputs = [
                  lean
                  pkgs.stdenv.cc
                ];
              }
              ''
                cp ${./Dev.lean} Dev.lean
                lean -c Dev.c Dev.lean
                mkdir -p "$out/bin"
                leanc -O2 -o "$out/bin/jcb-site-dev" Dev.c
              '';

          devCommand = pkgs.writeShellApplication {
            name = "jcb-site-dev";
            runtimeInputs = [
              lean
              pkgs.nodejs
              pkgs.stdenv.cc
              pkgs.coreutils
            ];
            text = ''
              if [ -f lakefile.toml ] && [ ! -d .lake/packages/verso ]; then
                mkdir -p .lake
                cp -rP --no-preserve=mode "${versoDeps}/.lake/packages" .lake/packages
                cp -f "${packageOverridesJson}" .lake/package-overrides.json
              fi
              exec ${devExecutable}/bin/jcb-site-dev "$@"
            '';
          };
        in
        {
          packages = {
            inherit site devCommand versoDeps;
            dev = devCommand;
            default = site;
          };

          apps = rec {
            dev = {
              type = "app";
              program = "${devCommand}/bin/jcb-site-dev";
              meta.description = "Build, watch, and live-reload jcburnham.com locally";
            };
            default = dev;
          };

          checks = {
            inherit site;
          };

          devShells.default = pkgs.mkShell {
            packages = with pkgs; [
              lean
              nodejs
              miniserve
            ];
          };

          formatter = pkgs.nixfmt-tree;
        };
    };
}
