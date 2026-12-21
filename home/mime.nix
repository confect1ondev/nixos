{ config, pkgs, lib, ... }:

# User-level MIME override: makes audio/x-wav the canonical type for .wav
# files (instead of audio/vnd.wave) for every GTK/GIO app running in this
# user session. Replaces flake.nix's overlay-wav-mime, which fixed the same
# thing at build time and invalidated the binary cache for the entire
# shared-mime-info -> glib -> gtk -> firefox/thunderbird/electron chain.
#
# GIO merges the user MIME db ($XDG_DATA_HOME/mime) with system dbs and
# consults the user one first, so this override wins for .wav lookups
# without rebuilding anything.
#
# Validation: after switching, upload a .wav to BeatStars. If Content-Type
# shows audio/x-wav, this works. If it shows audio/vnd.wave, GIO ignored
# the user db (rare) and we need to fall back to the overlay or a wrapper.
{
  xdg.dataFile."mime/packages/x-wav-override.xml".text = ''
    <?xml version="1.0" encoding="UTF-8"?>
    <mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">
      <mime-type type="audio/x-wav">
        <comment>WAV audio</comment>
        <glob pattern="*.wav" weight="80"/>
        <glob pattern="*.wave" weight="80"/>
        <alias type="audio/vnd.wave"/>
        <alias type="audio/wav"/>
      </mime-type>
    </mime-info>
  '';

  home.activation.updateUserMimeDatabase =
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${pkgs.shared-mime-info}/bin/update-mime-database \
        "''${XDG_DATA_HOME:-$HOME/.local/share}/mime"
    '';
}
