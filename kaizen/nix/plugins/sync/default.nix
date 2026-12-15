{ lib, pkgs, ... }:
# folder-sync: syncs the folders a host lists in
# ~/.config/kaizen/plugins/sync.jsonc to their rclone remotes, or asks
# Syncthing to rescan them. Its units and plugin live in kaizen/stow/; that
# file also enables them.
let
  folder-sync = pkgs.buildGo127Module {
    pname = "folder-sync";
    version = "0.1.0";
    src = ./folder-sync;
    vendorHash = "sha256-2/WBln7Un8YkVATEQJ4LkQkb+MVsb8LUtOXs63Rz6Dk=";
    meta.mainProgram = "folder-sync";
  };
in
{
  # On the session PATH, for kaizen-sync.service, with rclone on its own.
  environment.systemPackages = [
    (pkgs.symlinkJoin {
      inherit (folder-sync) name meta;
      paths = [ folder-sync ];
      nativeBuildInputs = [ pkgs.makeWrapper ];
      postBuild = ''
        wrapProgram $out/bin/folder-sync --prefix PATH : ${lib.makeBinPath [ pkgs.rclone ]}
      '';
    })
  ];
}
