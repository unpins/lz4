{
  description = "lz4 as a single self-contained binary";

  nixConfig = {
    extra-substituters = [ "https://unpins.cachix.org" ];
    extra-trusted-public-keys = [ "unpins.cachix.org-1:DDaShjbZ8VvcqxeTcAU3kV9vxZQBlyb7V/uLBHfTynI=" ];
  };

  inputs.unpins-lib.url = "github:unpins/nix-lib";

  # lz4 ships the `lz4` binary plus `lz4cat`/`unlz4` argv[0]-dispatch symlinks
  # (lz4cat = lz4 -dc, unlz4 = lz4 -d), declared here as aliases.
  # Native from pkgsStatic; Windows via mingw (lz4 is portable C). The lz4/
  # unlz4/lz4cat man pages are exactly what we ship, so no man pruning (the
  # mingw cross needs them written by hand — see windowsBuild).
  outputs = { self, unpins-lib }:
    let lib = unpins-lib.lib;
    in
    lib.mkStandaloneFlake {
      inherit self;
      name = "lz4";
      license = "GPL-2.0-or-later";

      # Build via the unpin-llvm engine + emit a bitcode multicall module.
      engine = "unpin-llvm";
      multicall = {
        # The `.exe` on the engine too, not the nixpkgs mingw-gcc cross.
        windows = true;
        programs = [{ name = "lz4"; aliases = [ "lz4cat" "unlz4" ]; }];
      };
      # `lz4 --version` → "*** lz4 v1.10.0 64-bit …, by Yann Collet ***" on every
      # target (native/darwin/windows). Match the stable author string, not the
      # version number, so a future nixpkgs lz4 bump doesn't silently break smoke.
      smoke = [ "--version" ];
      smokePattern = "Yann Collet";
      build = pkgs:
        pkgs.pkgsStatic.lz4.overrideAttrs (o: {
          # lz4conf.h turns the multithreaded CLI on only for _WIN32; upstream's
          # Makefile turns it on wherever pthread links, the CMake build nixpkgs
          # uses never does. Same `-T` support on every OS.
          env = (o.env or { }) // {
            NIX_CFLAGS_COMPILE = toString [ (o.env.NIX_CFLAGS_COMPILE or "") "-DLZ4IO_MULTITHREAD=1" ];
            NIX_LDFLAGS = toString [ (o.env.NIX_LDFLAGS or "") "-lpthread" ];
          };
          # Off, and not by inheritance. lz4's suite lives in `tests/Makefile`,
          # which belongs to the plain make build; nixpkgs builds `build/cmake`,
          # and that project defines no tests at all — no `enable_testing`, no
          # `add_test`. Its `checkTarget = "test"` is a leftover. Turning
          # doCheck on first fails to EVALUATE — nixpkgs adds valgrind to
          # buildInputs under `finalPackage.doCheck`, and there is no valgrind
          # for musl — and with that stubbed out it fails to BUILD, on "No rule
          # to make target 'test'". Both measured, in that order.
          doCheck = false;
        });
      # lz4's CMake writes the `lz4cat`/`unlz4` man aliases inside
      # `if(UNIX AND LZ4_BUILD_CLI)`, so the mingw cross installs `lz4.1` alone
      # while lz4cli.c still self-dispatches both names on every OS — two
      # announced names with no page, invisible to a green build. Write the same
      # `.so` stub upstream writes; the binary symlinks in that block are moot
      # here (the .exe IS the dispatcher).
      windowsBuild = pkgs:
        ((lib.mingwStaticCross pkgs).lz4).overrideAttrs (o: {
          postInstall = (o.postInstall or "") + ''
            man1=$out/share/man/man1
            [ -f "$man1/lz4.1" ] || man1=''${man:-$out}/share/man/man1
            [ -f "$man1/lz4.1" ] || { echo "lz4: no lz4.1 to alias" >&2; exit 1; }
            for a in lz4cat unlz4; do printf '.so man1/lz4.1\n' > "$man1/$a.1"; done
          '';
        });
    };
}
