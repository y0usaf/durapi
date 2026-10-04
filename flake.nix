{
  description = "Durable coding agent on pi-durable";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    pi = {
      url = "github:earendil-works/pi/v1.0.2";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.nixpkgs-darwin-x64.follows = "nixpkgs";
    };
    pi-donsetch = {
      url = "github:y0usaf/pi-donsetch";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    self,
    nixpkgs,
    pi,
    pi-donsetch,
  }: let
    system = "x86_64-linux";
    pkgs = nixpkgs.legacyPackages.${system};
    inherit (pkgs) lib;
    nodejs = pkgs.nodejs_22;
    packageJson = lib.importJSON "${pi}/packages/coding-agent/package.json";
    modelCatalogPin = lib.importJSON "${pi}/nix/model-catalog.json";
    modelCatalog = pkgs.fetchurl {
      name = "pi-model-catalog.json";
      url = "https://pi.dev/api/models/revisions/${modelCatalogPin.revision}?types=chat,image,classifier";
      sha256 = lib.removePrefix "sha256-" modelCatalogPin.revision;
    };
    durapiSrc = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [
        (lib.fileset.fileFilter (file: file.hasExt "ts") ./.)
        ./extensions
        ./README.md
        ./LICENSE
      ];
    };
    durapi = pkgs.stdenv.mkDerivation {
      pname = "durapi";
      inherit (packageJson) version;
      src = pi;

      npmDeps = pkgs.importNpmLock {npmRoot = pi;};
      npmRebuildFlags = ["--ignore-scripts"];

      nativeBuildInputs = [
        nodejs
        pkgs.importNpmLock.npmConfigHook
        pkgs.makeWrapper
        pkgs.autoPatchelfHook
      ];

      buildInputs = [
        nodejs
        pkgs.stdenv.cc.cc.lib
        pkgs.libxcb
        pkgs.libcap_ng
      ];

      autoPatchelfIgnoreMissingDeps = ["libc.musl-x86_64.so.1"];
      dontStrip = true;

      buildPhase = ''
        runHook preBuild
        node packages/ai/scripts/hydrate-model-catalog.ts ${modelCatalog}
        runHook postBuild
      '';

      installPhase = ''
        runHook preInstall
        mkdir -p $out/share/durapi $out/bin
        cp -R . $out/share/durapi/
        cp -R ${durapiSrc} $out/share/durapi/durapi
        makeWrapper ${nodejs}/bin/node $out/bin/durapi \
          --add-flags "--disable-warning=ExperimentalWarning" \
          --add-flags "--import $out/share/durapi/packages/coding-agent/src/experimental/source-resolver.ts" \
          --add-flags "$out/share/durapi/durapi/main.ts" \
          --set PI_SKIP_VERSION_CHECK 1 \
          --set PI_TELEMETRY 0 \
          --set DURAPI_EXTENSIONS $out/share/durapi/durapi/extensions/donsetch/index.ts \
          --set DONSETCH_BIN ${lib.getExe pi-donsetch.packages.${system}.donsetch}
        runHook postInstall
      '';

      doInstallCheck = true;
      installCheckPhase = ''
        runHook preInstallCheck
        HOME=$TMPDIR ${nodejs}/bin/node \
          --import $out/share/durapi/packages/coding-agent/src/experimental/source-resolver.ts \
          --input-type=module \
          -e "for (const name of ['runtime', 'tui']) await import('$out/share/durapi/durapi/' + name + '.ts')"
        runHook postInstallCheck
      '';

      meta = {
        description = "Durable coding agent on pi-durable, forked from pi's experimental durable demo";
        homepage = "https://github.com/y0usaf/durapi";
        license = lib.licenses.mit;
        mainProgram = "durapi";
        platforms = [system];
      };
    };
  in {
    packages.${system}.default = durapi;
    checks.${system}.default = self.packages.${system}.default;
  };
}
