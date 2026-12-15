# https://nix-community.github.io/home-manager/options.xhtml
# https://mipmip.github.io/home-manager-option-search/
{ config, pkgs, self, env, inputs, ... }:
let
  dotfilesSymlinks =
    { rootDir ? "files"
      # $HOME からの相対パス。rootDir の中身をこの下に貼る。
    , targetDir ? ""
    , clonedPath ? "${config.home.homeDirectory}/nix-config"
    }:
    let
      # /nix/store/.../files 以下を traverse して相対パスを取得する。
      # それを "${config.home.homeDirectory}/nix-config/${rootDir}" 以下の絶対パスに変換して、
      # $HOME 以下にシンボリックリンクを貼る。
      linksRootDirInStore = "${self}/${rootDir}";
      linksRootDirInVCS = "${clonedPath}/${rootDir}";
      toAbsPathInStore = s: "${linksRootDirInStore}/${s}";
      toAbsPathInVCS = s: "${linksRootDirInVCS}/${s}";
      dotfilesSymlinks' = dirPath:
        let
          # 相対パスの取得
          items = builtins.readDir (toAbsPathInStore dirPath);
          funcInner = name: type:
            let
              newDirPath = if dirPath == "" then name else "${dirPath}/${name}";
              fileOrSymlink =
                {
                  "${if targetDir == "" then newDirPath else "${targetDir}/${newDirPath}"}" = {
                    source = config.lib.file.mkOutOfStoreSymlink
                      (toAbsPathInVCS newDirPath);
                  };
                };
              cases = {
                "regular" = fileOrSymlink;
                "symlink" = fileOrSymlink;
                "directory" = dotfilesSymlinks' newDirPath;
              };
              otherwise = abort ("unknown item type: " + toAbsPathInVCS newDirPath);
            in
              cases.${type} or otherwise;
        in
        pkgs.lib.concatMapAttrs (name: type: funcInner name type) items;
    in
    dotfilesSymlinks' "";

  # GUIセッションではqt、sshではtty、とpinentryを出し分ける。
  pinentryAutoBin =
    pkgs.writeShellScriptBin "pinentry-auto" ''
      # 候補をstore pathとして固定しておく。こうしておくとGCで消えないので、
      # 設定ファイル側からrebuildなしで実装を差し替えられる。
      PINENTRY_QT=${pkgs.pinentry-qt}/bin/pinentry-qt
      PINENTRY_CURSES=${pkgs.pinentry-curses}/bin/pinentry-curses
      PINENTRY_TTY=${pkgs.pinentry-tty}/bin/pinentry-tty

      GUI_PINENTRY=$PINENTRY_QT
      TTY_PINENTRY=$PINENTRY_TTY

      conf="''${XDG_CONFIG_HOME:-$HOME/.config}/pinentry-auto/config"
      # shellcheck source=/dev/null
      [ -r "$conf" ] && . "$conf"

      # GUI/tty判定はDISPLAYだけで行う。gpgはクライアントごとにAssuanの
      # OPTION displayを送るのでlocalとsshを正しく区別できるが、後述の
      # WAYLAND_DISPLAYはsystemd user manager由来でssh時にも引けてしまうため、
      # 判定に混ぜるとsshからローカル画面にダイアログを出すことになる。
      if [ -n "''${DISPLAY:-}" ]; then
        # gpg-agentがWAYLAND_DISPLAYを持たない場合に補う。gpg-agentはsocket
        # activationでHyprlandセッションより先に起動しうるが、既に起動済みの
        # serviceには後からの環境が反映されない。そしてAssuanで渡るのはDISPLAYだけで
        # WAYLAND_DISPLAYはプロトコルに存在しない。結果Qtがwaylandに乗れず
        # xcb側で約23秒スタックする(補うと61msになることを実測)。
        if [ -z "''${WAYLAND_DISPLAY:-}" ] && [ -n "''${XDG_RUNTIME_DIR:-}" ]; then
          wd=$(${pkgs.systemd}/bin/systemctl --user show-environment 2>/dev/null |
            ${pkgs.gnused}/bin/sed -n 's/^WAYLAND_DISPLAY=//p')
          case "$wd" in
            /*) [ -S "$wd" ] && export WAYLAND_DISPLAY="$wd" ;;
            ?*) [ -S "$XDG_RUNTIME_DIR/$wd" ] && export WAYLAND_DISPLAY="$wd" ;;
          esac
        fi
        exec "$GUI_PINENTRY" "$@"
      else
        exec "$TTY_PINENTRY" "$@"
      fi
    '';

  # システムのfontconfig設定とフォントを見せず、Notoだけが入った環境でコマンドを実行する。
  fontCleanroomBin =
    pkgs.writeShellScriptBin "font-cleanroom" ''
      empty=$(mktemp -d)
      trap 'rm -rf "$empty"' EXIT
      export FONTCONFIG_PATH=$empty
      export FONTCONFIG_CACHE_DIR=$empty
      export XDG_DATA_HOME=$empty
      # 空文字だとXDGの既定値/usr/local/share:/usr/shareが使われ、システムのフォントが見えてしまう。
      export XDG_DATA_DIRS=$empty
      export FONTCONFIG_FILE=${
        pkgs.makeFontsConf {
          fontDirectories = [ pkgs.noto-fonts pkgs.noto-fonts-cjk-sans ];
          impureFontDirectories = [ ];
          includes = [ ];
        }
      }
      "$@"
    '';

  # gh that logs in with the token sops puts in /run/secrets (see env.nix),
  # so gh does not depend on the keyring (pass-secret-service) for it.
  # Where that file is absent (a host outside .sops.yaml), gh behaves as before.
  ghWithSopsToken = pkgs.symlinkJoin {
    name = "gh-with-sops-token";
    paths = [ pkgs.gh ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/gh --run '
        if [ -z "''${GH_TOKEN-}" ] && [ -r /run/secrets/gh-auth-token ]; then
          GH_TOKEN=$(< /run/secrets/gh-auth-token)
          export GH_TOKEN
        fi'
    '';
  };

in
{
  home = {
    stateVersion = "22.11";
    # 収録sizeは24/30/36/48。
    pointerCursor = {
      enable = true;
      package = pkgs.graphite-cursors;
      name = "graphite-dark";
      size = 48;
      hyprcursor.enable = true;
    };
    packages = with pkgs; [
      acme-sh
      autorandr
      asunder
      awscli2
      aws-vault
      bat
      bind
      btop
      bubblewrap
      cachix
      cargo
      comma
      commitizen
      crit
      csvkit
      curl
      (d2.overrideAttrs (old: { buildInputs = [ ]; }))
      dmenu
      deno
      difftastic
      docker
      docker-compose
      docker-credential-helpers
      dragon-drop
      eslint_d
      expect
      eza
      fd
      feh
      fontCleanroomBin
      forgejo
      fuse
      gcc
      ghWithSopsToken
      ghostty
      git-remote-codecommit
      glow
      gocryptfs
      gnumake
      go
      golangci-lint
      google-cloud-sdk
      gopls
      gron
      herdr
      hr
      htop
      inotify-tools
      jnv
      jq
      libsecret
      just
      kitty
      kooha
      lazygit
      libreoffice
      lsof
      # neovim requires 5.1 for now
      lua51Packages.lua
      lua51Packages.luarocks
      manix
      maestral
      mercurial
      mo
      moreutils
      ndisc6
      neovim-remote
      nix-du
      nix-output-monitor
      nix-tree
      nixpkgs-fmt
      nmap
      bash-language-server
      mermaid-cli
      nodejs # provides npm
      prettier
      pulseaudio
      openssl
      pamixer
      pandoc
      pass
      pgcli
      playwright-cli
      pre-commit
      psmisc
      python313
      python313Packages.grip
      python313Packages.httpie
      ripgrep
      sbx
      scrot
      shellcheck
      shfmt
      shpool
      simplescreenrecorder
      sqlite
      ssh-to-age
      tcpdump
      textql
      time
      tldr
      traceroute
      tree
      tree-sitter
      ulauncher
      unar
      unzip
      vifm
      watchman
      watson
      wget
      xclip
      xdg-utils
      xsel
      yq
      zip
      ### wayland
      kanshi
      slurp
      grim
      slurp
      socat
      wl-clipboard
      wofi
      swayidle
      swaylock
      hyprshot
      pavucontrol
      nwg-displays
      uwsm
      ### font
      udev-gothic.nerdfont
      noto-fonts-color-emoji
      rounded-mgenplus
      ### unstable
      unstable.dasel
    ];
    file = dotfilesSymlinks { }
      # skills/ は Claude Code と Codex の両方に配る。
      // dotfilesSymlinks { rootDir = "skills"; targetDir = ".claude/skills"; }
      // dotfilesSymlinks { rootDir = "skills"; targetDir = ".codex/skills"; }
      # claude-devcontainer内のgitにもホストと同じidentityとignoreを使わせる。
      # 実体はホストの~/.config/gitに置いたまま、dotfilesから辿れるようにする。
      // pkgs.lib.genAttrs' [ "config" "config.local" "ignore" ] (name:
        pkgs.lib.nameValuePair ".config/claude-devcontainer/dotfiles/.config/git/${name}" {
          source = config.lib.file.mkOutOfStoreSymlink
            "${config.home.homeDirectory}/.config/git/${name}";
        })
      // {
      ".local/share/tridactyl/native_main".source = "${pkgs.tridactyl-native}/bin/native_main";
      ".gnupg/gpg-agent.conf" = {
        text = ''
          # 100h
          default-cache-ttl 360000
          max-cache-ttl     360000
          pinentry-program ${pinentryAutoBin}/bin/pinentry-auto
          # pinentryにsecret service(libsecret)経由の外部キャッシュを使わせない。
          # org.freedesktop.secretsを握っているのはpass-secret-serviceで、これはstoreを
          # 読むのにgpgを呼ぶ。つまりpinentryが問い合わせると循環し、DBusのタイムアウト
          # 25秒を待たされる(pinentry-tty/cursesがlibsecretをリンクしているため主にssh側)。
          no-allow-external-cache
        '';
      };
      ".config/waybar/macchiato.css".source =
        builtins.fetchurl {
          url = "https://github.com/catppuccin/waybar/releases/download/v1.1/macchiato.css";
          sha256 = "sha256:1g7i3lrzf9dqys0p983wrmn06zqq4z3q8b8lh1pdp035gxww1ki8";
        };
      # kanshiが稼働中はwlr-output-managementが構成を握り、
      # hl.monitor(= nwg-displaysが書くmonitors.lua)による位置指定が一切通らなくなる。
      # nwg-displaysで調整したいときに止められるよう、drunから叩けるようにしておく。
      # xdg.desktopEntriesはxdg.enableにgateされていて今は無効なので、home.fileで直接置く。
      # karukanのシステム辞書。省略時の探索先(データディレクトリのdict.bin)に置く。
      ".local/share/karukan-im/dict.bin".source = "${pkgs.karukan-dict}/dict.bin";
      ".local/share/applications/kanshi-stop.desktop".text = ''
        [Desktop Entry]
        Type=Application
        Name=kanshi: stop
        Comment=kanshiを止めてnwg-displays/monitors.luaを効くようにする
        Exec=systemctl --user stop kanshi.service
        Icon=video-display
        Terminal=false
      '';
      ".local/share/applications/kanshi-start.desktop".text = ''
        [Desktop Entry]
        Type=Application
        Name=kanshi: start
        Comment=kanshiを再開してprofileを適用する
        Exec=systemctl --user start kanshi.service
        Icon=video-display
        Terminal=false
      '';
    };
    sessionVariables = {
      EDITOR = "nvimw";
      BROWSER = env.user.browser;

      # aws
      AWS_PAGER = "";
      AWS_DEFAULT_OUTPUT = "yaml";
      AWS_CLI_AUTO_PROMPT = "on-partial";

      # aws-vault
      AWS_VAULT_BACKEND = "pass";
      AWS_VAULT_PASS_PREFIX = "aws-vault/";

      # direnv
      DIRENV_LOG_FORMAT = "";

      # my-fzf-wrapper
      FZFW_FD_EXCLUDE_PATHS = ".git,.hg,.hie,dist-newstyle,__pycache__,Session.vim,.direnv,node_modules,.next,.nuxt,.output";

      # ssh
      SSH_ASKPASS = "";

      # Electron系アプリ(VS Code等)をWaylandネイティブで動かす。
      # nixpkgsのwrapperがこれを見て --ozone-platform-hint=auto
      # --enable-wayland-ime --wayland-text-input-version=3 等を付与する。
      # WAYLAND_DISPLAY が無い環境ではwrapper側で無効化される。
      NIXOS_OZONE_WL = "1";

      # nix-ld
      # 典型的な実行ファイルはそのまま動くようにしておく。
      # NIX_LD_LIBRARY_PATH は必要そうなものを適宜足していく運用にする。
      # pkgs.lib.fileContents "${pkgs.stdenv.cc}/nix-support/dynamic-linker"; の方が正しそうだが
      # access to canonical path is forbidden in restricted mode エラーが出るので妥協。
      NIX_LD = "${pkgs.glibc}/lib/ld-linux-x86-64.so.2";
      # AppImageと同じライブラリ一式。ダウンロードしたElectron等のGUIアプリ用。
      # libstdc++はbuildFHSEnvのベースが提供していてこの一式には含まれないので明示的に足す。
      NIX_LD_LIBRARY_PATH = pkgs.lib.makeLibraryPath (
        (with pkgs; [
          stdenv.cc.cc
          ncurses
          icu
        ])
        ++ pkgs.appimageTools.defaultFhsEnvArgs.multiPkgs pkgs
        ++ pkgs.appimageTools.defaultFhsEnvArgs.targetPkgs pkgs
      );
    };
  };
  fonts = {
    fontconfig = {
      enable = true;
      defaultFonts = {
        monospace = [
          "UDEV Gothic NF"
          "Noto Color Emoji"
        ];
        emoji = [
          "Noto Color Emoji"
        ];
      };
    };
  };
  programs = {
    home-manager = {
      enable = true;
    };
    direnv = {
      enable = true;
      nix-direnv.enable = true;
    };
    fzf = {
      enable = true;
      enableZshIntegration = true;
      # 全ウィジェット共通の見た目（Ctrl-T / Alt-C / Ctrl-R）
      defaultOptions = [
        "--height=60%"
        "--layout=reverse"
        "--border=rounded"
        "--info=inline-right"
        "--prompt='❯ '"
        "--pointer='▶'"
        "--marker='✓'"
        "--cycle"
      ];
      # Ctrl-R 専用
      historyWidget.options = [
        "--scheme=history"
        "--preview 'echo {2..} | bat --color=always -pl bash'" # 選択中コマンドの全文をプレビュー
        "--preview-window='down:3:wrap'"
        "--bind 'ctrl-/:toggle-preview'"
        "--bind 'ctrl-y:execute-silent(echo -n {2..} | wl-copy)+abort'" # C-yで実行せずコピー
        "--color=header:italic"
        "--header='C-/ preview · C-y copy'"
      ];
    };
    neovim = {
      enable = true;
      package = inputs.neovim-nightly-overlay.packages.${pkgs.stdenv.hostPlatform.system}.default;
      withNodeJs = true;
      withPython3 = true;
      withRuby = true; # nixos-26.05 changed the default to false; keep legacy behavior
      extraPython3Packages = pyPkgs: with pyPkgs; [
        # for molten-nvim
        jupyter-client
        pyperclip
        nbformat
      ];
      initLua = "\n" + ''
        -- config
        require("config.options")
        require("config.keymaps")
        require("config.commands")
        require("config.wrap")
        require("config.nas_approval")
        pcall(require, "config.local")

        -- plugins
        local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
        if not vim.uv.fs_stat(lazypath) then
          vim.fn.system({
            "git",
            "clone",
            "--filter=blob:none",
            "https://github.com/folke/lazy.nvim.git",
            "--branch=stable", -- latest stable release
            lazypath,
          })
        end
        vim.opt.rtp:prepend(lazypath)
        require("lazy").setup("plugins", {
          lockfile = vim.fn.getenv('HOME') .. "/nix-config/files/.config/nvim/lazy-lock.json",
        })
      '';
    };
    vscode = {
      enable = true;
    };
    tmux = {
      enable = true;
      package = pkgs.tmux;
      terminal = "tmux-256color";
      plugins = with pkgs; [
        {
          plugin = tmuxPlugins.logging;
          extraConfig = ''
            # log
            set-option -g @logging_key "M-p"
            set-option -g @logging-path "$HOME/log/tmux"
            set-option -g @logging-filename "%Y%m%dT%H%M%S.log"
            # history
            set-option -g @save-complete-history-key "P"
            set-option -g @save-complete-history-path "$HOME/log/tmux"
            set-option -g @save-complete-history-filename "%Y%m%dT%H%M%S.history"
            set-option -g history-limit 100000
            # style
            set-option -g popup-border-style "fg=#c6c8d1,bg=#161821"
            set-option -g popup-border-lines "rounded"
            # screen-capture
            set-option -g @screen-capture-key "M-Z"
            # mouse
            set-option -g focus-events on
          '';
        }
        {
          plugin = tmuxPlugins.jump;
          extraConfig = ''
            set -g @jump-key 's'
          '';
        }
        {
          plugin = tmuxPlugins.power-theme;
          extraConfig = ''
            set -g @tmux_power_theme 'snow'
          '';
        }
        {
          plugin = tmuxPlugins.mkTmuxPlugin {
            pluginName = "tmux-timetrap";
            rtpFilePath = "timetrap.tmux";
            version = "v1";
            src = pkgs.fetchFromGitHub {
              owner = "croxarens";
              repo = "tmux-timetrap";
              rev = "8033567e626be876532c537e966ad8af2a27755b";
              sha256 = "sha256-DuZs0AIoNN5rThCp5lELEOpcG5Sl5VXYEscGu0IBrWc=";
            };
          };
          extraConfig = "";
        }
      ];
      escapeTime = 100;
      extraConfig = ''
        ################################################################################
        # Basic
        ################################################################################

        # prefix=C-q
        set -g prefix C-q
        bind C-S-q send-prefix
        # Enable Italic
        set-option -g default-terminal "tmux-256color"
        # Enable True Color on xterm-256color
        set-option -ga terminal-overrides ",xterm-256color:Tc"
        # image.nvim とか claude とか
        set-option -g allow-passthrough on
        # OSC 52 clipboard (claude code が使うので追加)
        set-option -g set-clipboard on
        # status bar on top
        set-option -g status-position top
        # no mouse
        set-option -g mouse off

        ################################################################################
        # Pane
        ################################################################################

        # vimのキーバインドでペインを移動する
        bind h select-pane -L
        bind j select-pane -D
        bind k select-pane -U
        bind l select-pane -R

        # vimのキーバインドでペインをリサイズする
        bind -r H resize-pane -L 5
        bind -r J resize-pane -D 5
        bind -r K resize-pane -U 5
        bind -r L resize-pane -R 5

        # | でペインを縦分割する
        bind | split-window -h

        # - でペインを縦分割する
        bind - split-window -v

        ################################################################################
        # Copy / Paste
        ################################################################################

        setw -g mode-keys vi

        bind C-q copy-mode

        bind -T copy-mode-vi v send -X begin-selection
        bind -T copy-mode-vi V send -X select-line
        bind -T copy-mode-vi C-v send -X rectangle-toggle

        bind -T copy-mode-vi K send-keys -X -N 5 scroll-up
        bind -T copy-mode-vi J send-keys -X -N 5 scroll-down

        bind -T copy-mode-vi Enter send-keys -X copy-pipe-and-cancel "myclip"
        bind -T copy-mode-vi y     send-keys -X copy-pipe-and-cancel "myclip"
      '';
    };
    yazi = {
      enable = true;
      shellWrapperName = "yy"; # nixos-26.05 changed the default to "y"; keep legacy behavior
    };
    xplr.enable = true;
    zsh = {
      enable = true;
      autosuggestion.enable = true;
      enableVteIntegration = true;
      syntaxHighlighting.enable = true;
      autocd = true;
      history.save = 1000000; # x100 of default
      history.size = 1000000; # x100 of default
      history.extended = true;
      history.ignoreSpace = false;

      plugins = [
        {
          name = "powerlevel10k";
          src = pkgs.zsh-powerlevel10k;
          file = "share/zsh/themes/powerlevel10k/powerlevel10k.zsh-theme";
        }
      ];

      oh-my-zsh = {
        enable = true;
        plugins = [
          # [tool]
          "docker"
          "git"
          "git-auto-fetch"
          "gh"
          "gradle"
          "rsync"
          "ssh-agent"
          "zoxide"
          # [language]
          "cabal"
          "deno"
          "yarn"
        ];
        extraConfig = ''
          # do not load any identities on start
          zstyle :omz:plugins:ssh-agent lazy yes
          ZSH=${pkgs.oh-my-zsh}/share/oh-my-zsh
        '';
      };
      envExtra = ''
        source-if-exists() {
          [ -e $1 ] && . $1
        }
        test -z "''${ZSHENV_LOADED}" || return
        export ZSHENV_LOADED=1
        export PATH="$HOME/.local/share/pnpm:$PATH"
        export PATH="$HOME/.local/bin:$PATH" # prefer .local/bin
        export FZF_DEFAULT_COMMAND='fd --hidden --follow --exclude .git'
        export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
        export JAVA8_HOME=${pkgs.openjdk8}/lib/openjdk
        export JAVA11_HOME=${pkgs.openjdk11}/lib/openjdk
        export JAVA17_HOME=${pkgs.openjdk17}/lib/openjdk
        export JAVA21_HOME=${pkgs.openjdk21}/lib/openjdk
        source-if-exists "$HOME/.zshenv.local"
      '';
      initContent = ''
        source-if-exists "$HOME/.p10k.zsh"

        # /etc/zsh/zshrc が nix-daemon.sh を読み、$HOME/.nix-profile/bin を
        # PATH 先頭に挿入してしまうため、.local/bin を再度最優先に戻す
        typeset -U path PATH
        path=("$HOME/.local/bin" $path)

        # Claude Code のサンドボックス内では ~/.nix-profile のリンクが存在しないため、
        # リンク先の実ディレクトリ経由のパスに置き換え、サンドボックス内からもたどれるようにする
        () {
          local target
          target=$(readlink "$HOME/.nix-profile") || return
          path=(''${path/#$HOME\/.nix-profile\//$target/})
          export SHELL=''${SHELL/#$HOME\/.nix-profile\//$target/}
        }

        zstyle ':completion:*' verbose yes
        zstyle ':completion:*' format '%B%d%b'
        zstyle ':completion:*:warnings' format 'No matches for: %d'
        # https://stackoverflow.com/questions/24226685
        zstyle ':completion:*' matcher-list "" 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=*' 'l:|=* r:|=*'
        # drwxrwxrwxなるディレクトリ(other writable)が見にくいのを直す
        eval $(dircolors | sed 's/ow=[^:]*:/ow=01;34:/') #青背景白文字
        # history (atuin相当の一意な履歴に近づける)
        HISTSIZE=1000000             # メモリ上に保持する件数
        SAVEHIST=1000000             # ファイルに保存する件数 (oh-my-zshの10000を上書き)
        setopt HIST_IGNORE_ALL_DUPS  # 既存の重複を消して最新だけ残す
        setopt HIST_SAVE_NO_DUPS     # 保存時も重複を書かない
        setopt HIST_FIND_NO_DUPS     # 検索時に重複を表示しない
        unsetopt HIST_EXPIRE_DUPS_FIRST # ALL_DUPSと競合するためoh-my-zshの設定を解除
        # bindkey
        bindkey "^K" up-line-or-history
        bindkey "^J" down-line-or-history
        bindkey "^I" expand-or-complete-prefix
        # functions
        mkcd(){
          mkdir -p "$1" && cd "$1"
        }
        # source machine local configuration
        source-if-exists $HOME/.zshrc.local

        function audio-switch() {
          local card
          card=$(
            pactl -f json list cards short |
            jq -r '.[].name' |
            fzf --prompt="Select audio card: " --select-1
          )

          local profile=$1
          if [[ -z $profile ]]; then
            profile=$(
              pactl -f json list cards \
                | jq -r '.[0].profiles|to_entries[]|[.value.description, .key] | @tsv' \
                | fzf --with-nth=1 --delimiter='\t' --prompt='Profile> ' \
                | cut -f2
            )
          fi
          if [[ -z "$profile" ]]; then
            return
          fi

          pactl set-card-profile "$card" "$profile"
        }

        # DIRENV_DIFFに変更があればcompinit -uを実行する
        # thx! https://hiroqn.hatenablog.com/entry/2022/04/03/191131
        typeset -g COMPINIT_DIFF=""
        typeset -g _DEVSHELL_SITE_FUNCS=""
        _devshell_update_fpath() {
          local new_dir
          if [[ -n $DEVSHELL_DIR ]]; then
            new_dir="$DEVSHELL_DIR/share/zsh/site-functions"
          else
            new_dir=""
          fi
          # 前回の値と同じなら何もしない
          [[ $new_dir == $_DEVSHELL_SITE_FUNCS ]] && return
          # 前回のディレクトリを fpath から外す
          if [[ -n $_DEVSHELL_SITE_FUNCS ]]; then
            fpath=(''${fpath:#''$_DEVSHELL_SITE_FUNCS})
          fi
          # 新しい DEVSHELL_DIR があれば追加
          if [[ -n ''$new_dir && -d ''$new_dir ]]; then
            fpath=(''$new_dir ''$fpath)
          fi
          # 記録を更新
          _DEVSHELL_SITE_FUNCS=''$new_dir
        }
        _precmd_compinit() {
          if [[ -n "$IN_NIX_SHELL" ]] && [[ "$COMPINIT_DIFF" != "$DIRENV_DIFF" ]]; then
            _devshell_update_fpath
            compinit -u
            COMPINIT_DIFF="$DIRENV_DIFF"
          fi
        }
        if [[ -z ''${precmd_functions[(r)_precmd_compinit]} ]]; then
          precmd_functions+=(_precmd_compinit)
        fi

        # tmux / herdr 起動中はCtrl-Oでpopupを開いてコマンドラインを編集する
        if [[ -n "''$TMUX" || "''${HERDR_ENV:-}" == 1 ]]; then
            export VISUAL="nvimw --popup --light-mode --"
            autoload -Uz edit-command-line
            zle -N edit-command-line
            bindkey "^O" edit-command-line
        fi
      '';
      shellAliases = {
        ls = "eza -s name";
        cd = "z";
        mv = "mv -i";
        cp = "cp -iL";
        gpf = "git push --force-with-lease --force-if-includes";
        glog = ''git log --pretty=format:"%C(yellow)%h%Creset %C(green)%ad%Creset %s %Cred%d%Creset %Cblue[%an]" --date=short --graph'';
        rlog = ''git reflog --format="%C(yellow)%h%Creset %C(green)%gd%Creset %gs %Cred%d%Creset %Cblue[%an]" --date=iso-strict'';
        v = "nvimw";
      };
      zsh-abbr = {
        enable = true;
        abbreviations = {
          l = "ls -F";
          ll = "ls -ahlF";
          la = "ls -a";
          DU = "du -hd1 | sort -h";
          open = "xdg-open";
          gd = "git -c diff.external=difft diff";
          gdn = "git diff --no-ext-diff";
          gp = "git push";
          gmt = "git mergetool";
          gra = "git rebase --abort";
          grc = "git rebase --continue";
          grs = "git restore";
          gre = "git reset";
          gs = "git status --short --branch";
          gsh = "git show --ext-diff";
          gshn = "git show";
          gsw = "git switch -m";
          gswc = "git switch -m --no-track -c";
          gswC = "git switch -m --no-track -C";
          cdc = "claude-devcontainer";
          cds = "claude-devcontainer code-server";
          cdd = "claude-devcontainer down";
          j = "just";
          da = "direnv allow";
          dr = "direnv reload";
          g = "./gradlew";
          "$" = "";
        };
      };
    };
    git = {
      enable = true;
      settings = {
        user.name = env.user.name;
        user.email = env.user.email;
        alias.stash-all = "stash save --include-untracked";
        alias.show-upstream = "rev-parse --abbrev-ref --symbolic-full-name @{u}";
        # blame.ignoreRevsFile = ".git-blame-ignore-revs";
        core.autoCRLF = false;
        core.autoLF = false;
        core.quotePath = false;
        core.commentChar = ";";
        blame.date = "short";
        branch.sort = "-committerdate";
        diff.algorithm = "histogram";
        difftool.gron.cmd = ''diff --color -u <(gron "$LOCAL") <(gron "$REMOTE")'';
        fetch.prune = true;
        init.defaultBranch = "main";
        merge.ff = false;
        merge.conflictstyle = "zdiff3";
        merge.tool = "nvimdiff";
        mergetool.keepBackup = false;
        mergetool.vimdiff.layout = "(BASE,REMOTE)/(@LOCAL) + (REMOTE,LOCAL) + MERGED";
        mergetool.nvimdiff.layout = "(BASE,REMOTE)/(@LOCAL) + (REMOTE,LOCAL) + MERGED";
        mergetool.nvimdiff.trustExitCode = false;
        pull.rebase = true;
        push.autoSetupRemote = true;
        push.default = "current";
        remote.pushDefault = "origin";
        rebase.autoStash = true;
        rebase.rebaseMerges = "rebase-cousins";
        rebase.updateRefs = true;
        rebase.missingCommitsCheck = "warn";
        rebase.abbreviateCommands = false;
        rerere.enabled = true;
        credential."https://github.com".helper = "!${ghWithSopsToken}/bin/gh auth git-credential";
        include.path = "config.local";
      };
    };
    delta = {
      enable = true;
      enableGitIntegration = true;
      options = {
        side-by-side = false;
        line-numbers = false;
      };
    };
    zoxide = {
      enable = true;
    };
    navi = {
      enable = true;
    };
    rofi = {
      enable = true;
    };
    nix-index = {
      enable = true;
    };
    waybar = {
      enable = true;
      systemd.enable = true;
      settings = {
        mainBar = {
          layer = "top";
          position = "top";

          modules-left = [ "hyprland/workspaces" ];
          modules-center = [ "clock" ];
          modules-right = [ "cpu" "custom/psi" "custom/gpu" "memory" "pulseaudio" "network" "battery" "tray" ];

          clock = {
            format = "{:%Y-%m-%d %a %H:%M:%S}";
            interval = 1;
          };
          cpu = {
            format = "CPU {usage}%";
          };
          "custom/psi" = {
            # CPU/MEM は PSI avg10 (CPU=some, MEM=full)。
            # IO だけは PSI を使わず /proc/diskstats の io_ticks 差分から実 %util を算出。
            # i915 の display flip 待ちが PSI io を偽って押し上げる既知問題への対処。
            exec = ''
              disk_ticks() {
                awk '$3 ~ /^(nvme[0-9]+n[0-9]+|sd[a-z]+|vd[a-z]+)$/ {
                  if ($13+0 > m) m = $13+0
                } END { print m+0 }' /proc/diskstats
              }
              prev=$(disk_ticks)
              while true; do
                sleep 2
                curr=$(disk_ticks)
                io=$(( (curr - prev) / 20 ))
                [ "$io" -lt 0 ] && io=0
                [ "$io" -gt 100 ] && io=100
                prev=$curr

                cpu=$(awk '/^some/{sub("avg10=","",$2); print $2; exit}' /proc/pressure/cpu)
                mem=$(awk '/^full/{sub("avg10=","",$2); print $2; exit}' /proc/pressure/memory)
                ci=$(printf "%.0f" "$cpu")
                mi=$(printf "%.0f" "$mem")

                max=$ci; [ "$io" -gt "$max" ] && max=$io; [ "$mi" -gt "$max" ] && max=$mi
                cls=normal
                [ "$max" -gt 20 ] && cls=warning
                [ "$max" -gt 50 ] && cls=critical
                printf '{"text":"C%d/D%d/M%d","class":"%s","tooltip":"cpu(some,avg10)=%s%%  disk(%%util,2s)=%d%%  mem(full,avg10)=%s%%"}\n' \
                  "$ci" "$io" "$mi" "$cls" "$cpu" "$io" "$mem"
              done
            '';
            format = "{}";
            return-type = "json";
          };
          "custom/gpu" = {
            # Intel GPU の稼働率。RC6 (省電力状態) 滞在時間の差分から busy% を出す。
            # intel_gpu_top は CAP_PERFMON が要るが、rc6_residency_ms は一般ユーザで読める。
            # 周波数は RP0 (定格最大) 比を tooltip に出す。
            # i915 の GT が無いホストでは空文字を出してモジュールを非表示にする。
            exec = ''
              gt=$(ls -d /sys/class/drm/card*/gt/gt0 2>/dev/null | head -1)
              if [ -z "$gt" ]; then echo '{"text":""}'; exit 0; fi
              max=$(cat "$gt/rps_RP0_freq_mhz")
              prev=$(cat "$gt/rc6_residency_ms")
              while true; do
                sleep 2
                curr=$(cat "$gt/rc6_residency_ms")
                busy=$(( 100 - (curr - prev) / 20 ))
                [ "$busy" -lt 0 ] && busy=0
                [ "$busy" -gt 100 ] && busy=100
                prev=$curr

                freq=$(cat "$gt/rps_act_freq_mhz")
                fpct=$(( freq * 100 / max ))

                cls=normal
                [ "$busy" -gt 50 ] && cls=warning
                [ "$busy" -gt 80 ] && cls=critical
                printf '{"text":"GPU %d%%","class":"%s","tooltip":"busy(1-rc6,2s)=%d%%  freq=%d/%dMHz (%d%%)"}\n' \
                  "$busy" "$cls" "$busy" "$freq" "$max" "$fpct"
              done
            '';
            format = "{}";
            return-type = "json";
          };
          memory = {
            format = "MEM {percentage}%";
          };
          pulseaudio = {
            format = " {volume}%";
            format-muted = " ";
            on-click = "pavucontrol";
            on-click-middle = "pamixer --toggle-mute";
          };
          network = {
            format = "{bandwidthUpBits}↑ {bandwidthDownBits}↓";
            format-disconnected = "No network";
            tooltip-format = "{ifname} {ipaddr}/{cidr}";
            tooltip-format-wifi = "{ifname} {essid} ({signalStrength}%) {ipaddr}/{cidr}";
          };
          "hyprland/workspaces" = {
            all-outputs = true;
            on-click = "activate";
            format = "{id}";
          };
          tray.icon-size = 32;
        };
      };
    };
    waylogout = {
      enable = true;
    };
  };
  services = {
    pass-secret-service.enable = true;
    pasystray.enable = true;
    mako.enable = true;
    flameshot = {
      enable = true;
      package = pkgs.flameshot.override { enableWlrSupport = true; };
    };
    kanshi = {
      enable = true;
      settings = [ ]; # env.nixで上書きする
    };
    swayidle = {
      enable = true;
      timeouts = [ ]; # env.nixで設定する
    };
    hyprpaper = {
      enable = true;
      # hyprpaper 0.8 (nixos-26.05) で設定書式が刷新された。
      # preloadは廃止され、wallpaperはカテゴリブロック形式になった。
      # monitorを空にすると全モニターのフォールバック壁紙になる。
      settings = {
        wallpaper = [
          {
            monitor = "";
            path = "${config.home.homeDirectory}/Pictures/reflexion.jpg";
            fit_mode = "cover";
          }
        ];
      };
    };
  };
  wayland.windowManager.hyprland = {
    enable = true;
    # Hyprland 0.55+ (nixos-26.05) でデフォルト設定書式が hyprlang から lua に変わった。
    # 設定本体は files/.config/hypr/main.lua（編集可能なシンボリックリンク）に置き、
    # home-manager 生成の hyprland.lua から dofile する。
    configType = "lua";
    # セッションの systemd ターゲットと環境変数の投入は uwsm が担う。
    # home-manager の連携は起動時に hyprland-session.target を stop→start するが、
    # Hyprland 0.57 の uwsm セッションではその直後に Hyprland が SIGTERM を受けて終了する。
    # 各サービスは graphical-session.target にぶら下がっているので、このターゲットは不要。
    systemd.enable = false;
    extraConfig = ''
      dofile(os.getenv("HOME") .. "/.config/hypr/main.lua")
    '';
  };
  # shpoolのdaemonはsocket activationで起動する。attachが自分でdaemonizeすると
  # umaskが027になり（daemonize crateの既定値）、セッション内のシェルに引き継がれる。
  # そこで作ったファイルは他ユーザーから読めず、COPYしたコンテナが非rootで読めなくなる。
  # ユニットはパッケージ同梱のもの（lib/systemd/user/）に合わせ、UMaskだけ足している。
  systemd.user = {
    sockets.shpool = {
      Unit.Description = "Shpool Shell Session Pooler";
      Socket = {
        ListenStream = "%t/shpool/shpool.socket";
        SocketMode = "0600";
      };
      Install.WantedBy = [ "sockets.target" ];
    };
    services.shpool = {
      Unit = {
        Description = "Shpool - Shell Session Pool";
        Requires = [ "shpool.socket" ];
      };
      Service = {
        Type = "simple";
        ExecStart = "${pkgs.shpool}/bin/shpool daemon";
        KillMode = "mixed";
        TimeoutStopSec = "2s";
        SendSIGHUP = true;
        UMask = "0022";
      };
    };
    # llama.vim (Neovim) のローカル FIM 補完用。プリセットは Qwen2.5-Coder 1.5B Q8_0 を
    # 初回起動時に ~/.cache/huggingface へ取得する。ポートは llama.vim の既定 (8012) に合わせる。
    # GPU が Intel iGPU (GT1) だけなので CPU で動かす。i9-12900 で約 20 tok/s。
    # 3B は速度が半分程度になる見込みで、補完の待ち時間が気になるので 1.5B にしている。
    # スレッド数を 8/16/24 と変えても速度はほぼ変わらない (メモリ帯域律速) ので既定のまま。
    services.llama-server = {
      Unit.Description = "llama.cpp server for local code completion";
      Service = {
        ExecStart = "${pkgs.llama-cpp}/bin/llama-server --fim-qwen-1.5b-default --host 127.0.0.1 --port 8012";
        Restart = "on-failure";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
  xdg = {
    # hyprlandにsession変数を渡す
    configFile."uwsm/env".source = "${config.home.sessionVariablesPackage}/etc/profile.d/hm-session-vars.sh";
    # zsh-abbrが実行時にもuser-abbreviationsを書き込むため、HMの管理ファイルと衝突する
    configFile."zsh-abbr/user-abbreviations".force = true;
    # XDG_DATA_DIRSのデフォルト値。これがないとDebian環境でxdg-desktop-portal等が動かない。
    # 少なくともgsettingsに依存するものが軒並み死ぬようだ。
    systemDirs.data = [ "/usr/share" "/usr/local/share" ];
  };
}
# vim:foldmethod=indent:
