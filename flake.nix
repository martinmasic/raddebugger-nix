{
  description = "The RAD Debugger (EpicGames/raddebugger), packaged for Linux";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Upstream source; `nix flake update raddebugger` bumps to the latest commit.
    raddebugger = {
      url = "github:EpicGames/raddebugger";
      flake = false;
    };
  };

  outputs = { self, nixpkgs, raddebugger }:
    let
      system = "x86_64-linux"; # build.sh assembles x86-64 BLAKE3 and uses -msse2/-mcx16
      pkgs = nixpkgs.legacyPackages.${system};
      lib = pkgs.lib;

      version = "0-unstable-${lib.substring 0 8 raddebugger.lastModifiedDate}-${raddebugger.shortRev}";

      # Runtime GL: on non-NixOS hosts the Nix-linked libglvnd can't use the
      # system's drivers, so point it at Mesa from nixpkgs (Intel/AMD/llvmpipe).
      # NVIDIA proprietary drivers need nixGL instead.
      glLibraryPath = lib.makeLibraryPath [ pkgs.libGL pkgs.mesa ];

      mkTarget = target: pkgs.clangStdenv.mkDerivation {
        pname = target;
        inherit version;
        src = raddebugger;

        nativeBuildInputs = with pkgs; [ llvmPackages.bintools pkg-config makeWrapper copyDesktopItems ];
        buildInputs = with pkgs; [ freetype libx11 libxext libxfixes libxrandr libGL ];

        dontStrip = true; # keep debug info for the crash handler's callstacks
        hardeningDisable = [ "all" ];

        buildPhase = ''
          runHook preBuild
          patchShebangs build.sh
          ./build.sh ${target} release
          runHook postBuild
        '';

        installPhase = ''
          runHook preInstall
          install -Dm755 build/${target} $out/libexec/${target}
          # argv[0] must stay the real ELF: the crash handler feeds it to llvm-symbolizer
          makeWrapper $out/libexec/${target} $out/bin/${target} \
            --argv0 $out/libexec/${target} \
            --prefix LD_LIBRARY_PATH : "${glLibraryPath}" \
            --suffix PATH : "${lib.getBin pkgs.llvmPackages.llvm}/bin" \
            --set-default __EGL_VENDOR_LIBRARY_DIRS "${pkgs.mesa}/share/glvnd/egl_vendor.d" \
            --set-default LIBGL_DRIVERS_PATH "${pkgs.mesa}/lib/dri"
          runHook postInstall
        '';

        meta = {
          description = "Native, user-mode, multi-process graphical debugger (${target})";
          homepage = "https://github.com/EpicGames/raddebugger";
          license = lib.licenses.mit;
          platforms = [ system ];
          mainProgram = target;
        };

        desktopItems = lib.optional (target == "raddbg") (pkgs.makeDesktopItem {
          name = "raddbg";
          desktopName = "RAD Debugger";
          comment = "Native, user-mode, multi-process graphical debugger";
          exec = "raddbg %F";
          categories = [ "Development" "Debugger" ];
        });
      };
    in
    {
      packages.${system} = {
        raddbg = mkTarget "raddbg";
        raddbg_server = mkTarget "raddbg_server";
        radbin = mkTarget "radbin";
        radlink = mkTarget "radlink";
        default = self.packages.${system}.raddbg;
      };
    };
}
