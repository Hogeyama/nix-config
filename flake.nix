{
  description = "My NixOS configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";

    flake-utils.url = "github:numtide/flake-utils";

    home-manager.url = "github:nix-community/home-manager/release-26.11";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";

    nix-index-database.url = "github:Mic92/nix-index-database";
    nix-index-database.inputs.nixpkgs.follows = "nixpkgs";

    nix-alien.url = "github:thiagokokada/nix-alien";
    nix-alien.inputs.nixpkgs.follows = "nixpkgs";
    nix-alien.inputs.nix-index-database.follows = "nix-index-database";
    nix-alien.inputs.flake-utils.follows = "flake-utils";

    neovim-nightly-overlay.url = "github:nix-community/neovim-nightly-overlay";

    vscode-insiders-nightly.url = "github:iosmanthus/code-insiders-flake";

    nixos-wsl.url = "github:nix-community/NixOS-WSL";
    nixos-wsl.inputs.nixpkgs.follows = "nixpkgs";

    my-fzf-wrapper.url = "github:Hogeyama/my-fzf-wrapper";
    my-fzf-wrapper.inputs.flake-utils.follows = "flake-utils";

    # 描画を固定するため、nixpkgs は follows しない。
    playwright-cli-ja.url = "github:Hogeyama/playwright-cli-ja";

    crit.url = "github:tomasz-tomczyk/crit";
    crit.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    inputs@{ self
    , nixpkgs
    , sops-nix
    , home-manager
    , nixos-wsl
    , ...
    }:
    let
      system = "x86_64-linux";

      env = import ./env.nix;
      hostName = env.hostName;
      username = env.user.name;
    in
    {
      # For NixOS
      nixosConfigurations.${hostName} = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = (if env.isWsl then [
          nixos-wsl.nixosModules.wsl
        ] else [ ])
        ++ [
          home-manager.nixosModules.home-manager
          sops-nix.nixosModules.sops
        ]
        ++ [
          (_: { _module.args = { inherit self inputs system env; }; networking.hostName = hostName; })
          ./modules/overlays
          ./modules/nix
          ./modules/lan
          ./modules/locale
          ./modules/syslog
          ./modules/programs
          ./modules/fonts
          ./modules/keyboard
          ./modules/configuration
          ./modules/home
        ]
        ++ (if env.isWsl then [
          ./modules/wsl
        ] else [
          ./modules/boot
          ./modules/gui
          ./modules/networking
          ./modules/sound
          ./modules/hardware-configuration
        ])
        ++ [
          env.nixosModule
        ];
      };

      # For Nix package manager only
      # FIXME: modules/homeに移動
      homeConfigurations.${username} = home-manager.lib.homeManagerConfiguration {
        pkgs = self.nixosConfigurations.${hostName}.pkgs;
        modules = [
          ({ config, pkgs, ... }: import ./modules/home/home.nix { inherit inputs env config pkgs self; })
          inputs.nix-index-database.homeModules.nix-index
          {
            home = {
              inherit username;
              homeDirectory = env.user.homeDirectory;
              stateVersion = "22.11";
            };
          }
          env.homeManagerModule
        ];
      };
    };
}
