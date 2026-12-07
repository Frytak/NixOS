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

  installPhase = ''
    runHook preInstall
    moddir="$out/lib/modules/${kernel.modDirVersion}/updates/drivers/hid/i2c-hid"
    mkdir -p "$moddir" "$out/etc/depmod.d"

    for ko in drivers/hid/i2c-hid/*.ko; do
      install -Dm644 "$ko" "$moddir/$(basename "$ko")"
      modname="$(basename "$ko" .ko)"
      echo "override $modname * updates/drivers/hid/i2c-hid" \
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
