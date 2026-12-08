{
  lib,
  kernel,
}:

kernel.stdenv.mkDerivation {
  pname = "i2c-hid-patched";
  inherit (kernel) version;

  inherit (kernel) src;

  dontPatchELF = true;

  nativeBuildInputs = kernel.moduleBuildDependencies;

  unpackPhase = ''
    runHook preUnpack
    mkdir -p source
    tar -xf "$src" \
      --strip-components=1 \
      --wildcards \
      -C source \
      '*/drivers/hid/hid-ids.h' \
      '*/drivers/hid/i2c-hid'
    sourceRoot=source
    runHook postUnpack
  '';

  patches = [
    ./patches/i2c-hid-elantech-retry-and-events.patch
  ];

  makeFlags = kernel.commonMakeFlags ++ [
    "-C"
    "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
  ];

  buildPhase = ''
    runHook preBuild
    make -j"$NIX_BUILD_CORES" $makeFlags M="$PWD/drivers/hid/i2c-hid" modules
    runHook postBuild
  '';

  # Installed through kbuild's modules_install because it signs each module
  # (the `cmd_sign` rule in kernel.commonMakeFlags) and writes the
  # `<module>.ko.cer` certificate that NixOS's module aggregation concatenates
  # into modules.cer; copying the .ko files directly leaves those missing.
  # The depmod.d overrides make these modules win over the in-tree ones.
  installPhase = ''
    runHook preInstall
    make $makeFlags M="$PWD/drivers/hid/i2c-hid" \
      INSTALL_MOD_PATH="$out" \
      INSTALL_MOD_DIR=updates/drivers/hid/i2c-hid \
      DEPMOD=true \
      modules_install

    mkdir -p "$out/etc/depmod.d"
    for ko in "$out/lib/modules/${kernel.modDirVersion}/updates/drivers/hid/i2c-hid"/*.ko*; do
      [[ "$ko" == *.cer ]] && continue
      modname="$(basename "$ko")"
      echo "override ''${modname%%.ko*} * updates/drivers/hid/i2c-hid" \
        >> "$out/etc/depmod.d/i2c-hid-updates.conf"
    done
    runHook postInstall
  '';

  meta = {
    description = "Patched i2c-hid and i2c-hid-acpi kernel modules with retry and event recovery for ELAN0718";
    license = lib.licenses.gpl2Only;
    platforms = lib.platforms.linux;
  };
}
