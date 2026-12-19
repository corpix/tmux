{
  description = "tmux development shell";

  inputs = {
    omnixiah.url = "tarball+https://git.tatikoma.dev/omnixiah/omnixiah/archive/master.tar.gz";
  };

  outputs =
    {
      self,
      omnixiah,
    }:
    let
      inherit (omnixiah.lib.flakes) inputSources;
      inherit (omnixiah.inputs)
        treefmt-nix
        ;
      inherit (omnixiah.inputs.flake-utils.lib)
        eachDefaultSystem
        ;
    in
    eachDefaultSystem (
      arch:
      let
        pkgs = omnixiah.pkgs.${arch};
        inherit (pkgs)
          lib
          stdenv
          runCommand
          mkShell
          clang-tools
          gdb
          valgrind
          perl
          pkg-config
          autoreconfHook
          bison
          jemalloc
          ncurses
          libevent
          utf8proc
          libutempter
          zlib
          systemdLibs
          ;
        inherit (builtins)
          concatStringsSep
          tail
          ;

        treefmtEval = treefmt-nix.lib.evalModule pkgs {
          projectRootFile = "flake.nix";

          programs.deadnix.enable = true;
          programs.deadnix.priority = 1;
          programs.deadnix.no-lambda-arg = true;

          programs.statix.enable = true;
          programs.statix.priority = 2;

          programs.nixfmt.enable = true;
          programs.nixfmt.priority = 3;
        };

        fmt-check = runCommand "fmt-check" { } ''
          cp -r ${self} src
          chmod -R u+w src
          cd src
          ${treefmtEval.config.build.wrapper}/bin/treefmt --ci
          touch $out
        '';

        # Dependencies mirror pkgs/by-name/tm/tmux/package.nix so the dev
        # shell builds the same feature set as the packaged tmux.
        withSystemd = stdenv.hostPlatform.isLinux && lib.meta.availableOn stdenv.hostPlatform systemdLibs;

        nativeBuildInputs = [
          pkg-config
          autoreconfHook
          bison
        ];

        buildInputs = [
          ncurses
          libevent
          utf8proc
          zlib
        ]
        ++ lib.optionals stdenv.hostPlatform.isDarwin [ jemalloc ]
        ++ lib.optionals withSystemd [ systemdLibs.dev ]
        ++ lib.optionals stdenv.hostPlatform.isLinux [ libutempter ];

        # Configure flags matching the deps above.
        configureFlags = [
          "--enable-utf8proc"
          "--enable-sixel"
        ]
        ++ lib.optionals withSystemd [ "--enable-systemd" ]
        ++ lib.optionals stdenv.hostPlatform.isLinux [ "--enable-utempter" ]
        ++ lib.optionals stdenv.hostPlatform.isDarwin [ "--enable-jemalloc" ];

        configureHint = concatStringsSep " " (
          [
            "./autogen.sh"
            "./configure"
          ]
          ++ configureFlags
        );
      in
      {
        checks = {
          inherit fmt-check;
        };

        formatter = treefmtEval.config.build.wrapper;

        devShells.default = mkShell {
          packages = [
            clang-tools
            perl
            treefmtEval.config.build.wrapper
          ]
          ++ lib.optionals stdenv.hostPlatform.isLinux [
            gdb
            valgrind
          ]
          ++ nativeBuildInputs
          ++ buildInputs;

          FLAKE_INPUTS = concatStringsSep " " (tail (inputSources self));

          # Terminfo so tmux-256color resolves for servers started from the
          # dev shell (empty trailing entry falls back to system terminfo).
          TERMINFO_DIRS = "${ncurses}/share/terminfo:";

          shellHook = ''
            if [ ! -e configure ]; then
              echo "first build: ${configureHint}"
            fi
          '';
        };
      }
    );
}
