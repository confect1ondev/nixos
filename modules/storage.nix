{ config, lib, ... }:

# LUKS vault on a secondary drive, auto-unlocked at boot via a keyfile stored
# on the already-decrypted root. Chain of trust: TPM2 -> root LUKS ->
# keyFile readable -> systemd-cryptsetup unlocks vault -> fileSystem mounts.
#
# nofail everywhere so a missing/damaged vault never prevents boot.
let
  cfg = config.my.storage.vault;
in
{
  config = lib.mkIf cfg.enable {
    environment.etc."crypttab".text = ''
      ${cfg.mapperName} ${cfg.imagePath} ${cfg.keyFile} luks,nofail,x-systemd.device-timeout=30s
    '';

    fileSystems.${cfg.mountPoint} = {
      device = "/dev/mapper/${cfg.mapperName}";
      fsType = "ext4";
      options = [
        "nofail"
        "noatime"
        "x-systemd.requires=systemd-cryptsetup@${cfg.mapperName}.service"
        "x-systemd.after=systemd-cryptsetup@${cfg.mapperName}.service"
      ];
    };
  };
}
