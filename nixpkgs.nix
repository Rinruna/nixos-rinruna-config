{ inputs, ... }:

{
  nixpkgs = {
    config.allowUnfree = true;

    overlays = [
      # Provides pkgs.cachyosKernels.*; pinned uses the flake's nixpkgs for cache hits.
      inputs.nix-cachyos-kernel.overlays.pinned

      (final: prev: {
        # Fix warehouse missing the gi module.
        warehouse = prev.warehouse.overrideAttrs (old: {
          preFixup = (old.preFixup or "") + ''
            gappsWrapperArgs+=(--prefix PYTHONPATH : "${
              final.python3.withPackages (ps: [ ps.pygobject3 ])
            }/${final.python3.sitePackages}")
          '';
        });
      })
    ];
  };
}
