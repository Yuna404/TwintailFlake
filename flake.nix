{
  description = "TwintailLauncher - multi-platform launcher for anime games";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
      twintailOverlay = final: _prev: {
        twintaillauncher = final.callPackage ./package.nix { };
        twintaillauncher-nvidia = final.twintaillauncher.nvidia;
      };
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
        overlays = [ twintailOverlay ];
      };
    in
    {
      packages.${system} = rec {
        inherit (pkgs) twintaillauncher;
        default = twintaillauncher;
        nvidia = pkgs.twintaillauncher-nvidia;
      };

      apps.${system} = nixpkgs.lib.genAttrs [ "default" "nvidia" ] (variant: {
        type = "app";
        program = "${self.packages.${system}.${variant}}/bin/twintaillauncher";
        inherit (self.packages.${system}.${variant}) meta;
      });

      checks.${system}.variants = pkgs.runCommand "twintail-variants-check" { } ''
        base=${self.packages.${system}.default}
        nvidia=${self.packages.${system}.nvidia}
        test -x "$base/bin/twintaillauncher"
        test -x "$nvidia/bin/twintaillauncher"
        test "$nvidia/lib/twintaillauncher/resources/reaper" -ef "$base/lib/twintaillauncher/resources/reaper"
        test "$nvidia/share/applications/twintaillauncher.desktop" -ef "$base/share/applications/twintaillauncher.desktop"
        grep -F "$base/bin/.twintaillauncher-real" "$nvidia/bin/twintaillauncher"
        grep -F 'twintail-nvidia-egl' "$nvidia/bin/twintaillauncher"
        touch "$out"
      '';

      overlays.default = twintailOverlay;
    };
}
