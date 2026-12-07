{
  pkgs,
  username,
  ...
}: {
  home-manager.users.${username}.home.packages = with pkgs; [
    cargo
    rustc
    autoconf
    autoconf-archive
    automake
    ccache
    cmake
    ffmpeg
    libtool
    llvm
    nasm
    ninja
    pkg-config
  ];
}
